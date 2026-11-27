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
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/util.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/sequenceExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/opaqueTypeNode.h"
#include "parser/parser.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <cstddef>
#include <map>
#include <optional>
#include <sstream>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::compiler {
using checker::MethodDeclaration;
using checker::ObjectType;
using checker::Signature;
using checker::SignatureFlags;

namespace {
struct RuntimeMethod final {
    Signature const *header;
    MethodDeclaration implementation;
};

struct BridgePlan final {
    Signature const *requirement;
    MethodDeclaration implementation;
    Signature const *annotations;

    checker::RuntimeSignature Header() const
    {
        return {annotations, requirement->Function()->Signature()};
    }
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
    auto *definition = type->GetDeclNode()->AsClassDefinition();
    auto const &position = definition->Ident() != nullptr ? definition->Ident()->Start() : definition->Start();
    checker->LogError(diagnostic::AMBIGUOUS_METHOD_IMPLEMENTATION, {required->Function()->Id()->Name(), type},
                      position);
}

static bool CanImplementMethod(checker::Checker *checker, Signature const *required, Signature const *candidate)
{
    if (!SameMethodRole(required, candidate) ||
        !checker::CheckOverrideTypeParameters(checker, Span<checker::Type const *const>(candidate->TypeParams()),
                                              Span<checker::Type const *const>(required->TypeParams()))) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(required, candidate);
    return adapted != nullptr && checker::SignatureCanOverride(checker->Relation(), required, adapted);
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
        if (CanImplementMethod(checker, required, candidate)) {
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
    return adapted != nullptr && checker::SignatureParametersIdentical(checker->Relation(), first, adapted) &&
           checker->Relation()->IsIdenticalTo(first->ReturnType(), adapted->ReturnType());
}

static std::optional<MethodDeclaration> FindInheritedImplementation(checker::Checker *checker, ObjectType const *type,
                                                                    ObjectType const *requiredOwner,
                                                                    Signature const *required,
                                                                    std::vector<ObjectType const *> const &ancestors)
{
    for (auto *base = type->SuperType(); base != nullptr; base = base->SuperType()) {
        if (auto *method = FindImplementation(checker, base, required, false, type); method != nullptr) {
            return MethodDeclaration {base, method};
        }
        if (checker->IsAnyError()) {
            return std::nullopt;
        }
    }
    auto methods = checker::MostSpecificInterfaceMethods(checker, Span<ObjectType const *const>(ancestors),
                                                         requiredOwner, required);
    if (methods.size() == 1) {
        return methods.front();
    }
    if (methods.size() > 1 && !type->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::ABSTRACT)) {
        ReportAmbiguousImplementation(checker, type, required);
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

// Instantiate method arguments in the required binder scope for the forwarding
// call. Recursive bounds remain opaque; runtime header annotations are computed
// separately from authoritative representation descriptors above.
// LEGACY: choosing the bound as an explicit method argument is incomplete for
// F-bounds. U extends Comparable<U> does not establish that Comparable<U> itself
// satisfies that bound. The existing F-bounded method-bridge failures remain;
// completing this construction requires properly scoped method binders in the
// generated AST, not bypassing bound checks or assigning signatures to its body.
static Signature const *ApplyMethodBounds(checker::Checker *checker, Signature const *signature)
{
    checker::Substitution constraints;
    for (auto *parameter : signature->TypeParams()) {
        auto *type = parameter->AsTypeParameter();
        checker->EmplaceSubstituted(&constraints, type, type->GetConstraintType());
    }
    return signature->Substitute(checker->Relation(), &constraints);
}

static ir::MethodDefinition const *FindAdapter(ir::ClassDefinition const *definition, Signature const *required)
{
    for (auto *member : definition->Body()) {
        if (!member->IsMethodDefinition()) {
            continue;
        }
        auto *method = member->AsMethodDefinition();
        if (method->BridgeDeclaration() != nullptr && method->Function()->Signature() != nullptr &&
            method->Id()->Name() == required->Function()->Id()->Name() &&
            SameMethodRole(required, method->Function()->Signature()) &&
            checker::RuntimeSignatureOverrides(required, method->Function()->Signature())) {
            return method;
        }
    }
    return nullptr;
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
    return CanImplementMethod(checker, base, implementation);
}

static bool AdapterConflictsWith(checker::Checker *checker, Signature const *required,
                                 checker::RuntimeSignature const &header, Signature const *implementation,
                                 Signature const *existing, bool inherited)
{
    if (!IsInstanceEntry(existing) || !SameMethodRole(required, existing)) {
        return false;
    }
    if (!inherited) {
        // Own declarations are overloads, not overridden methods. A second
        // own method matching the required entry makes interface dispatch
        // ambiguous; a narrower overload does not match that entry.
        return checker::RuntimeSignatureOverrides(header, checker::RuntimeSignature(existing));
    }
    return checker::RuntimeSignatureOverrides(checker::RuntimeSignature(existing), header) &&
           (existing->HasSignatureFlag(SignatureFlags::FINAL) ||
            !SourceImplementationOverrides(checker, implementation, existing));
}

static std::vector<RuntimeMethod> OwnRuntimeMethods(checker::Checker *checker, ObjectType const *owner,
                                                    util::StringView name)
{
    std::vector<RuntimeMethod> result;
    auto const &methods = owner->InstanceMethods(checker);
    auto found = methods.find(name);
    if (found != methods.end() && found->second->TsType()->IsMethodType()) {
        for (auto *method : found->second->TsType()->AsMethodType()->CallSignatures()) {
            if (IsInstanceEntry(method) && method->Owner()->GetDeclNode() == owner->GetDeclNode()) {
                result.push_back({method, {owner, method}});
            }
        }
    }
    // Bridges are deliberately outside source overload groups. Their checked
    // headers still participate in virtual dispatch, with their forwarding
    // targets instantiated in the same superclass application as source methods.
    if (!owner->GetDeclNode()->IsClassDefinition()) {
        return result;
    }
    auto substitution = checker::BuildApplicationSubstitution(owner);
    for (auto *member : owner->GetDeclNode()->AsClassDefinition()->Body()) {
        if (!member->IsMethodDefinition()) {
            continue;
        }
        auto *method = member->AsMethodDefinition();
        if (method->Bridge() != nullptr && method->Id()->Name() == name) {
            result.push_back(
                {method->Function()->Signature(),
                 {owner, method->Bridge()->implementation->Substitute(checker->Relation(), &substitution)}});
        }
    }
    return result;
}

static bool RuntimeMethodOverrides(Signature const *base, Signature const *derived)
{
    return SameMethodRole(base, derived) && checker::RuntimeSignatureOverrides(base, derived);
}

static bool InterfaceDispatchMatchesImplementation(checker::Checker *checker, ObjectType const *requiredOwner,
                                                   Signature const *required, MethodDeclaration const &implementation,
                                                   std::vector<ObjectType const *> const &ancestors)
{
    std::vector<RuntimeMethod> candidates;
    std::unordered_set<ir::ScriptFunction const *> declarations;
    for (auto *owner : ancestors) {
        if (!owner->IsInterface() || !checker::IsDerivedFromDeclaration(owner, requiredOwner->GetDeclNode())) {
            continue;
        }
        for (auto const &method : OwnRuntimeMethods(checker, owner, required->Function()->Id()->Name())) {
            if (RuntimeMethodOverrides(required, method.header) &&
                declarations.insert(method.header->Function()).second) {
                candidates.push_back(method);
            }
        }
    }

    // The VM eliminates interface candidates using their emitted headers and
    // declaring-interface ancestry. Source substitution can make a different
    // method applicable: read(T) with T = Other emits read(A), which can replace
    // read(B) although Other and B are unrelated. Matching the selected body's
    // own header to the required entry alone does not establish correct dispatch.
    // A checked class adapter must anchor that entry when the unique source
    // implementation would otherwise be replaced or conflict after erasure.
    RuntimeMethod const *selected = nullptr;
    for (auto const &candidate : candidates) {
        auto *owner = candidate.header->Owner();
        bool replaced = std::any_of(candidates.begin(), candidates.end(), [&](RuntimeMethod const &other) {
            auto *otherOwner = other.header->Owner();
            return candidate.header->Function() != other.header->Function() &&
                   checker::IsDerivedFromDeclaration(otherOwner, owner->GetDeclNode()) &&
                   RuntimeMethodOverrides(candidate.header, other.header) &&
                   (otherOwner->GetDeclNode() != owner->GetDeclNode() ||
                    !RuntimeMethodOverrides(other.header, candidate.header));
        });
        if (!replaced) {
            if (selected != nullptr) {
                return false;
            }
            selected = &candidate;
        }
    }
    return selected != nullptr && SameImplementation(checker, implementation.signature,
                                                      selected->implementation.signature);
}

static std::vector<RuntimeMethod> InheritedRuntimeMethods(checker::Checker *checker, ObjectType const *type,
                                                          util::StringView name)
{
    if (type->SuperType() == nullptr) {
        return {};
    }
    auto *parent = type->SuperType();
    auto inherited = InheritedRuntimeMethods(checker, parent, name);
    auto own = OwnRuntimeMethods(checker, parent, name);
    // A historical grandparent header is not a second live implementation once
    // a parent has replaced it. Keep the effective methods at each class layer;
    // same-class overloads never replace one another.
    inherited.erase(std::remove_if(inherited.begin(), inherited.end(),
                                   [&](RuntimeMethod const &base) {
                                       return std::any_of(own.begin(), own.end(), [&](RuntimeMethod const &method) {
                                           return RuntimeMethodOverrides(base.header, method.header);
                                       });
                                   }),
                    inherited.end());
    inherited.insert(inherited.end(), own.begin(), own.end());
    return inherited;
}

static ObjectType const *FindAdapterConflict(checker::Checker *checker, ObjectType const *type,
                                             std::vector<ObjectType const *> const &ancestors, BridgePlan const &plan)
{
    auto *required = plan.requirement;
    auto *implementation = plan.implementation.signature;
    auto header = plan.Header();
    auto name = required->Function()->Id()->Name();
    for (auto const &method : OwnRuntimeMethods(checker, type, name)) {
        if (method.header->HasSignatureFlag(SignatureFlags::BRIDGE)) {
            if (SameMethodRole(required, method.header) &&
                checker::RuntimeSignatureOverrides(checker::RuntimeSignature(method.header), header)) {
                return type;
            }
        } else if (AdapterConflictsWith(checker, required, header, implementation, method.header, false)) {
            return type;
        }
    }
    for (auto const &method : InheritedRuntimeMethods(checker, type, name)) {
        if (SameMethodRole(required, method.header) &&
            checker::RuntimeSignatureOverrides(checker::RuntimeSignature(method.header), header) &&
            (method.header->HasSignatureFlag(SignatureFlags::FINAL) ||
             !SourceImplementationOverrides(checker, implementation, method.implementation.signature))) {
            return method.implementation.owner;
        }
    }
    for (auto *ancestor : ancestors) {
        if (!ancestor->IsInterface()) {
            continue;
        }
        for (auto const &method : OwnRuntimeMethods(checker, ancestor, name)) {
            if (AdapterConflictsWith(checker, required, header, implementation, method.header, true)) {
                return ancestor;
            }
        }
    }
    return nullptr;
}

static bool CheckRuntimeImplementation(checker::Checker *checker, ObjectType const *type, Signature const *required)
{
    auto name = required->Function()->Id()->Name();
    auto inherited = InheritedRuntimeMethods(checker, type, name);
    auto own = OwnRuntimeMethods(checker, type, name);
    // The runtime first resolves a surviving superclass implementation. Only
    // methods overriding that selected header can compete with it. In
    // particular, a Marker bridge cannot displace an inherited Object method.
    // With no surviving superclass match, all matching own methods compete,
    // including an original source method and a generated bridge to that body.
    auto count = [&](Signature const *target) {
        return std::count_if(own.begin(), own.end(), [&](RuntimeMethod const &method) {
            return RuntimeMethodOverrides(target, method.header);
        });
    };
    bool inheritedImplementation = false;
    for (auto const &base : inherited) {
        if (!RuntimeMethodOverrides(required, base.header)) {
            continue;
        }
        bool replaced = std::any_of(own.begin(), own.end(), [&](RuntimeMethod const &method) {
            return RuntimeMethodOverrides(base.header, method.header);
        });
        if (!replaced) {
            // Erasure can make an inherited read(T) header match read(B)
            // although its applied parameter Other does not accept B. A new
            // narrow adapter cannot displace that superclass entry; widening
            // it would also replace the independent Parent<Other> contract.
            if (!CanImplementMethod(checker, required, base.implementation.signature)) {
                auto *definition = type->GetDeclNode()->AsClassDefinition();
                auto const &position = definition->Ident() != nullptr ? definition->Ident()->Start()
                                                                     : definition->Start();
                checker->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {name, base.implementation.owner}, position);
                return false;
            }
            inheritedImplementation = true;
        }
    }
    if (!inheritedImplementation && count(required) > 1) {
        ReportAmbiguousImplementation(checker, type, required);
        return false;
    }
    return true;
}

static ir::MethodDefinition *BuildAdapter(public_lib::Context *context, ir::ClassDefinition *definition,
                                          BridgePlan const &plan)
{
    auto *required = plan.requirement;
    auto implementation = plan.implementation;
    auto *checker = context->GetChecker();
    auto *header = plan.annotations;
    std::vector<ir::AstNode *> nodes;
    auto type = [&](checker::Type *value) {
        nodes.push_back(context->AllocNode<ir::OpaqueTypeNode>(value, context->Allocator()));
        return nodes.size();
    };
    auto name = required->Function()->Id()->Name().Mutf8();
    std::ostringstream source;
    bool const abstractBody = implementation.signature->HasSignatureFlag(SignatureFlags::ABSTRACT) &&
                              !checker::IsInterfaceDefaultMethod(implementation.signature);
    if (abstractBody) {
        source << "abstract ";
    }
    auto *function = required->Function();
    if (function->IsGetter()) {
        source << "get ";
    } else if (function->IsSetter()) {
        source << "set ";
    }
    ArenaVector<ir::Expression *> parameterNodes(context->Allocator()->Adapter());
    std::vector<ir::Identifier *> parameters;
    for (size_t index = 0; index < header->ArgCount(); ++index) {
        auto *identifier = Gensym(context);
        parameters.push_back(identifier);
        auto *parameter = context->AllocNode<ir::ParameterExpression>(identifier, index >= header->MinArgCount(),
                                                                      context->Allocator());
        parameter->SetTypeAnnotation(
            context->AllocNode<ir::OpaqueTypeNode>(header->Params()[index]->TsType(), context->Allocator()));
        parameter->TypeAnnotation()->SetParent(identifier);
        parameterNodes.push_back(parameter);
    }
    ir::Identifier *rest = nullptr;
    if (header->HasRestParameter()) {
        rest = Gensym(context);
        auto *spread = context->AllocNode<ir::SpreadElement>(ir::AstNodeType::REST_ELEMENT, context->Allocator(), rest);
        auto *parameter = context->AllocNode<ir::ParameterExpression>(spread, false, context->Allocator());
        parameter->SetTypeAnnotation(
            context->AllocNode<ir::OpaqueTypeNode>(header->RestVar()->TsType(), context->Allocator()));
        parameter->TypeAnnotation()->SetParent(spread);
        parameterNodes.push_back(parameter);
    }
    nodes.push_back(context->AllocNode<ir::SequenceExpression>(std::move(parameterNodes)));
    source << name << "(@@[E" << nodes.size() << ')';
    auto identifier = [&](ir::Identifier *value) {
        nodes.push_back(value->CloneReference(context->Allocator(), nullptr));
        return nodes.size();
    };
    if (!function->IsSetter()) {
        source << ": @@T" << type(header->ReturnType());
    }
    if (abstractBody) {
        source << ';';
    } else {
        auto *adapted = checker->AdjustForTypeParameters(required, implementation.signature);
        ES2PANDA_ASSERT(adapted != nullptr);
        auto *target = ApplyMethodBounds(checker, adapted);
        source << " { ";
        if (!function->IsSetter()) {
            source << "return ";
        }
        std::ostringstream forwarding;
        auto const &members = implementation.owner->InstanceMethods(checker);
        auto *group = members.at(implementation.signature->Function()->Id()->Name())->TsType()->AsMethodType();
        ArenaVector<Signature const *> selected(context->Allocator()->Adapter());
        selected.push_back(implementation.signature);
        ArenaVector<ir::Expression *> referenceArgs(context->Allocator()->Adapter());
        referenceArgs.push_back(context->AllocNode<ir::OpaqueTypeNode>(const_cast<ObjectType *>(implementation.owner),
                                                                       context->Allocator()));
        referenceArgs.push_back(
            context->AllocNode<ir::OpaqueTypeNode>(group->WithSignatures(std::move(selected)), context->Allocator()));
        referenceArgs.push_back(context->AllocNode<ir::ThisExpression>());
        auto *reference = context->AllocNode<ir::IntrinsicNode>(
            implementation.owner->GetDeclNode() == definition ? "virtualmethod" : "directmethod",
            std::move(referenceArgs));
        for (auto *argument : reference->Arguments()) {
            argument->SetParent(reference);
        }
        nodes.push_back(reference);
        forwarding << "@@E" << nodes.size();
        if (!required->TypeParams().empty()) {
            forwarding << '<';
            for (size_t index = 0; index < required->TypeParams().size(); ++index) {
                if (index != 0) {
                    forwarding << ", ";
                }
                forwarding << "@@T" << type(target->TypeParams()[index]);
            }
            forwarding << '>';
        }
        forwarding << '(';
        for (size_t index = 0; index < parameters.size(); ++index) {
            if (index != 0) {
                forwarding << ", ";
            }
            forwarding << "@@I" << identifier(parameters[index]) << " as @@T"
                       << type(target->Params()[index]->TsType());
        }
        if (rest != nullptr) {
            if (!parameters.empty()) {
                forwarding << ", ";
            }
            forwarding << "...(@@I" << identifier(rest) << " as @@T" << type(target->RestVar()->TsType()) << ')';
        }
        forwarding << ')';
        auto *forwarded = context->parser->CreateFormattedExpression(forwarding.str(), nodes);
        nodes.push_back(forwarded);
        source << "@@E" << nodes.size();
        if (!function->IsSetter() && header->ReturnType()->IsReferenceType()) {
            source << " as @@T" << type(header->ReturnType());
        }
        source << "; }";
    }
    auto *method = context->parser->CreateFormattedClassMethodDefinition(source.str(), nodes)->AsMethodDefinition();
    auto modifiers = static_cast<ir::ModifierFlags>(required->Function()->Modifiers() &
                                                    (ir::ModifierFlags::PUBLIC | ir::ModifierFlags::PROTECTED));
    method->AddModifiers(modifiers);
    method->Function()->AddModifiers(modifiers);
    method->SetBridge(
        context->Allocator()->New<ir::MethodBridge>(ir::MethodBridge {required, implementation.signature}));
    method->SetParent(definition);
    return method;
}

static void CheckAdapter(public_lib::Context *context, ir::ClassDefinition *definition, ir::MethodDefinition *method)
{
    definition->EmplaceBody(method);
    auto *checker = context->GetChecker();
    auto *binder = checker->Binder();
    auto *scope = definition->Scope();
    auto entered = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, scope);
    varbinder::BoundContext binding {binder->GetRecordTable(), definition, true};
    CheckLoweredNode(binder, checker, method);
    // Coverage is directional: a nonreturning adapter can implement a returning
    // entry. Its actual checked header must still accept the required inputs.
    ES2PANDA_ASSERT(checker->IsAnyError() ||
                    checker::RuntimeSignatureOverrides(method->BridgeDeclaration(), method->Function()->Signature()));
}

// Emitted class methods must not replace ancestor methods that they do not
// override in the source hierarchy. This includes unrelated applied parameters
// as well as different method-binder counts; checking counts alone misses a
// class parameter whose erased bound accepts more than the symbolic type.
// Fixed/rest declarations can also lower to the same parameter slots.
static bool HasRuntimeOverrideConflict(checker::Checker *checker, std::vector<ObjectType const *> const &ancestors,
                                       Signature const *signature)
{
    // LEGACY: synthetic functions are omitted from this declaration check.
    // Generated bridges have separate collision validation; other synthetic
    // method families still require an audit before removing this exemption.
    if (signature->Function()->IsSynthetic() || !IsInstanceEntry(signature)) {
        return false;
    }
    for (auto *ancestor : ancestors) {
        auto const &methods = ancestor->InstanceMethods(checker);
        auto found = methods.find(signature->Function()->Id()->Name());
        if (found == methods.end() || !found->second->TsType()->IsMethodType()) {
            continue;
        }
        for (auto *candidate : found->second->TsType()->AsMethodType()->CallSignatures()) {
            if (!IsInstanceEntry(candidate) || !RuntimeMethodOverrides(candidate, signature)) {
                continue;
            }
            if (!SourceImplementationOverrides(checker, signature, candidate)) {
                return true;
            }
        }
    }
    return false;
}

static void CreateAdapters(public_lib::Context *context, ir::ClassDefinition *definition)
{
    if (definition->HasAnyModifier(ir::ModifierFlags::DECLARE | ir::ModifierFlags::FUNCTIONAL)) {
        return;
    }
    auto *checker = context->GetChecker();
    auto *type = definition->TsType()->AsObjectType();
    auto ancestors = checker::CollectSupertypes(type);
    auto const &position = definition->Ident() != nullptr ? definition->Ident()->Start() : definition->Start();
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
    std::map<util::StringView, std::vector<BridgePlan>> plans;
    for (auto *owner : ancestors) {
        for (auto const &[name, member] : owner->InstanceMethods(checker)) {
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                if (!IsInstanceEntry(required)) {
                    continue;
                }
                std::optional<MethodDeclaration> implementation;
                auto *own = FindImplementation(checker, type, required, !owner->IsInterface(), type);
                if (checker->IsAnyError()) {
                    return;
                }
                if (own != nullptr) {
                    implementation = MethodDeclaration {type, own};
                } else {
                    // An already implemented interface is its superclass's
                    // responsibility. An own override still needs the analysis
                    // above: its adapter can introduce new override edges.
                    if (!owner->IsInterface() ||
                        (type->SuperType() != nullptr && checker->Relation()->IsSubtypeOf(type->SuperType(), owner))) {
                        continue;
                    }
                    implementation = FindInheritedImplementation(checker, type, owner, required, ancestors);
                    if (checker->IsAnyError()) {
                        return;
                    }
                }
                if (!implementation.has_value() ||
                    (implementation->owner->IsInterface() &&
                     !checker::IsInterfaceDefaultMethod(implementation->signature))) {
                    if (!definition->HasAnyModifier(ir::ModifierFlags::ABSTRACT) && owner->IsInterface()) {
                        checker->LogError(diagnostic::MISSING_OVERRIDE_OF_ABSTRACT_METH,
                                          {type->Name(), name, required, owner->Name()}, position);
                        return;
                    }
                    continue;
                }
                // An abstract class method is still the implementation. When
                // its declaration needs another runtime header, emit an abstract
                // adapter declaration; never revive an interface default body.
                if (checker::RuntimeSignatureOverrides(required, implementation->signature) &&
                    (!implementation->owner->IsInterface() ||
                     InterfaceDispatchMatchesImplementation(checker, owner, required, *implementation, ancestors))) {
                    continue;
                }
                BridgePlan plan {required, *implementation,
                                 HeaderAnnotations(checker, required->Function()->Signature())};
                auto &family = plans[name];
                // Emit broader headers first. A single adapter can then cover
                // related bounds with the same target, without introducing two
                // matching methods into an interface's runtime implementation.
                auto before = std::find_if(family.begin(), family.end(), [&](BridgePlan const &existing) {
                    return SameMethodRole(existing.requirement, required) &&
                           checker::RuntimeSignatureOverrides(existing.Header(), plan.Header()) &&
                           !checker::RuntimeSignatureOverrides(plan.Header(), existing.Header());
                });
                family.insert(before, plan);
            }
        }
    }
    for (auto const &[name, family] : plans) {
        for (auto const &plan : family) {
            if (auto *adapter = FindAdapter(definition, plan.requirement); adapter != nullptr) {
                if (!SameImplementation(checker, adapter->Bridge()->implementation, plan.implementation.signature)) {
                    checker->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {name, type}, position);
                    return;
                }
                continue;
            }
            if (auto *conflict = FindAdapterConflict(checker, type, ancestors, plan); conflict != nullptr) {
                checker->LogError(diagnostic::BRIDGE_MEMBER_CONFLICT, {name, conflict}, position);
                return;
            }
            auto *adapter = BuildAdapter(context, definition, plan);
            CheckAdapter(context, definition, adapter);
            auto actual = checker::RuntimeSignature(adapter->Function()->Signature());
            ES2PANDA_ASSERT(checker->IsAnyError() || (checker::RuntimeSignatureOverrides(plan.Header(), actual) &&
                                                      checker::RuntimeSignatureOverrides(actual, plan.Header())));
        }
    }
    for (auto *owner : ancestors) {
        if (!owner->IsInterface() ||
            (type->SuperType() != nullptr && checker->Relation()->IsSubtypeOf(type->SuperType(), owner))) {
            continue;
        }
        for (auto const &[name, member] : owner->InstanceMethods(checker)) {
            (void)name;
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                if (IsInstanceEntry(required) && !CheckRuntimeImplementation(checker, type, required)) {
                    return;
                }
            }
        }
    }
}

bool MethodBridgesPhase::PerformForProgram(parser::Program *program)
{
    std::vector<ir::ClassDefinition *> definitions;
    program->Ast()->IterateRecursively([&definitions](ir::AstNode *node) {
        if (node->IsClassDefinition()) {
            definitions.push_back(node->AsClassDefinition());
        }
    });
    std::unordered_set<ir::ClassDefinition *> pending(definitions.begin(), definitions.end());
    auto emit = [&](auto &&self, ir::ClassDefinition *definition) -> void {
        if (pending.erase(definition) == 0) {
            return;
        }
        // Collision checks include already generated superclass adapters, even
        // when the source declares that superclass after its subclass.
        auto *parent = definition->TsType()->AsObjectType()->SuperType();
        if (parent != nullptr && parent->GetDeclNode() != nullptr && parent->GetDeclNode()->IsClassDefinition()) {
            self(self, parent->GetDeclNode()->AsClassDefinition());
        }
        CreateAdapters(Context(), definition);
    };
    for (auto *definition : definitions) {
        emit(emit, definition);
    }
    return true;
}
}  // namespace ark::es2panda::compiler
