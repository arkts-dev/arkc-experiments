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
#include "checker/methodImplementations.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/methodBridgesLowering.h"
#include "compiler/lowering/util.h"
#include "compiler/tir/build.h"
#include "compiler/tir/transform.h"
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

#include <vector>

namespace ark::es2panda::compiler {
using checker::MethodBridge;
using checker::Signature;
using checker::SignatureFlags;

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

static ir::MethodDefinition *BuildAdapterHeader(public_lib::Context *context, ir::AstNode *definition,
                                                MethodBridge const &plan, bool hasBody)
{
    auto *allocator = context->Allocator();
    auto *required = plan.requirement;
    auto *requiredFunction = required->Function();
    auto implementation = plan.implementation;
    auto *header = HeaderAnnotations(context->GetChecker(), requiredFunction->Signature());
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
    auto *function = context->AllocNode<ir::ScriptFunction>(
        allocator,
        ir::ScriptFunction::ScriptFunctionData {
            nullptr, ir::FunctionSignature(nullptr, std::move(parameterNodes), returnType), functionFlags, modifiers});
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

static void CreateAdapter(public_lib::Context *context, ir::AstNode *definition, MethodBridge const &plan)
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
    if (auto *kind = plan.requirement->Kind()) {
        context->declaredCallableKinds.emplace(method->Function(), kind);
    }
    checker::BuildMethodSignature(checker, method);
    constraints.TryCheckConstraints();
    if (checker->IsAnyError()) {
        return;
    }
    if (method->Function()->Signature()->Kind() != nullptr) {
        auto *layout = context->bodyTransforms == nullptr
                           ? nullptr
                           : CreateEntryLayout(context, method->Function(), *context->bodyTransforms);
        if (layout == nullptr) {
            checker->LogError(diagnostic::POSTCONDITION_FAILED, {"bridge entry"}, method->Start());
            return;
        }
        context->entryLayouts.emplace(method->Function(), layout);
    }
    if (hasBody) {
        auto *target = implementation->ApplyTypeArguments(checker->Relation(), &substitution);
        ES2PANDA_ASSERT(target->HasFunction() &&
                         !target->HasSignatureFlag(SignatureFlags::STATIC | SignatureFlags::CONSTRUCTOR |
                                                   SignatureFlags::PRIVATE | SignatureFlags::BRIDGE));
        BuildBridgeBody(context, method->Function(), target);
    }
    ES2PANDA_ASSERT(checker->IsAnyError() || checker::RuntimeSignatureIsIdenticalTo(method->BridgeDeclaration(),
                                                                                method->Function()->Signature()));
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
    auto &methods = checker->Implementations();
    // Generated classes and field accessors now have signatures. Resolve all
    // of them before installing adapters into any overload group.
    for (auto *definition : definitions) {
        methods.Check(definition->AsTyped()->TsType()->AsObjectType());
        if (checker->IsAnyError()) {
            return true;
        }
    }
    auto const *transforms = Context()->bodyTransforms.get();
    for (auto const &[first, second] : methods.TakeMixedEntries()) {
        if (transforms != nullptr &&
            checker::RuntimeSignatureIsIdenticalTo(checker::RuntimeSignature(first, transforms->Prefix(first)),
                                                   checker::RuntimeSignature(second, transforms->Prefix(second)))) {
            auto *name = first->Function()->Id();
            checker->LogError(diagnostic::RUNTIME_OVERRIDE_CONFLICT, {name->Name(), first->Owner()}, name->Start());
            return true;
        }
    }
    for (auto *definition : definitions) {
        for (auto const &bridge : methods.Bridges(definition->AsTyped()->TsType()->AsObjectType())) {
            CreateAdapter(Context(), definition, bridge);
            if (checker->IsAnyError()) {
                return true;
            }
        }
    }
    return true;
}
}  // namespace ark::es2panda::compiler
