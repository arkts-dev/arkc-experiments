/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/value.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statements/blockStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "parser/program/program.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <cstddef>
#include <map>
#include <optional>
#include <utility>
#include <vector>

namespace ark::es2panda::compiler {
using checker::MethodDeclaration;
using checker::ObjectType;
using checker::Signature;
using checker::SignatureFlags;

namespace {
struct BridgePlan final {
    Signature const *requirement;
    MethodDeclaration implementation;
    Signature const *annotations;
};

struct MethodBinding final {
    MethodDeclaration requirement;
    MethodDeclaration implementation;
};

struct DeclarationPlan final {
    std::vector<MethodBinding> bindings;
    std::vector<BridgePlan> bridges;
};

// Plan once in the declaration's type parameter scope. An application can
// specialize a binding but must never select a different overload.
class BridgePlanner final {
public:
    explicit BridgePlanner(checker::Checker *checker) : checker_(checker) {}

    DeclarationPlan const &Plan(ObjectType const *type);

private:
    std::optional<MethodDeclaration> ClassImplementation(ObjectType const *owner, MethodDeclaration const &required);
    std::optional<MethodDeclaration> InheritedImplementation(ObjectType const *type, ObjectType const *requiredOwner,
                                                             Signature const *required,
                                                             std::vector<ObjectType const *> const &ancestors);
    void CheckEntry(DeclarationPlan &plan, ObjectType const *type, MethodDeclaration const &required,
                    MethodDeclaration const &implementation, std::vector<ObjectType const *> const &ancestors);

    checker::Checker *const checker_;
    std::map<ir::AstNode const *, DeclarationPlan> plans_;
    DeclarationPlan const empty_ {};
};

}  // namespace

static bool SameMethodRole(Signature const *first, Signature const *second)
{
    return (first->Flags() & SignatureFlags::GETTER_OR_SETTER) == (second->Flags() & SignatureFlags::GETTER_OR_SETTER);
}

static bool IsInstanceEntry(Signature const *signature)
{
    return signature->HasFunction() &&
           !signature->HasSignatureFlag(SignatureFlags::CONSTRUCTOR | SignatureFlags::PRIVATE | SignatureFlags::STATIC |
                                        SignatureFlags::BRIDGE);
}

static void ReportAmbiguousImplementation(checker::Checker *checker, ObjectType const *type, Signature const *required)
{
    auto *node = type->GetDeclNode();
    auto const &position = node->IsClassDefinition() && node->AsClassDefinition()->Ident() != nullptr
                               ? node->AsClassDefinition()->Ident()->Start()
                               : node->Start();
    checker->LogError(diagnostic::AMBIGUOUS_METHOD_IMPLEMENTATION, {required->Function()->Id()->Name(), type},
                      position);
}

static Signature const *FindImplementation(checker::Checker *checker, ObjectType const *owner,
                                           Signature const *required, bool recordedOverride,
                                           ObjectType const *implementingType)
{
    auto const &methods = owner->InstanceMethods(checker);
    auto entry = methods.find(required->Function()->Id()->Name());
    if (entry == methods.end() || !entry->second->TsType()->IsMethodType()) {
        return nullptr;
    }
    Signature const *selected = nullptr;
    // Implementing an interface is a declaration-level obligation, not an
    // overloaded call. Neither source order nor an already matching runtime
    // header gives one of several satisfying declarations priority. Establish
    // uniqueness before deciding whether an adapter is necessary.
    for (auto *candidate : entry->second->TsType()->AsMethodType()->CallSignatures()) {
        if (!IsInstanceEntry(candidate) || candidate->Owner()->GetDeclNode() != owner->GetDeclNode()) {
            continue;
        }
        if (recordedOverride && !checker->Overrides(candidate->Function(), required->Function())) {
            continue;
        }
        if (checker::MethodCanOverride(checker, required, candidate)) {
            if (selected != nullptr && selected->Function() != candidate->Function()) {
                ReportAmbiguousImplementation(checker, implementingType, required);
                return nullptr;
            }
            selected = candidate;
        }
    }
    return selected;
}

static bool SameImplementation(checker::Checker *checker, Signature const *first, Signature const *second)
{
    if (first->Function() != second->Function()) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(first, second);
    return adapted != nullptr && checker::SignatureIsIdenticalTo(checker->Relation(), first, adapted);
}

std::optional<MethodDeclaration> BridgePlanner::ClassImplementation(ObjectType const *owner,
                                                                    MethodDeclaration const &required)
{
    auto const &plan = Plan(owner);
    auto substitution = checker::BuildApplicationSubstitution(owner);
    for (auto const &binding : plan.bindings) {
        if (binding.requirement.owner->GetDeclNode() != required.owner->GetDeclNode() ||
            binding.requirement.signature->Function() != required.signature->Function() ||
            !SameImplementation(checker_,
                                binding.requirement.signature->Substitute(checker_->Relation(), &substitution),
                                required.signature)) {
            continue;
        }
        if (binding.implementation.owner->IsInterface()) {
            return std::nullopt;
        }
        // Class ancestry has a unique applied receiver for the source body.
        // Read that existing application rather than reconstructing its type.
        auto *receiver = owner;
        while (receiver != nullptr && receiver->GetDeclNode() != binding.implementation.owner->GetDeclNode()) {
            receiver = receiver->SuperType();
        }
        ES2PANDA_ASSERT(receiver != nullptr);
        return MethodDeclaration {receiver,
                                  binding.implementation.signature->Substitute(checker_->Relation(), &substitution)};
    }
    return std::nullopt;
}

std::optional<MethodDeclaration> BridgePlanner::InheritedImplementation(
    ObjectType const *type, ObjectType const *requiredOwner, Signature const *required,
    std::vector<ObjectType const *> const &ancestors)
{
    for (auto *base = type->SuperType(); base != nullptr; base = base->SuperType()) {
        if (requiredOwner->IsInterface() && checker_->Relation()->IsSubtypeOf(base, requiredOwner)) {
            // An application preserves its declaration's implementation binding.
            // Newly applicable overloads after substituting T must not compete
            // again. A default binding can still be refined by a subinterface.
            auto implementation = ClassImplementation(base, {requiredOwner, required});
            if (implementation.has_value()) {
                return implementation;
            }
            break;
        }
        if (auto *method = FindImplementation(checker_, base, required, false, type); method != nullptr) {
            return MethodDeclaration {base, method};
        }
        if (checker_->IsAnyError()) {
            return std::nullopt;
        }
    }
    auto methods = checker::MostSpecificInterfaceMethods(checker_, Span<ObjectType const *const>(ancestors),
                                                         requiredOwner, required);
    if (methods.size() == 1) {
        return methods.front();
    }
    if (methods.size() > 1 && !type->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
        ReportAmbiguousImplementation(checker_, type, required);
    }
    return std::nullopt;
}

static Signature const *HeaderAnnotations(checker::Checker *checker, Signature const *declaration)
{
    checker::EffectiveTypeQuery annotations(checker);
    return declaration->MapTypes(
        [&](checker::Type *type, [[maybe_unused]] size_t index) {
            return annotations.GetRuntimeHeaderType(type, checker::RuntimeTypeUse::DECLARATION_PARAMETER);
        },
        [&](checker::Type *type) {
            return annotations.GetRuntimeHeaderType(type, checker::RuntimeTypeUse::DECLARATION_RETURN);
        });
}

static bool SourceImplementationOverrides(checker::Checker *checker, Signature const *implementation,
                                          Signature const *base)
{
    if (SameImplementation(checker, implementation, base)) {
        return true;
    }
    if (checker->Overrides(implementation->Function(), base->Function())) {
        return true;
    }
    // Synthetic accessors and inherited implementations need not have a recorded
    // own-declaration override. A distinct concrete body can only be replaced
    // along its declaration's ancestry; accepting its inputs alone is not enough.
    if (!base->HasSignatureFlag(SignatureFlags::ABSTRACT) &&
        (implementation->Owner()->GetDeclNode() == base->Owner()->GetDeclNode() ||
         !checker::IsDerivedFromDeclaration(implementation->Owner(), base->Owner()->GetDeclNode()))) {
        return false;
    }
    return checker::MethodCanOverride(checker, base, implementation);
}

static bool SameEntry(Signature const *first, Signature const *second)
{
    return first->Function()->Id()->Name() == second->Function()->Id()->Name() && SameMethodRole(first, second) &&
           checker::RuntimeSignatureIsIdenticalTo(first, second);
}

static Signature const *FindEntry(checker::Checker *checker, ObjectType const *owner, Signature const *required)
{
    auto const &methods = owner->InstanceMethods(checker);
    auto found = methods.find(required->Function()->Id()->Name());
    if (found != methods.end() && found->second->TsType()->IsMethodType()) {
        for (auto *method : found->second->TsType()->AsMethodType()->CallSignatures()) {
            if (IsInstanceEntry(method) && method->Owner()->GetDeclNode() == owner->GetDeclNode() &&
                SameEntry(method, required)) {
                return method;
            }
        }
    }
    return nullptr;
}

static BridgePlan const *FindBridge(DeclarationPlan const &plan, Signature const *required)
{
    auto it = std::find_if(plan.bridges.begin(), plan.bridges.end(),
                           [required](auto const &bridge) { return SameEntry(bridge.requirement, required); });
    return it != plan.bridges.end() ? &*it : nullptr;
}

void BridgePlanner::CheckEntry(DeclarationPlan &plan, ObjectType const *type, MethodDeclaration const &required,
                               MethodDeclaration const &implementation, std::vector<ObjectType const *> const &ancestors)
{
    auto *entry = required.signature;
    auto *target = implementation.signature;
    auto conflict = [&](ObjectType const *owner) {
        auto *node = type->GetDeclNode();
        auto const &position = node->IsClassDefinition() && node->AsClassDefinition()->Ident() != nullptr
                                   ? node->AsClassDefinition()->Ident()->Start()
                                   : node->Start();
        checker_->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {entry->Function()->Id()->Name(), owner}, position);
    };
    if (auto *existing = FindBridge(plan, entry)) {
        if (!SameImplementation(checker_, existing->implementation.signature, target)) {
            conflict(type);
        }
        return;
    }
    if (auto *own = FindEntry(checker_, type, entry)) {
        if (own->Function() != target->Function()) {
            conflict(type);
        }
        return;
    }

    // A class entry takes precedence over every interface default. A bridge
    // must not redirect an unrelated inherited overload with the same erasure.
    bool shadowsClassEntry = false;
    for (auto *base = type->SuperType(); base != nullptr; base = base->SuperType()) {
        if (auto *source = FindEntry(checker_, base, entry)) {
            if (source->Function() == target->Function()) {
                return;
            }
            if (source->IsFinal() || !SourceImplementationOverrides(checker_, target, source)) {
                conflict(base);
                return;
            }
            shadowsClassEntry = true;
            break;
        }
        if (auto *bridge = FindBridge(Plan(base), entry)) {
            auto substitution = checker::BuildApplicationSubstitution(base);
            auto *inherited = bridge->implementation.signature->Substitute(checker_->Relation(), &substitution);
            if (!SourceImplementationOverrides(checker_, target, inherited)) {
                conflict(base);
                return;
            }
            if (!inherited->HasSignatureFlag(SignatureFlags::ABSTRACT)) {
                // The inherited bridge invokes its target virtually. Any
                // override of that target supplies its own exact entry.
                return;
            }
            shadowsClassEntry = true;
            break;
        }
    }

    if (implementation.owner->IsInterface() && !type->IsInterface()) {
        return;
    }
    // The subinterface itself adapts its overridden entries. A class which
    // implements the specialized method inherits that virtual dispatch too.
    if (!shadowsClassEntry && !type->IsInterface() && required.owner->IsInterface()) {
        auto methods = checker::MostSpecificInterfaceMethods(checker_, Span<ObjectType const *const>(ancestors),
                                                              required.owner, entry);
        if (methods.size() == 1 && FindBridge(Plan(methods.front().owner), entry) != nullptr &&
            checker::MethodCanOverride(checker_, methods.front().signature, target)) {
            return;
        }
    }
    for (auto *ancestor : ancestors) {
        if (!ancestor->IsInterface()) {
            continue;
        }
        auto *source = FindEntry(checker_, ancestor, entry);
        if (source != nullptr && !checker::MethodCanOverride(checker_, source, target)) {
            conflict(ancestor);
            return;
        }
    }
    plan.bridges.push_back({entry, implementation, HeaderAnnotations(checker_, entry->Function()->Signature())});
}

static ir::MethodDefinition *BuildAdapterHeader(public_lib::Context *context, ir::AstNode *definition,
                                                BridgePlan const &plan, bool hasBody)
{
    auto *allocator = context->Allocator();
    auto *required = plan.requirement;
    auto *requiredFunction = required->Function();
    auto implementation = plan.implementation;
    auto *header = plan.annotations;
    ArenaVector<ir::Expression *> parameterNodes(allocator->Adapter());
    for (size_t index = 0; index < header->ArgCount(); ++index) {
        auto *identifier = Gensym(context);
        identifier->SetTypeAnnotation(
            context->AllocNode<ir::OpaqueTypeNode>(header->Params()[index]->TsType(), allocator));
        parameterNodes.push_back(
            context->AllocNode<ir::ParameterExpression>(identifier, index >= header->MinArgCount(), allocator));
    }
    if (header->HasRestParameter()) {
        auto *rest = context->AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, allocator, Gensym(context));
        rest->SetTypeAnnotation(context->AllocNode<ir::OpaqueTypeNode>(header->RestVar()->TsType(), allocator));
        parameterNodes.push_back(context->AllocNode<ir::ParameterExpression>(rest, false, allocator));
    }

    auto *name = context->AllocNode<ir::Identifier>(requiredFunction->Id()->Name(), allocator);
    auto kind = ir::MethodDefinitionKind::METHOD;
    auto functionFlags = ir::ScriptFunctionFlags::NONE;
    if (requiredFunction->IsGetter()) {
        kind = ir::MethodDefinitionKind::GET;
        functionFlags = ir::ScriptFunctionFlags::METHOD | ir::ScriptFunctionFlags::GETTER;
        name->SetAccessor();
    } else if (requiredFunction->IsSetter()) {
        kind = ir::MethodDefinitionKind::SET;
        functionFlags = ir::ScriptFunctionFlags::METHOD | ir::ScriptFunctionFlags::SETTER;
        name->SetMutator();
    }

    bool const isProtected = requiredFunction->HasAnyModifier(ir::ModifierFlags::PROTECTED);
    auto modifiers = isProtected ? ir::ModifierFlags::PROTECTED : ir::ModifierFlags::PUBLIC;
    if (!hasBody) {
        modifiers |= ir::ModifierFlags::ABSTRACT;
    }
    auto *returnType = requiredFunction->IsSetter()
                           ? nullptr
                           : context->AllocNode<ir::OpaqueTypeNode>(header->ReturnType(), allocator);
    auto *body =
        hasBody ? context->AllocNode<ir::BlockStatement>(allocator, ArenaVector<ir::Statement *>(allocator->Adapter()))
                : nullptr;
    auto *function = context->AllocNode<ir::ScriptFunction>(
        allocator,
        ir::ScriptFunction::ScriptFunctionData {
            body, ir::FunctionSignature(nullptr, std::move(parameterNodes), returnType), functionFlags, modifiers});
    function->SetIdent(name);
    auto *method = context->AllocNode<ir::MethodDefinition>(kind, name->Clone(allocator, nullptr),
                                                            context->AllocNode<ir::FunctionExpression>(function),
                                                            modifiers, allocator, false);
    method->SetDefaultAccessModifier(!isProtected);
    method->SetBridge(allocator->New<ir::MethodBridge>(ir::MethodBridge {required, implementation.signature}));
    if (!implementation.signature->TypeParams().empty()) {
        ArenaVector<ir::TSTypeParameter *> parameters(context->Allocator()->Adapter());
        size_t requiredCount = 0;
        for (auto *parameterType : implementation.signature->TypeParams()) {
            auto *parameter = parameterType->AsTypeParameter();
            auto *parameterName = Gensym(context);
            auto *node = context->AllocNode<ir::TSTypeParameter>(
                parameterName, nullptr, nullptr, parameter->GetDeclNode()->Modifiers(), context->Allocator());
            parameterName->SetParent(node);
            requiredCount += parameter->GetDefaultType() == nullptr ? 1U : 0U;
            parameters.push_back(node);
        }
        auto *declaration = context->AllocNode<ir::TSTypeParameterDeclaration>(std::move(parameters), requiredCount);
        for (auto *parameter : declaration->Params()) {
            parameter->SetParent(declaration);
        }
        method->Function()->SetTypeParams(declaration);
    }
    auto *parent = definition->IsTSInterfaceDeclaration() ? definition->AsTSInterfaceDeclaration()->Body() : definition;
    method->SetParent(parent);
    SetSourceRangesRecursively(method, parent->Range());
    return method;
}

// Reserve identities through the same declaration checker used for source
// signatures. The whole method binder scope must exist before substituting any
// bound: U : Self<U> must refer to this bridge's U, never to Self<U> as an
// explicit argument or to a binder owned by the original method.
//
// Only syntax and normal declaration metadata are constructed here. Bounds and
// defaults become AST annotations and still pass ordinary signature checking.
// No provisional Any bound is published. The caller holds the normal constraint
// construction barrier until all bounds are checked, before applying the implementation signature.
static checker::Substitution BindAdapterTypeParameters(public_lib::Context *context, ir::MethodDefinition *method,
                                                       Signature const *implementation)
{
    auto *declaration = method->Function()->TypeParams();
    checker::Substitution substitution;
    if (declaration == nullptr) {
        return substitution;
    }
    auto *checker = context->GetChecker();
    auto [parameters, valid] = checker->CreateUnconstrainedTypeParameters(declaration);
    if (!valid) {
        return substitution;
    }
    for (size_t index = 0; index < parameters.size(); ++index) {
        checker->EmplaceSubstituted(&substitution, implementation->TypeParams()[index]->AsTypeParameter(),
                                    parameters[index]);
    }
    for (size_t index = 0; index < parameters.size(); ++index) {
        auto *source = implementation->TypeParams()[index]->AsTypeParameter();
        auto *node = declaration->Params()[index];
        auto *bound = source->GetConstraintType()->Substitute(checker->Relation(), &substitution);
        auto *annotation = context->AllocNode<ir::OpaqueTypeNode>(bound, context->Allocator());
        annotation->SetParent(node);
        node->SetConstraint(annotation);
        if (auto *defaultType = source->GetDefaultType(); defaultType != nullptr) {
            auto *value = defaultType->Substitute(checker->Relation(), &substitution);
            auto *defaultNode = context->AllocNode<ir::OpaqueTypeNode>(value, context->Allocator());
            defaultNode->SetParent(node);
            node->SetDefaultType(defaultNode);
        }
    }
    return substitution;
}

static tir::Value const *BuildAdapterBody(public_lib::Context *context, ir::ScriptFunction *function,
                                          Signature const *target)
{
    auto *allocator = context->Allocator();
    auto const &parameters = function->Scope()->ParamScope()->Params();
    ES2PANDA_ASSERT(!parameters.empty() && parameters.front()->Name() == varbinder::Binder::MANDATORY_PARAM_THIS);
    tir::CallSite site {tir::CallSite::Kind::VIRTUAL, function, target->ReturnType(), target};
    ES2PANDA_ASSERT(IsInstanceEntry(target) && parameters.size() == 1 + site.ParameterCount());
    ArenaVector<tir::Value const *> inputs(allocator->Adapter());
    inputs.reserve(parameters.size());
    auto *receiver = parameters.front();
    inputs.push_back(allocator->New<tir::Value>(tir::Value {function, tir::LocalRead {receiver}}));
    for (size_t i = 0; i < site.ParameterCount(); ++i) {
        auto *parameter = function->Params()[i];
        auto *variable = parameters[i + 1];
        auto *local = allocator->New<tir::Value>(tir::Value {parameter, tir::LocalRead {variable}});
        auto *type = site.ParameterAt(i).type;
        if (context->GetChecker()->Relation()->IsIdenticalTo(local->Type(), type)) {
            inputs.push_back(local);
        } else {
            inputs.push_back(allocator->New<tir::Value>(tir::Value {parameter, tir::Cast {local, type}}));
        }
    }
    return allocator->New<tir::Value>(tir::Value {function, tir::Call {site, std::move(inputs)}});
}

static void CreateAdapter(public_lib::Context *context, ir::AstNode *definition, BridgePlan const &plan)
{
    auto *implementation = plan.implementation.signature;
    bool hasBody = definition->IsTSInterfaceDeclaration() || !implementation->HasSignatureFlag(SignatureFlags::ABSTRACT);
    auto *method = BuildAdapterHeader(context, definition, plan, hasBody);
    if (definition->IsClassDefinition()) {
        definition->AsClassDefinition()->EmplaceBody(method);
    } else {
        definition->AsTSInterfaceDeclaration()->Body()->Body().push_back(method);
    }
    auto *checker = context->GetChecker();
    auto *binder = checker->Binder();
    auto *scope = definition->Scope();
    auto entered = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, scope);
    BindLoweredNode(binder, method);
    checker::ScopeContext checkerScope(checker, scope);
    checker::ConstraintCheckScope constraints(checker);
    auto substitution = BindAdapterTypeParameters(context, method, plan.implementation.signature);
    if (checker->IsAnyError()) {
        return;
    }
    checker::BuildMethodSignature(checker, method);
    constraints.TryCheckConstraints();
    if (checker->IsAnyError()) {
        return;
    }
    if (hasBody) {
        auto *target = implementation->ApplyTypeArguments(checker->Relation(), &substitution);
        auto *function = method->Function();
        auto *result = BuildAdapterBody(context, function, target);
        tir::Block code {function->Scope(), ArenaVector<tir::Statement>(context->Allocator()->Adapter())};
        code.statements.emplace_back(tir::Return {function, result});
        tir::InstallBody(context, function, std::move(code));
    }
    ES2PANDA_ASSERT(checker->IsAnyError() || checker::RuntimeSignatureIsIdenticalTo(method->BridgeDeclaration(),
                                                                                method->Function()->Signature()));
}

// Emitted class methods must not replace ancestor methods that they do not
// override in the source hierarchy. This includes unrelated applied parameters
// as well as different method-binder counts; checking counts alone misses a
// class parameter whose erased bound accepts more than the symbolic type.
// Fixed/rest declarations can also lower to the same parameter slots.
static bool HasRuntimeOverrideConflict(checker::Checker *checker, std::vector<ObjectType const *> const &ancestors,
                                       Signature const *signature)
{
    if (!IsInstanceEntry(signature)) {
        return false;
    }
    return std::any_of(ancestors.begin(), ancestors.end(), [&](auto *ancestor) {
        auto *base = FindEntry(checker, ancestor, signature);
        return base != nullptr && !SourceImplementationOverrides(checker, signature, base);
    });
}

static void ValidateRuntimeOverrides(checker::Checker *checker, ObjectType const *type)
{
    auto ancestors = checker::CollectSupertypes(type);
    for (auto const &[name, member] : type->InstanceMethods(checker)) {
        (void)name;
        for (auto *signature : member->TsType()->AsMethodType()->CallSignatures()) {
            if (signature->Owner()->GetDeclNode() == type->GetDeclNode() &&
                HasRuntimeOverrideConflict(checker, ancestors, signature)) {
                checker->LogError(diagnostic::RUNTIME_OVERRIDE_CONFLICT, {signature->Function()->Id()->Name(), type},
                                  signature->Function()->Id()->Start());
            }
        }
    }
}

DeclarationPlan const &BridgePlanner::Plan(ObjectType const *receiver)
{
    auto *type = receiver->GetConstOriginalBaseType();
    auto *definition = type->GetDeclNode();
    if (definition == nullptr || (!definition->IsClassDefinition() && !definition->IsTSInterfaceDeclaration())) {
        return empty_;
    }
    if (auto found = plans_.find(definition); found != plans_.end()) {
        return found->second;
    }
    auto &plan = plans_[definition];
    auto ancestors = checker::CollectSupertypes(type);
    for (auto *owner : ancestors) {
        for (auto const &[name, member] : owner->InstanceMethods(checker_)) {
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                if (!IsInstanceEntry(required) || required->Owner()->GetDeclNode() != owner->GetDeclNode()) {
                    continue;
                }
                bool recorded = !owner->IsInterface() && !definition->HasAnyModifier(ir::ModifierFlags::DECLARE);
                std::optional<MethodDeclaration> implementation;
                if (auto *own = FindImplementation(checker_, type, required, recorded, type)) {
                    implementation = MethodDeclaration {type, own};
                } else if (owner->IsInterface() && !type->IsInterface()) {
                    implementation = InheritedImplementation(type, owner, required, ancestors);
                }
                if (checker_->IsAnyError()) {
                    return plan;
                }
                if (!implementation.has_value() || (!type->IsInterface() && implementation->owner->IsInterface() &&
                                                    !checker::IsInterfaceDefaultMethod(implementation->signature))) {
                    // Opaque superclasses can promise an implementation without
                    // exposing a method body in their declaration file.
                    if (!type->IsInterface() && owner->IsInterface() &&
                        !definition->HasAnyModifier(ir::ModifierFlags::ABSTRACT | ir::ModifierFlags::DECLARE) &&
                        (type->SuperType() == nullptr || !checker_->Relation()->IsSubtypeOf(type->SuperType(), owner))) {
                        checker_->LogError(diagnostic::MISSING_OVERRIDE_OF_ABSTRACT_METH,
                                           {type->Name(), name, required, owner->Name()}, definition->Start());
                        return plan;
                    }
                    continue;
                }
                MethodDeclaration contract {owner, required};
                plan.bindings.push_back({contract, *implementation});
                if (implementation->owner->IsInterface() || !SameEntry(required, implementation->signature)) {
                    CheckEntry(plan, type, contract, *implementation, ancestors);
                }
                if (checker_->IsAnyError()) {
                    return plan;
                }
            }
        }
    }
    return plan;
}

bool MethodBridgesPhase::PerformForProgram(parser::Program *program)
{
    std::vector<ir::AstNode *> definitions;
    program->Ast()->IterateRecursively([&definitions](ir::AstNode *node) {
        if ((node->IsTSInterfaceDeclaration() || node->IsClassDefinition()) &&
            !node->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
            definitions.push_back(node);
        }
    });
    auto *checker = Context()->GetChecker();
    for (auto *definition : definitions) {
        ValidateRuntimeOverrides(checker, definition->AsTyped()->TsType()->AsObjectType());
    }
    if (checker->IsAnyError()) {
        return true;
    }
    BridgePlanner planner(checker);
    for (auto *definition : definitions) {
        (void)planner.Plan(definition->AsTyped()->TsType()->AsObjectType());
        if (checker->IsAnyError()) {
            return true;
        }
    }
    for (auto *definition : definitions) {
        auto const &plan = planner.Plan(definition->AsTyped()->TsType()->AsObjectType());
        for (auto const &bridge : plan.bridges) {
            CreateAdapter(Context(), definition, bridge);
            if (checker->IsAnyError()) {
                return true;
            }
        }
    }
    return true;
}
}  // namespace ark::es2panda::compiler
