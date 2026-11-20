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

#include "checker/declarations.h"
#include "checker/scopeContext.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeParameter.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "genericBridgesLowering.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classDefinition.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/opaqueTypeNode.h"
#include "ir/ts/tsInterfaceBody.h"

#include <sstream>

namespace ark::es2panda::compiler {

std::string GenericBridgesPhase::BuildMethodSignature(ir::ScriptFunction const *derivedFunction,
                                                      checker::Signature const *baseSignature,
                                                      std::vector<ir::AstNode *> &typeNodes) const noexcept
{
    std::ostringstream signature {};
    auto const &functionName = derivedFunction->Id()->Name().Mutf8();

    // Add method type prefix (get/set for accessors)
    if (derivedFunction->IsGetter()) {
        signature << "get ";
    } else if (derivedFunction->IsSetter()) {
        signature << "set ";
    }

    signature << functionName << '(';

    // Add parameters
    auto const &baseParameters = baseSignature->Params();
    auto const &derivedParameters = derivedFunction->Signature()->Params();
    auto const parameterNumber = baseParameters.size();

    for (std::size_t i = 0U; i < parameterNumber; ++i) {
        if (i != 0U) {
            signature << ", ";
        }

        signature << derivedParameters[i]->Name().Utf8();

        // Add base parameter type
        typeNodes.emplace_back(AllocOpaqueTypeNode(baseParameters[i]->TsType()));
        signature << ": @@T" << typeNodes.size();
    }

    signature << ")";

    // Add return type (not for setters)
    if (!derivedFunction->IsSetter()) {
        typeNodes.emplace_back(AllocOpaqueTypeNode(baseSignature->ReturnType()));
        signature << ": @@T" << typeNodes.size();
    }

    signature << " ";
    return signature.str();
}

std::string GenericBridgesPhase::BuildMethodBody(ir::ClassDefinition const *classDefinition,
                                                 ir::ScriptFunction const *derivedFunction,
                                                 checker::Type const *returnType,
                                                 std::vector<ir::AstNode *> &typeNodes) const noexcept
{
    std::ostringstream body {};
    auto const &functionName = derivedFunction->Id()->Name().Mutf8();

    typeNodes.emplace_back(AllocOpaqueTypeNode(classDefinition->TsType()));
    auto const classTypeIndex = typeNodes.size();

    if (derivedFunction->IsSetter()) {
        body << "{ (this as @@T" << classTypeIndex << ")." << functionName
             << BuildSetterAssignment(derivedFunction, typeNodes) << "; }";
        return body.str();
    }

    body << "{ return (this as @@T" << classTypeIndex << ")." << functionName;
    if (!derivedFunction->IsGetter()) {
        body << BuildMethodCall(derivedFunction, typeNodes);
    }
    // A bridge exposes the base signature after erasing its type parameters to
    // their constraints. Adapt reference results just as we adapt its arguments:
    // Holder<Derived> is not ordinarily assignable to the erased Holder<Base>.
    if (returnType->IsReferenceType()) {
        typeNodes.emplace_back(AllocOpaqueTypeNode(returnType));
        body << " as @@T" << typeNodes.size();
    }
    body << "; }";
    return body.str();
}

std::string GenericBridgesPhase::BuildSetterAssignment(ir::ScriptFunction const *derivedFunction,
                                                       std::vector<ir::AstNode *> &typeNodes) const noexcept
{
    std::ostringstream assignment {};
    auto const &derivedParameters = derivedFunction->Signature()->Params();

    for (std::size_t i = 0U; i < derivedParameters.size(); ++i) {
        if (i != 0U) {
            assignment << ", ";
        }

        assignment << " = ";
        assignment << derivedParameters[i]->Name().Utf8();

        // Add derived parameter type for casting
        typeNodes.emplace_back(AllocOpaqueTypeNode(derivedParameters[i]->TsType()));
        assignment << " as @@T" << typeNodes.size();
    }

    return assignment.str();
}

std::string GenericBridgesPhase::BuildMethodCall(ir::ScriptFunction const *derivedFunction,
                                                 std::vector<ir::AstNode *> &typeNodes) const noexcept
{
    std::ostringstream call {};
    call << "(";
    auto const &derivedParameters = derivedFunction->Signature()->Params();

    for (std::size_t i = 0U; i < derivedParameters.size(); ++i) {
        if (i != 0U) {
            call << ", ";
        }

        call << derivedParameters[i]->Name().Utf8();

        // Add derived parameter type for casting
        typeNodes.emplace_back(AllocOpaqueTypeNode(derivedParameters[i]->TsType()));
        call << " as @@T" << typeNodes.size();
    }

    call << ")";
    return call.str();
}

ir::OpaqueTypeNode *GenericBridgesPhase::AllocOpaqueTypeNode(checker::Type const *type) const noexcept
{
    return Context()->AllocNode<ir::OpaqueTypeNode>(const_cast<checker::Type *>(type), Context()->Allocator());
}

std::string GenericBridgesPhase::CreateMethodDefinitionString(ir::ClassDefinition const *classDefinition,
                                                              checker::Signature const *baseSignature,
                                                              ir::ScriptFunction const *derivedFunction,
                                                              std::vector<ir::AstNode *> &typeNodes) const noexcept
{
    constexpr std::size_t SOURCE_CODE_LENGTH = 128U;
    std::string result {};
    result.reserve(2U * SOURCE_CODE_LENGTH);

    // Build method signature (name, parameters, return type)
    std::string signature = BuildMethodSignature(derivedFunction, baseSignature, typeNodes);

    // Build method body (implementation)
    std::string body = BuildMethodBody(classDefinition, derivedFunction, baseSignature->ReturnType(), typeNodes);

    result = signature + body;
    return result;
}

void GenericBridgesPhase::AddGenericBridge(ir::ClassDefinition const *const classDefinition,
                                           ir::MethodDefinition *const methodDefinition,
                                           checker::Signature const *baseSignature,
                                           ir::ScriptFunction *const derivedFunction) const
{
    auto *parser = Context()->parser;
    std::vector<ir::AstNode *> typeNodes {};
    ES2PANDA_ASSERT(baseSignature);
    typeNodes.reserve(2U * baseSignature->Params().size() + 2U);

    auto const sourceCode = CreateMethodDefinitionString(classDefinition, baseSignature, derivedFunction, typeNodes);

    auto *const bridgeMethodDefinition = parser->CreateFormattedClassMethodDefinition(sourceCode, typeNodes);
    ES2PANDA_ASSERT(bridgeMethodDefinition != nullptr);
    auto *const bridgeMethod = bridgeMethodDefinition->AsMethodDefinition();
    ES2PANDA_ASSERT(bridgeMethod != nullptr && methodDefinition->Id() != nullptr);

    auto configureModifiersAndFlags = [](auto *target, auto *source) {
        target->AddModifiers(source->Modifiers());
        target->ClearModifiers(ir::ModifierFlags::NATIVE | ir::ModifierFlags::ABSTRACT);
        target->AddAstNodeFlags(source->GetAstNodeFlags());
    };

    configureModifiersAndFlags(bridgeMethod, methodDefinition);
    bridgeMethod->SetParent(const_cast<ir::ClassDefinition *>(classDefinition));
    configureModifiersAndFlags(bridgeMethod->Function(), methodDefinition->Function());
    // The adapter implements this declaration's erased calling convention.
    bridgeMethod->Function()->SetOriginalNode(const_cast<ir::ScriptFunction *>(baseSignature->Function()));

    auto *varBinder = Context()->GetChecker()->Binder();
    auto *scope = NearestScope(methodDefinition);
    auto scopeGuard = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, scope);
    ScopesInitPhase::RunExternalNode(bridgeMethod, varBinder);

    varbinder::BoundContext boundCtx {varBinder->GetRecordTable(), const_cast<ir::ClassDefinition *>(classDefinition),
                                      true};
    varBinder->ResolveReferencesForScopeWithContext(bridgeMethod, scope);

    auto *checker = Context()->GetChecker();
    auto const checkerCtx = checker::SavedCheckerContext(
        checker, checker::CheckerStatus::IN_CLASS | checker::CheckerStatus::IGNORE_VISIBILITY,
        classDefinition->TsType()->AsObjectType());
    auto scopeCtx = checker::ScopeContext(checker, scope);

    checker::BuildFunctionSignature(checker, bridgeMethod->Function());
    auto *signature = bridgeMethod->Function()->Signature();
    auto flags = signature->Flags();
    flags |= checker::SignatureFlags::BRIDGE;
    bridgeMethod->Function()->SetSignature(signature->WithFlags(flags));

    auto *const bridgeMethodType = checker::BuildMethodType(checker, bridgeMethod->Function());
    // A source overload check would conflate a concrete primitive with an
    // erased parameter bound before primitive lowering establishes their ABIs.
    bridgeMethod->SetTsType(bridgeMethodType);

    checker->Analyzer().CheckNode(bridgeMethod->Function()->Body());
}

static bool HasRuntimeBridge(ir::MethodDefinition const *method, checker::Signature const *base,
                             checker::TypeRelation *relation)
{
    auto *signature = method->Function()->Signature();
    if (signature != nullptr && signature->HasSignatureFlag(checker::SignatureFlags::BRIDGE) &&
        checker::RuntimeSignatureOverrides(relation, base, signature)) {
        return true;
    }
    return std::any_of(method->Overloads().begin(), method->Overloads().end(),
                       [&](auto *overload) { return HasRuntimeBridge(overload, base, relation); });
}

void GenericBridgesPhase::ProcessScriptFunction(ir::ClassDefinition const *const classDefinition,
                                                ir::ScriptFunction *const baseFunction,
                                                ir::MethodDefinition *const derivedMethod,
                                                checker::Substitution const &baseConstraints) const
{
    auto *const checker = Context()->GetChecker();
    auto *const relation = checker->Relation();

    ES2PANDA_ASSERT(baseFunction != nullptr && baseFunction->Signature() != nullptr);
    if (baseFunction->Signature()->HasSignatureFlag(checker::SignatureFlags::BRIDGE) ||
        HasRuntimeBridge(derivedMethod, baseFunction->Signature(), relation)) {
        return;
    }

    //  We are not interested in functions that either don't have type parameters at all
    //  or have type parameters that are not modified in the derived class
    auto const *baseSignature1 = baseFunction->Signature()->Substitute(relation, &baseConstraints);
    if (baseSignature1 == baseFunction->Signature()) {
        return;
    }

    ir::ScriptFunction *derivedFunction = nullptr;
    auto *methodType = derivedMethod->Id()->Variable()->TsType()->AsMethodType();
    for (auto *signature : methodType->CallSignatures()) {
        // Ark dispatch permits covariant reference returns and contravariant
        // reference parameters. Different descriptors alone do not require a bridge.
        if (checker::RuntimeSignatureOverrides(relation, baseFunction->Signature(), signature)) {
            return;
        }
        if (checker->Overrides(signature->Function(), baseFunction)) {
            derivedFunction = signature->Function();
        }
    }

    if (derivedFunction != nullptr && derivedFunction != baseFunction) {
        AddGenericBridge(classDefinition, derivedMethod, baseSignature1, derivedFunction);
    }
}

void GenericBridgesPhase::MaybeAddGenericBridges(ir::ClassDefinition const *const classDefinition,
                                                 ir::MethodDefinition *const baseMethod,
                                                 ir::MethodDefinition *const derivedMethod,
                                                 checker::Substitution const &baseConstraints) const
{
    ProcessScriptFunction(classDefinition, baseMethod->Function(), derivedMethod, baseConstraints);
    for (auto *const overload : baseMethod->Overloads()) {
        ProcessScriptFunction(classDefinition, overload->Function(), derivedMethod, baseConstraints);
    }
}

static ir::MethodDefinition *FindBridgeCandidate(ir::ClassDefinition const *const classDefinition,
                                                 ir::MethodDefinition *baseMethod)
{
    auto const &classBody = classDefinition->Body();

    // Skip `static`, `final` and special methods...
    bool const isSpecialMethodKind =
        (baseMethod->Kind() != ir::MethodDefinitionKind::METHOD &&
         baseMethod->Kind() != ir::MethodDefinitionKind::GET && baseMethod->Kind() != ir::MethodDefinitionKind::SET);
    if (isSpecialMethodKind || baseMethod->HasAnyModifier(ir::ModifierFlags::STATIC) ||
        baseMethod->HasAnyModifier(ir::ModifierFlags::FINAL) ||
        baseMethod->Id()->Name().Utf8().find("lambda_invoke-") != std::string_view::npos) {
        return nullptr;
    }

    // Check if the derived class has any possible overrides of this method
    auto isOverridePred = [&name = baseMethod->Id()->Name()](ir::AstNode const *node) -> bool {
        return node->IsMethodDefinition() && !node->HasAnyModifier(ir::ModifierFlags::STATIC) &&
               node->AsMethodDefinition()->Id()->Name() == name;
    };
    auto it = std::find_if(classBody.cbegin(), classBody.end(), isOverridePred);
    return it == classBody.cend() ? nullptr : (*it)->AsMethodDefinition();
}

static bool HasBridgeCandidates(ir::ClassDefinition const *const classDefinition,
                                ArenaVector<ir::AstNode *> const &items)
{
    for (auto *item : items) {
        if (item->IsMethodDefinition()) {
            auto method = item->AsMethodDefinition();
            auto derivedMethod = FindBridgeCandidate(classDefinition, method);
            if (derivedMethod != nullptr) {
                return true;
            }
        }
    }
    return false;
}

void GenericBridgesPhase::CreateGenericBridges(ir::ClassDefinition const *const classDefinition,
                                               checker::Substitution const &baseConstraints,
                                               ArenaVector<ir::AstNode *> const &items) const
{
    for (auto *item : items) {
        if (item->IsMethodDefinition()) {
            // Skip `static`, `final` and special methods...
            auto *const method = item->AsMethodDefinition();
            auto derivedMethod = FindBridgeCandidate(classDefinition, method);
            if (derivedMethod != nullptr) {
                MaybeAddGenericBridges(classDefinition, method, derivedMethod, baseConstraints);
            }
        }
    }
}

checker::Substitution GenericBridgesPhase::GetBaseConstraints(ArenaVector<checker::Type *> const &typeParameters) const
{
    checker::Substitution constraints {};
    for (auto *parameter : typeParameters) {
        auto *typeParameter = parameter->AsTypeParameter();
        Context()->GetChecker()->EmplaceSubstituted(&constraints, typeParameter, typeParameter->GetConstraintType());
    }
    return constraints;
}

static std::unordered_set<checker::ObjectType *> CollectInterfacesTransitive(checker::ObjectType *type)
{
    std::unordered_set<checker::ObjectType *> collected;

    auto traverse = [&collected](auto &&self, checker::ObjectType *t) {
        if (!collected.insert(t).second) {
            return;
        }
        for (auto itf : t->Interfaces()) {
            self(self, itf);
        }
    };
    for (auto itf : type->Interfaces()) {
        traverse(traverse, itf);
    }
    return collected;
}

void GenericBridgesPhase::ProcessInterfaces(ir::ClassDefinition *const classDefinition) const
{
    auto interfaces = CollectInterfacesTransitive(classDefinition->TsType()->AsObjectType());

    for (auto const *interfaceType : interfaces) {
        auto const &typeParameters = interfaceType->GetConstOriginalBaseType()->AsObjectType()->TypeArguments();
        if (!typeParameters.empty()) {
            auto const &interfaceBody = interfaceType->GetDeclNode()->AsTSInterfaceDeclaration()->Body()->Body();
            if (HasBridgeCandidates(classDefinition, interfaceBody)) {
                auto baseConstraints = GetBaseConstraints(typeParameters);
                ES2PANDA_ASSERT(interfaceType->GetDeclNode()->IsTSInterfaceDeclaration());
                CreateGenericBridges(classDefinition, baseConstraints, interfaceBody);
            }
        }
    }
}

void GenericBridgesPhase::ProcessClassWithGenericSupertype(const ir::ClassDefinition *const classDefinition,
                                                           const checker::ObjectType *const superType,
                                                           const ArenaVector<checker::Type *> &typeParameters) const
{
    auto baseConstraints = GetBaseConstraints(typeParameters);
    auto const &superClassBody = superType->GetDeclNode()->AsClassDefinition()->Body();
    CreateGenericBridges(classDefinition, baseConstraints, superClassBody);
    const ArenaVector<checker::ObjectType *> &interfaces = superType->Interfaces();
    for (const checker::ObjectType *const interface : interfaces) {
        auto interfaceConstraints =
            GetBaseConstraints(interface->GetConstOriginalBaseType()->AsObjectType()->TypeArguments());
        const auto &interfaceBody = interface->GetDeclNode()->AsTSInterfaceDeclaration()->Body()->Body();
        CreateGenericBridges(classDefinition, interfaceConstraints, interfaceBody);
    }
}

ir::ClassDefinition *GenericBridgesPhase::ProcessClassDefinition(ir::ClassDefinition *const classDefinition) const
{
    //  Check class interfaces.
    ProcessInterfaces(classDefinition);

    //  Check if the base class is a generic class.
    if (classDefinition->Super() == nullptr || classDefinition->Super()->TsType() == nullptr ||
        !classDefinition->Super()->TsType()->IsObjectType()) {
        return classDefinition;
    }

    const auto *superType = classDefinition->Super()->TsType()->AsObjectType();
    while (superType != nullptr) {
        auto const &typeParameters = superType->GetConstOriginalBaseType()->AsObjectType()->TypeArguments();
        if (!typeParameters.empty()) {
            ProcessClassWithGenericSupertype(classDefinition, superType, typeParameters);
        }

        superType = superType->SuperType();
    }

    return classDefinition;
}

bool GenericBridgesPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [this](ir::AstNode *ast) -> ir::AstNode * {
            if (ast->IsClassDefinition()) {
                return ProcessClassDefinition(ast->AsClassDefinition());
            }
            return ast;
        });

    return true;
}

}  // namespace ark::es2panda::compiler
