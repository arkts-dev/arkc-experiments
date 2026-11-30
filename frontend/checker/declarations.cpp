/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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
#include "checker/objectMembers.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "util/helpers.h"
#include "varbinder/binder.h"

#include <algorithm>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::checker {
Signature const *ComposeSignature(Checker *checker, ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                            varbinder::Variable *nameVar)
{
    auto *owner = checker->Analyzer().State().ContainingClass();
    auto flags = SignatureFlags::NO_OPTS;
    if (func->BridgeDeclaration() != nullptr) {
        flags |= SignatureFlags::BRIDGE;
    }
    const auto *returnTypeAnnotation = func->ReturnTypeAnnotation();
    if (returnTypeAnnotation == nullptr && func->HasReturnStatement()) {
        flags |= SignatureFlags::NEED_RETURN_TYPE;
    }
    if (returnTypeAnnotation != nullptr && returnTypeAnnotation->IsTSThisType()) {
        flags |= SignatureFlags::THIS_RETURN_TYPE;
    }
    if (owner != nullptr && owner->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        flags |= SignatureFlags::FINAL;
    }
    return checker->CreateSignature(signatureInfo, returnType, func, flags, owner, nameVar);
}

Type *ComposeReturnType(Checker *checker, ir::TypeNode *typeAnnotation, bool isAsync)
{
    if (typeAnnotation != nullptr) {
        return checker::TypeResolver(checker).Resolve(typeAnnotation);
    }
    return isAsync ? checker->CreatePromiseOf(checker->GlobalUndefinedType()) : checker->GlobalUndefinedType();
}

static varbinder::LocalVariable *SetupSignatureParameter(ir::ParameterExpression *param, Type *type)
{
    auto *const variable = param->Ident()->Variable();  // #23134
    if (variable == nullptr) {
        return nullptr;
    }
    param->Ident()->SetTsType(type);
    variable->SetTsType(type);
    return variable->AsLocalVariable();
}

// Should be moved to original ComposeSignatureInfo after AST fix
static bool AppendSignatureInfoParam(Checker *checker, SignatureInfo *sigInfo, ir::ParameterExpression *param)
{
    auto variable = SetupSignatureParameter(param, [checker, param]() {
        if (param->TypeAnnotation() != nullptr) {
            auto type = checker::TypeResolver(checker).Resolve(param->TypeAnnotation());
            return param->IsOptional() ? checker::CreateUnionType(checker, {type, checker->GlobalUndefinedType()})
                                       : type;
        }
        if (param->Ident()->TsType() != nullptr) {
            return param->Ident()->TsType();
        }

        if (!param->Ident()->IsErrorPlaceHolder() &&
            !checker->Analyzer().HasStatus(checker::CheckerStatus::IN_TYPE_INFER)) {
            checker->LogError(diagnostic::INFER_FAILURE_FUNC_PARAM, {param->Ident()->Name()}, param->Start());
        }

        return checker->GlobalTypeError();
    }());
    if (variable == nullptr) {  // #23134
        return false;
    }
    if (param->IsRestParameter()) {
        return true;
    }

    sigInfo->params.push_back(checker->Allocator()->New<SignatureParameter>(variable));
    if (!param->IsOptional()) {
        ++sigInfo->minArgCount;
    }
    ERROR_SANITY_CHECK(checker,
                       !param->IsOptional() || param->Ident()->TsType()->IsTypeError() ||
                           checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), param->Ident()->TsType()),
                       return false);
    return true;
}

static bool InitializeSignatureTypeParameters(Checker *checker, SignatureInfo *signatureInfo,
                                              ir::TSTypeParameterDeclaration *typeParams)
{
    if (typeParams == nullptr) {
        return true;
    }

    auto [typeParamTypes, ok] = checker->CreateUnconstrainedTypeParameters(typeParams);
    ES2PANDA_ASSERT(signatureInfo != nullptr);
    signatureInfo->typeParams = std::move(typeParamTypes);
    if (ok) {
        ok = checker->PrecheckTypeParameterConstraintCycles(typeParams);
    }
    if (!ok) {
        // A rejected declaration has no published parameter bounds. Do not
        // publish an invocable signature containing those unfinished binders.
        return false;
    }
    checker->AssignTypeParameterConstraints(typeParams);
    return true;
}

static bool AppendSignatureInfoParams(Checker *checker, SignatureInfo *signatureInfo,
                                      ArenaVector<ir::Expression *> const &params)
{
    for (auto *const paramExpr : params) {
        if (!paramExpr->IsParameterExpression()) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }

        auto *const param = paramExpr->AsParameterExpression();
        checker->CheckAnnotations(param);
        if (!AppendSignatureInfoParam(checker, signatureInfo, param)) {  // #23134
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }
    }

    return true;
}

static Type *ResolveRestParameterType(Checker *checker, ir::ParameterExpression *param)
{
    Type *paramType = nullptr;
    if (param->TypeAnnotation() != nullptr) {
        paramType = checker::TypeResolver(checker).Resolve(param->RestParameter()->TypeAnnotation());
    } else if (param->Ident()->TsType() != nullptr) {
        paramType = param->Ident()->TsType();
    }

    if (paramType == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());  // #23134
    } else if (paramType->IsTypeParameter()) {
        paramType = paramType->AsTypeParameter()->GetConstraintType();
    }

    return paramType;
}

static bool FinalizeRestParameter(Checker *checker, SignatureInfo *signatureInfo,
                                  ArenaVector<ir::Expression *> const &params)
{
    auto *const lastParam = params.empty() ? nullptr : params.back()->AsParameterExpression();
    if (lastParam == nullptr || !lastParam->IsRestParameter()) {
        return true;
    }

    Type *restParamType = ResolveRestParameterType(checker, lastParam);
    if (restParamType == nullptr) {
        return false;
    }

    ES2PANDA_ASSERT(restParamType != nullptr);
    if (!restParamType->IsAnyArrayOrTupleType()) {
        checker->LogError(diagnostic::ONLY_ARRAY_OR_TUPLE_FOR_REST, {}, lastParam->Start());
        restParamType = checker->GlobalTypeError();
    }

    signatureInfo->restVar = checker->Allocator()->New<SignatureParameter>(
        SetupSignatureParameter(lastParam, restParamType));
    ES2PANDA_ASSERT(signatureInfo->restVar != nullptr);

    if (restParamType->IsTupleType() && restParamType->AsTupleType()->GetTupleSize() != 0U) {
        // A required tuple suffix follows every prefix position. An empty tuple
        // adds no required position and must not turn optional parameters into
        // required ones merely because a rest annotation was present.
        signatureInfo->minArgCount = static_cast<uint32_t>(signatureInfo->params.size());
    }

    return true;
}

SignatureInfo *ComposeSignatureInfo(Checker *checker, ir::TSTypeParameterDeclaration *typeParams,
                                    ArenaVector<ir::Expression *> const &params)
{
    auto *const signatureInfo = checker->CreateSignatureInfo();
    if (!InitializeSignatureTypeParameters(checker, signatureInfo, typeParams)) {
        return nullptr;
    }

    if (!AppendSignatureInfoParams(checker, signatureInfo, params)) {
        return nullptr;
    }

    if (!FinalizeRestParameter(checker, signatureInfo, params)) {
        return nullptr;
    }

    return signatureInfo;
}

static void ValidateMainSignature(Checker *checker, ir::ScriptFunction *func)
{
    if (func->Params().size() >= 2U) {
        checker->LogError(diagnostic::MAIN_INVALID_ARG_COUNT, {}, func->Start());
        return;
    }

    if (func->Params().size() == 1) {
        auto const *const param = func->Params()[0]->AsParameterExpression();

        if (param->IsRestParameter()) {
            checker->LogError(diagnostic::MAIN_WITH_REST, {}, param->Start());
        }

        const auto paramType = param->Variable()->TsType();
        if (!paramType->IsArrayType() || !paramType->AsArrayType()->ElementType()->IsStringType()) {
            checker->LogError(diagnostic::MAIN_PARAM_NOT_ARR_OF_STRING, {}, param->Start());
        }
    }
}

void BuildFunctionSignature(Checker *checker, ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(func != nullptr);
    bool isArrow = func->IsArrow();
    // note(Ekko): For extenal function overload, need to not change ast tree, for arrow type, need perferred type.
    if (func->Signature() != nullptr && !isArrow) {
        return;
    }
    auto *nameVar = isArrow ? nullptr : func->Id()->Variable();
    auto funcName = nameVar == nullptr ? util::StringView() : nameVar->Name();

    if (func->IsConstructor() && func->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        checker->LogError(diagnostic::INVALID_DECORATOR_CONSTRUCTOR, {}, func->Start());
        return;
    }

    if ((func->IsConstructor() || !func->HasAnyModifier(ir::ModifierFlags::STATIC)) && !func->IsArrow()) {
        if (!func->Scope()->ParamScope()->Params().empty()) {
            func->Scope()->ParamScope()->Params().front()->SetTsType(checker->Analyzer().State().ContainingClass());
        }
    }
    auto *signatureInfo = ComposeSignatureInfo(checker, func->TypeParams(), func->Params());

    Type *returnType = func->GetPreferredReturnType() != nullptr
                           ? func->GetPreferredReturnType()
                           : ComposeReturnType(checker, func->ReturnTypeAnnotation(), func->IsAsyncFunc());

    auto *signature = ComposeSignature(checker, func, signatureInfo, returnType, nameVar);
    if (signature == nullptr) {  // #23134
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }

    func->SetSignature(signature);

    if (funcName.Is(compiler::Signatures::MAIN) &&
        func->Scope()->Name().Utf8().find(compiler::Signatures::GLOBAL_CLASS) != std::string::npos) {
        func->AddFlag(ir::ScriptFunctionFlags::ENTRY_POINT);
    }
    if (func->IsEntryPoint()) {
        ValidateMainSignature(checker, func);
    }

    checker->Binder()->BuildFunctionName(func);
}

checker::MethodType *BuildMethodType(Checker *checker, ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(!func->IsArrow());
    ES2PANDA_ASSERT(func != nullptr);
    auto *ident = func->Id();
    MethodType *funcType = checker->Allocator()->New<MethodType>(
        checker->Types(), ident->Name(),
        ArenaVector<Signature const *> {{func->Signature()}, checker->Allocator()->Adapter()});
    funcType->SetVariable(ident->Variable());
    return funcType;
}

// A rest parameter and an array parameter occupy the same emitted slot. Keep
// the source redeclaration diagnostic when their full source types also agree.
static bool HaveSamePrimaryParameters(TypeRelation *relation, Signature const *first, Signature const *second)
{
    if (first->HasRestParameter() == second->HasRestParameter()) {
        // Report collisions between two rest declarations using their emitted signatures.
        return !first->HasRestParameter() && SignatureParametersIdentical(relation, first, second);
    }
    auto *rest = first->HasRestParameter() ? first : second;
    auto *fixed = first->HasRestParameter() ? second : first;
    if (rest->ArgCount() + 1U != fixed->ArgCount()) {
        return false;
    }
    for (size_t index = 0; index < rest->ArgCount(); ++index) {
        if (!relation->IsIdenticalTo(rest->Params()[index]->TsType(), fixed->Params()[index]->TsType())) {
            return false;
        }
    }
    return relation->IsIdenticalTo(rest->RestVar()->TsType(), fixed->Params().back()->TsType());
}

static bool HasInvalidParameter(Signature const *signature)
{
    return (signature->HasRestParameter() && ContainsTypeError(signature->RestVar()->TsType())) ||
           std::any_of(signature->Params().begin(), signature->Params().end(),
                       [](auto *parameter) { return ContainsTypeError(parameter->TsType()); });
}

static void CheckOverload(Checker *checker, MethodType const *method, Signature const *overload,
                          lexer::SourcePosition const &position)
{
    if (method->Name().Is(ERROR_LITERAL)) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }
    // Error types permit recovery through the relation. They cannot prove a redeclaration.
    if (HasInvalidParameter(overload)) {
        return;
    }
    auto const &signatures = method->CallSignatures();
    auto *primary = signatures.front();
    if (!HasInvalidParameter(primary) && HaveSamePrimaryParameters(checker->Relation(), primary, overload)) {
        checker->LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {method->Name().Utf8()}, position);
        return;
    }
    for (auto *signature : signatures) {
        if (HasInvalidParameter(signature)) {
            continue;
        }
        // Results and source fixed/rest syntax cannot distinguish overloads
        // whose emitted parameter lists coincide. Override checks run separately.
        if (RuntimeSignatureParametersIdentical(RuntimeSignature(signature), RuntimeSignature(overload))) {
            checker->LogError(diagnostic::FUNCTION_REDECL_BY_ASM_SIG, {method->Name().Utf8()}, position);
            return;
        }
    }
}

// Note: checker function is extracted to reduce the size of `BuildMethodSignature`
static bool CollectOverload(checker::Checker *checker, ir::MethodDefinition *method, MethodType *&funcType)
{
    for (ir::MethodDefinition *const currentFunc : method->Overloads()) {
        // Runtime adapters retain their own checked signature on the AST, but
        // do not become source overloads of the declaration they implement.
        if (currentFunc->BridgeDeclaration() != nullptr) {
            continue;
        }
        currentFunc->Function()->Id()->SetVariable(currentFunc->Id()->Variable());
        BuildFunctionSignature(checker, currentFunc->Function());
        if (currentFunc->Function()->Signature() == nullptr) {
            auto *methodId = method->Id();
            ES2PANDA_ASSERT(methodId != nullptr);
            methodId->Variable()->SetTsType(checker->GlobalTypeError());
            return false;
        }

        auto *const overloadType = BuildMethodType(checker, currentFunc->Function());
        CheckOverload(checker, funcType, currentFunc->Function()->Signature(), currentFunc->Start());

        if (currentFunc->TsType() == nullptr) {
            currentFunc->SetTsType(overloadType);
        }

        auto overloadSig = currentFunc->Function()->Signature();
        funcType = funcType->WithAddedSignature(overloadSig);
    }
    return true;
}

checker::Type *BuildMethodSignature(Checker *checker, ir::MethodDefinition *method)
{
    if (method->TsType() != nullptr) {
        return method->TsType();
    }
    auto *methodId = method->Id();
    method->Function()->Id()->SetVariable(methodId->Variable());
    BuildFunctionSignature(checker, method->Function());
    if (method->Function()->Signature() == nullptr) {
        return methodId->Variable()->SetTsType(checker->GlobalTypeError());
    }
    auto *funcType = BuildMethodType(checker, method->Function());
    if (method->BridgeDeclaration() == nullptr && !CollectOverload(checker, method, funcType)) {
        return checker->GlobalTypeError();
    }

    return methodId->Variable()->SetTsType(funcType);
}

void CheckAmbientInitializer(Checker *checker, ir::Identifier *ident, ir::Expression *init, ir::ModifierFlags flags)
{
    if ((flags & ir::ModifierFlags::DECLARE) != 0 && (flags & ir::ModifierFlags::ABSTRACT) == 0 &&
        init != nullptr && !init->IsUndefinedLiteral()) {
        checker->LogError(diagnostic::INITIALIZERS_IN_AMBIENT_CONTEXTS, {ident->Name()}, init->Start());
    }
}

static void ResolveDeclaredFieldsOfObject(Checker *checker, const ObjectType *type, varbinder::ClassScope *scope)
{
    for (auto &[_, it] : scope->InstanceFieldScope()->Bindings()) {
        (void)_;
        ES2PANDA_ASSERT(it->Declaration()->Node()->IsClassProperty());
        auto *classProp = it->Declaration()->Node()->AsClassProperty();
        CheckAmbientInitializer(checker, classProp->Id(), classProp->Value(), classProp->Modifiers());
        it->AddFlag(checker->GetAccessFlagFromNode(classProp));
        ObjectMemberQuery(checker).Insert(type, PropertyType::INSTANCE_FIELD, it->AsLocalVariable());
    }

    for (auto &[_, it] : scope->StaticFieldScope()->Bindings()) {
        (void)_;
        ES2PANDA_ASSERT(it->Declaration()->Node()->IsClassProperty());
        auto *classProp = it->Declaration()->Node()->AsClassProperty();
        CheckAmbientInitializer(checker, classProp->Id(), classProp->Value(), classProp->Modifiers());
        it->AddFlag(checker->GetAccessFlagFromNode(classProp));
        ObjectMemberQuery(checker).Insert(type, PropertyType::STATIC_FIELD, it->AsLocalVariable());
    }
}

// CC-OFFNXT(huge_method[C++], G.FUN.01-CPP) solid logic
static void ResolveDeclaredMethodsOfObject(Checker *checker, const ObjectType *type, varbinder::ClassScope *scope)
{
    for (auto &[_, it] : scope->InstanceMethodScope()->Bindings()) {
        (void)_;
        if (it->Declaration()->Node()->IsMethodDefinition()) {
            auto *method = it->Declaration()->Node()->AsMethodDefinition();
            auto *function = method->Function();
            ES2PANDA_ASSERT(function != nullptr);
            if (function->IsProxy() || method->BridgeDeclaration() != nullptr) {
                continue;
            }

            it->AddFlag(checker->GetAccessFlagFromNode(method));
            auto *funcType = BuildMethodSignature(checker, method);
            if (!funcType->IsTypeError()) {
                funcType->SetVariable(it);
            }
            it->SetTsType(funcType);
            method->SetTsType(funcType);
            ObjectMemberQuery(checker).Insert(type, PropertyType::INSTANCE_METHOD, it->AsLocalVariable());
        } else if (it->Declaration()->Node()->IsOverloadDeclaration()) {
            ObjectMemberQuery(checker).Insert(type, PropertyType::INSTANCE_METHOD, it->AsLocalVariable());
        } else {
            ES2PANDA_UNREACHABLE();
        }
    }

    for (auto &[_, it] : scope->StaticMethodScope()->Bindings()) {
        (void)_;
        if (it->Declaration()->Node()->IsMethodDefinition()) {
            auto *method = it->Declaration()->Node()->AsMethodDefinition();
            auto *function = method->Function();
            ES2PANDA_ASSERT(function != nullptr);
            if (function->IsProxy()) {
                continue;
            }

            it->AddFlag(checker->GetAccessFlagFromNode(method));
            auto *funcType = BuildMethodSignature(checker, method);
            if (!funcType->IsTypeError()) {
                funcType->SetVariable(it);
            }
            it->SetTsType(funcType);
            method->SetTsType(funcType);

            if (method->IsConstructor() && funcType->IsMethodType()) {
                ObjectMemberQuery(checker).AddConstructors(type, funcType->AsMethodType()->CallSignatures());
                continue;
            }

            ObjectMemberQuery(checker).Insert(type, PropertyType::STATIC_METHOD, it->AsLocalVariable());
        } else if (it->Declaration()->Node()->IsOverloadDeclaration()) {
            ObjectMemberQuery(checker).Insert(type, PropertyType::STATIC_METHOD, it->AsLocalVariable());
        } else {
            continue;
        }
    }
}

static void ResolveDeclaredDeclsOfObject(Checker *checker, const ObjectType *type, varbinder::ClassScope *scope)
{
    for (auto &[_, it] : scope->InstanceDeclScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        ObjectMemberQuery(checker).Insert(type, PropertyType::INSTANCE_DECL, it->AsLocalVariable());
    }

    for (auto &[_, it] : scope->StaticDeclScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        ObjectMemberQuery(checker).Insert(type, PropertyType::STATIC_DECL, it->AsLocalVariable());
    }
    for (auto &[_, it] : scope->TypeAliasScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        ObjectMemberQuery(checker).Insert(type, PropertyType::STATIC_DECL, it->AsLocalVariable());
    }
}

static void ResolveDeclaredMembers(Checker *checker, const Type *type)
{
    if (!type->IsObjectType() || ObjectMemberQuery(checker).IsComplete(type->AsObjectType())) {
        return;
    }

    auto *objectType = type->AsObjectType();
    auto *declNode = objectType->GetDeclNode();

    // Note: the DeclNode of StringLiteralType is totally the same as its super type: `ObjectType-String`.
    if (objectType->IsStringLiteralType() || declNode == nullptr ||
        !(declNode->IsClassDefinition() || declNode->IsTSInterfaceDeclaration())) {
        return;
    }

    if (objectType->IsGeneric() && objectType != objectType->GetOriginalBaseType()) {
        const auto *baseType = objectType->GetOriginalBaseType();
        auto *baseDeclNode = baseType->GetDeclNode();
        checker::CheckerStatus baseStatus = baseDeclNode->IsTSInterfaceDeclaration()
                                                ? checker::CheckerStatus::IN_INTERFACE
                                                : checker::CheckerStatus::IN_CLASS;
        auto baseScope = baseDeclNode->IsTSInterfaceDeclaration() ? baseDeclNode->AsTSInterfaceDeclaration()->Scope()
                                                                  : baseDeclNode->AsClassDefinition()->Scope();
        auto savedContext = checker::SavedCheckerContext(checker, baseStatus, baseType);
        checker::ScopeContext scopeCtx(checker, baseScope);
        ResolveMembers(checker, baseType);
        return;
    }

    checker::CheckerStatus status =
        declNode->IsTSInterfaceDeclaration() ? checker::CheckerStatus::IN_INTERFACE : checker::CheckerStatus::IN_CLASS;
    auto *scope = declNode->IsTSInterfaceDeclaration() ? declNode->AsTSInterfaceDeclaration()->Scope()
                                                       : declNode->AsClassDefinition()->Scope();
    auto savedContext = checker::SavedCheckerContext(checker, status, objectType);
    checker::ScopeContext scopeCtx(checker, scope);

    // Publish the complete name domain to recursive signature queries before
    // resolving any individual signature. The active construction scope keeps
    // this borrowed domain distinct from a completed member collection.
    auto *classScopeForNames = scope->AsClassScope();
    for (auto const &[name, variable] : classScopeForNames->InstanceMethodScope()->Bindings()) {
        (void)name;
        auto *node = variable->Declaration()->Node();
        if (node->IsOverloadDeclaration() ||
            (node->IsMethodDefinition() && !node->AsMethodDefinition()->Function()->IsProxy())) {
            variable->AddFlag(checker->GetAccessFlagFromNode(node));
            ObjectMemberQuery(checker).Insert(objectType, PropertyType::INSTANCE_METHOD, variable->AsLocalVariable());
        }
    }
    for (auto const &[name, variable] : classScopeForNames->StaticMethodScope()->Bindings()) {
        (void)name;
        auto *node = variable->Declaration()->Node();
        if (node->IsOverloadDeclaration() ||
            (node->IsMethodDefinition() && !node->AsMethodDefinition()->Function()->IsProxy() &&
             !node->AsMethodDefinition()->IsConstructor())) {
            variable->AddFlag(checker->GetAccessFlagFromNode(node));
            ObjectMemberQuery(checker).Insert(objectType, PropertyType::STATIC_METHOD, variable->AsLocalVariable());
        }
    }
    ResolveDeclaredDeclsOfObject(checker, objectType, scope->AsClassScope());
    ResolveDeclaredFieldsOfObject(checker, objectType, scope->AsClassScope());
    ResolveDeclaredMethodsOfObject(checker, objectType, scope->AsClassScope());
    if (!declNode->IsClassDefinition() || !declNode->AsClassDefinition()->IsFromExternal()) {
        return;
    }
    // Imported records may emit fields that are not directly referenced by a source expression.
    auto *classScope = scope->AsClassScope();
    for (auto *fields : {classScope->InstanceFieldScope(), classScope->StaticFieldScope()}) {
        for (auto const &[name, field] : fields->Bindings()) {
            (void)name;
            checker->Analyzer().CheckNode(field->Declaration()->Node());
        }
    }
}

// Restore CheckerContext of the owner class if we want to perform checking
static checker::SavedCheckerContext ReconstructOwnerClassContext(Checker *checker, ObjectType const *owner)
{
    if (owner == nullptr) {
        return SavedCheckerContext(checker, CheckerStatus::NO_OPTS, nullptr);
    }
    ES2PANDA_ASSERT(!owner->HasObjectFlag(ObjectFlags::ENUM));
    CheckerStatus const status =
        (owner->HasObjectFlag(ObjectFlags::CLASS) ? CheckerStatus::IN_CLASS : CheckerStatus::IN_INTERFACE) |
        (owner->HasObjectFlag(ObjectFlags::ABSTRACT) ? CheckerStatus::IN_ABSTRACT : CheckerStatus::NO_OPTS) |
        (owner->HasObjectFlag(ObjectFlags::INNER) ? CheckerStatus::INNER_CLASS : CheckerStatus::NO_OPTS) |
        (owner->GetDeclNode()->IsClassDefinition() && owner->GetDeclNode()->AsClassDefinition()->IsLocal()
             ? CheckerStatus::IN_LOCAL_CLASS
             : CheckerStatus::NO_OPTS);

    return SavedCheckerContext(checker, status, owner);
}

static MethodType *ReplaceDeclarationSignature(MethodType *method, Signature const *header, Signature const *completed)
{
    auto const &original = method->CallSignatures();
    if (std::find(original.begin(), original.end(), header) == original.end()) {
        return method;
    }
    auto signatures = original;
    for (auto *&signature : signatures) {
        if (signature == header) {
            signature = completed;
        }
    }
    return method->WithSignatures(std::move(signatures));
}

void PublishDeclarationSignature(ir::ScriptFunction *function, Signature const *header)
{
    auto *completed = function->Signature();
    if (completed == header || function->IsArrow()) {
        return;
    }
    auto *variable = function->Id()->Variable();
    auto *group = variable != nullptr && variable->TsType() != nullptr && variable->TsType()->IsMethodType()
                      ? variable->TsType()->AsMethodType()
                      : nullptr;
    auto *updated = group != nullptr ? ReplaceDeclarationSignature(group, header, completed) : nullptr;
    auto updateDeclaration = [header, completed, group, updated](ir::AstNode *node) {
        if (node != nullptr && node->IsMethodDefinition()) {
            auto *method = node->AsMethodDefinition();
            if (method->TsType() != nullptr && method->TsType()->IsMethodType()) {
                auto *original = method->TsType()->AsMethodType();
                method->SetTsType(original == group ? updated : ReplaceDeclarationSignature(original, header, completed));
            }
        }
    };
    if (group != nullptr) {
        variable->SetTsType(updated);
        // An overload's name binding belongs to the root declaration, whose
        // group also owns this header. Replace that group's record as well as
        // the overload node's own record; neither group is editable in place.
        updateDeclaration(variable->Declaration()->Node());
    }
    auto *parent = function->Parent();
    if (parent != nullptr && parent->IsFunctionExpression()) {
        parent = parent->Parent();
    }
    updateDeclaration(parent);
    if (function->BridgeDeclaration() == nullptr) {
        ObjectMemberQuery::ReplaceDeclarationSignature(header, completed);
    }
}

FunctionBodyCheck::FunctionBodyCheck(Checker *checker, ir::ScriptFunction *function)
    : checker_(checker), function_(function), previous_(checker->root_.bodyCheck_)
{
    for (auto *body = previous_; body != nullptr; body = body->previous_) {
        if (body->function_ == function) {
            checker->LogError(diagnostic::CIRCULAR_DEPENDENCY, {function->Id()->Name()}, function->Id()->Start());
            return;
        }
    }
    checker->root_.bodyCheck_ = this;
    entered_ = true;
}

FunctionBodyCheck::~FunctionBodyCheck()
{
    if (entered_) {
        ES2PANDA_ASSERT(checker_->root_.bodyCheck_ == this);
        checker_->root_.bodyCheck_ = previous_;
    }
}

Signature const *FunctionBodyCheck::AssumeActiveReturn(Checker *checker, ir::ScriptFunction *function)
{
    auto *signature = function->Signature();
    if (signature->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE)) {
        return nullptr;
    }
    for (auto *body = checker->root_.bodyCheck_; body != nullptr; body = body->previous_) {
        if (body->function_ != function) {
            continue;
        }
        /*
         * Completing a body is different from knowing enough to type a recursive
         * call. For example, a graph walk may return its Set parameter before
         * recursively visiting its children, or a factorial may return 1 before
         * using its own result. Demanding a completed body for those calls would
         * incorrectly re-enter that same body and report a circular dependency.
         *
         * The first inferred return is NOT proof that the final result is stable:
         * a later return can widen it. Borrow the current immutable signature as
         * an explicit upper-bound assumption, recorded only in this body check.
         * Before publishing completion, prove that the final result is a subtype
         * of EVERY borrowed result, and preserve any receiver-dependent 'this'
         * contract. Then earlier call/value types remain sound without mutation
         * or a recheck. If the proof fails, require an explicit return annotation;
         * do not silently widen types already used by recursive callers. Cycles
         * reached before any inferred return still need an annotation as before.
         */
        if (std::find(body->assumptions_.begin(), body->assumptions_.end(), signature) == body->assumptions_.end()) {
            body->assumptions_.push_back(signature);
        }
        return signature;
    }
    return nullptr;
}

void FunctionBodyCheck::ValidateReturnType()
{
    auto *completed = function_->Signature();
    if (completed->ReturnType()->IsTypeError()) {
        return;
    }
    for (auto *assumption : assumptions_) {
        if (checker_->Relation()->IsSubtypeOf(completed->ReturnType(), assumption->ReturnType()) &&
            (!assumption->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE) ||
             completed->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE))) {
            continue;
        }
        checker_->LogError(diagnostic::RECURSIVE_RETURN_TYPE, {function_->Id()->Name()}, function_->Id()->Start());
        function_->SetSignature(completed->WithReturnType(checker_->GlobalTypeError()));
        return;
    }
}

Signature const *ResolveInferredReturnType(Checker *checker, Signature const *signature)
{
    if (!signature->HasFunction()) {
        return signature;
    }
    auto *function = signature->Function();
    if (function->WasChecked()) {
        return signature->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE) ? function->Signature() : signature;
    }
    if (function->ReturnTypeAnnotation() != nullptr || function->IsConstructor() || !function->HasBody()) {
        return signature;
    }
    if (auto *recursive = FunctionBodyCheck::AssumeActiveReturn(checker, function); recursive != nullptr) {
        return recursive;
    }
    // NEED_RETURN_TYPE only described the first return encountered. It cannot
    // establish completion: later returns may widen the result. Always complete
    // the declaration before publishing a value signature. A body with no return
    // syntax can still be non-returning; its initial Undefined cover does not
    // establish the completed result. The body query's
    // existing cycle guard requires an annotation when inference is recursive.
    // The declaration header already records its owner. The enclosing AST type
    // may still be unpublished when a derived class requests this body's result.
    auto *owner = function->Signature()->Owner();
    SavedCheckerContext savedCtx(ReconstructOwnerClassContext(checker, owner));
    ir::AstNode *methodDef = function;
    while (!methodDef->IsMethodDefinition()) {
        methodDef = methodDef->Parent();
        ES2PANDA_ASSERT(methodDef != nullptr);
    }
    if (function->IsGetter() || function->IsSetter()) {
        checker->Analyzer().AddStatus(function->IsGetter() ? CheckerStatus::IN_GETTER : CheckerStatus::IN_SETTER);
    }
    DoBodyTypeChecking(checker, methodDef->AsMethodDefinition(), function);
    return function->Signature();
}

static varbinder::LocalVariable *CopyPropertyWithTypeArguments(varbinder::LocalVariable *prop, TypeRelation *relation,
                                                               const Substitution *substitution)
{
    auto *const checker = relation->GetChecker();
    Type *varType = Checker::IsVariableGetterSetter(prop) ? prop->TsType() : checker->GetTypeOfVariable(prop);
    if (varType->IsMethodType()) {
        auto *method = varType->AsMethodType();
        auto signatures = method->CallSignatures();
        bool changed = false;
        for (auto *&signature : signatures) {
            auto *completed = ResolveInferredReturnType(checker, signature);
            changed |= completed != signature;
            signature = completed;
        }
        if (changed) {
            varType = method->WithSignatures(std::move(signatures));
        }
    }
    auto *const copiedPropType = varType->Substitute(relation, substitution);
    auto *const copiedProp = prop->Copy(checker->Allocator(), prop->Declaration());
    ES2PANDA_ASSERT(copiedProp != nullptr);
    copiedProp->SetTsType(copiedPropType);
    return copiedProp;
}

bool CheckOverrideTypeParameters(Checker *checker, Span<Type const *const> implementation,
                                 Span<Type const *const> required)
{
    if (implementation.Size() != required.Size()) {
        return false;
    }
    Substitution renaming;
    for (size_t index = 0; index < required.Size(); ++index) {
        checker->EmplaceSubstituted(&renaming, const_cast<TypeParameter *>(implementation[index]->AsTypeParameter()),
                                    const_cast<Type *>(required[index]));
    }
    for (size_t index = 0; index < required.Size(); ++index) {
        auto *requiredBound = required[index]->AsTypeParameter()->GetConstraintType();
        auto *implementationBound = implementation[index]->AsTypeParameter()->GetConstraintType();
        auto *appliedBound = implementationBound->Substitute(checker->Relation(), &renaming);
        if (!checker->Relation()->IsSubtypeOf(requiredBound, appliedBound)) {
            return false;
        }
    }
    return true;
}

static bool MethodCanOverride(Checker *checker, Signature const *base, Signature const *derived)
{
    if (!CheckOverrideTypeParameters(checker, Span<Type const *const>(derived->TypeParams()),
                                     Span<Type const *const>(base->TypeParams()))) {
        return false;
    }
    auto *adapted = checker->AdjustForTypeParameters(base, derived);
    return adapted != nullptr && SignatureCanOverride(checker->Relation(), base, adapted);
}

bool IsInterfaceDefaultMethod(Signature const *signature)
{
    // LEGACY: lowering represents an optional ambient property accessor with
    // both ABSTRACT and DEFAULT. Its declaration promises a default supplied by
    // the external interface, although no body is available in this compilation.
    // Preserve that declaration contract here; testing ABSTRACT alone would
    // incorrectly require every implementing class to redeclare the accessor.
    // This exception does not turn an ordinary abstract redeclaration into a
    // default and does not affect whether abstract class methods implement an
    // interface requirement. The contradictory lowering flags need a separate
    // cleanup across optional-property construction and materialization.
    return signature->Owner() != nullptr && signature->Owner()->IsInterface() &&
           (!signature->HasSignatureFlag(SignatureFlags::ABSTRACT) ||
            signature->HasSignatureFlag(SignatureFlags::DEFAULT));
}

std::vector<MethodDeclaration> MostSpecificInterfaceMethods(Checker *checker, Span<ObjectType const *const> interfaces,
                                                            ObjectType const *declaringInterface,
                                                            Signature const *required)
{
    ES2PANDA_ASSERT(declaringInterface->IsInterface() && required->HasFunction());
    std::vector<MethodDeclaration> candidates;
    for (auto *owner : interfaces) {
        if (!owner->IsInterface() || !checker->Relation()->IsSubtypeOf(owner, declaringInterface)) {
            continue;
        }
        auto const &methods = owner->InstanceMethods(checker);
        auto found = methods.find(required->Function()->Id()->Name());
        if (found == methods.end() || !found->second->TsType()->IsMethodType()) {
            continue;
        }
        for (auto *method : found->second->TsType()->AsMethodType()->CallSignatures()) {
            if (method->HasFunction() && method->Owner()->GetDeclNode() == owner->GetDeclNode() &&
                !method->HasSignatureFlag(SignatureFlags::STATIC | SignatureFlags::PRIVATE | SignatureFlags::BRIDGE |
                                          SignatureFlags::CONSTRUCTOR) &&
                MethodCanOverride(checker, required, method)) {
                candidates.push_back({owner, method});
            }
        }
    }
    std::vector<MethodDeclaration> result;
    for (auto const &candidate : candidates) {
        bool shadowed = std::any_of(candidates.begin(), candidates.end(), [&](MethodDeclaration const &other) {
            if (candidate.signature->Function() == other.signature->Function() ||
                !checker->Relation()->IsSubtypeOf(other.owner, candidate.owner) ||
                !MethodCanOverride(checker, candidate.signature, other.signature)) {
                return false;
            }
            // Interface defaults can override another overload in that same
            // interface. Class overloads are separate implementations instead.
            // Keep both declarations if their contracts mutually cover each
            // other: that does not establish a unique body.
            return !checker->Relation()->IsSubtypeOf(candidate.owner, other.owner) ||
                   !MethodCanOverride(checker, other.signature, candidate.signature);
        });
        if (!shadowed) {
            result.push_back(candidate);
        }
    }
    return result;
}

std::vector<ObjectType const *> CollectSupertypes(ObjectType const *type)
{
    std::vector<ObjectType const *> result;
    std::vector<ObjectType const *> pending;
    std::unordered_set<ObjectType const *> visited {type};
    auto appendEdges = [&pending](ObjectType const *current) {
        for (auto *interface : current->Interfaces()) {
            pending.push_back(interface);
        }
        if (current->SuperType() != nullptr) {
            pending.push_back(current->SuperType());
        }
    };
    appendEdges(type);
    while (!pending.empty()) {
        auto *current = pending.back();
        pending.pop_back();
        if (!visited.insert(current).second) {
            continue;
        }
        result.push_back(current);
        appendEdges(current);
    }
    return result;
}

// Override owners denote declarations, not mutually substitutable open types.
// For B<TB> extends A<TB>, the stored owner of A's member is A<TA>. B<TB>
// is not a source subtype of A<TA>; its base is A<TB>. Comparing open owners
// with the source subtype relation therefore makes override selection depend on
// unrelated binder identities. Walk declaration ancestry here, then check the
// specialized signature's actual parameter/result contracts at the caller.
// This does not erase generic arguments or relax source variance.
bool IsDerivedFromDeclaration(ObjectType const *type, ir::AstNode const *declaration)
{
    if (type->GetDeclNode() == declaration) {
        return true;
    }
    auto supertypes = CollectSupertypes(type);
    return std::any_of(supertypes.begin(), supertypes.end(),
                       [declaration](auto *super) { return super->GetDeclNode() == declaration; });
}

static varbinder::LocalVariable *ProjectUtilityMember(Checker *checker, ObjectType const *object,
                                                      varbinder::LocalVariable *property)
{
    auto *projection = object->GetUtilityProjection();
    if (projection == nullptr) {
        return property;
    }
    auto transform = [&](Type *type) {
        if (projection->removeNullish) {
            type = checker->GetNonNullishType(type);
        }
        return projection->optional ? checker::CreateUnionType(checker, {type, checker->GlobalUndefinedType()}) : type;
    };
    auto *type = property->TsType();
    if (type->IsMethodType()) {
        auto *method = type->AsMethodType();
        auto signatures = method->CallSignatures();
        for (auto *&signature : signatures) {
            if (signature->HasFunction() && signature->Function()->IsGetter()) {
                signature = signature->WithReturnType(transform(signature->ReturnType()));
            } else if (signature->HasFunction() && signature->Function()->IsSetter()) {
                signature = signature->MapTypes([&](Type *parameter, size_t) { return transform(parameter); },
                                                [](Type *result) { return result; });
            }
        }
        type = method->WithSignatures(std::move(signatures));
    } else {
        type = transform(type);
    }
    auto *copy = property->Copy(checker->Allocator(), property->Declaration());
    copy->SetTsType(type);
    if (object->HasTypeFlag(TypeFlag::READONLY)) {
        copy->AddFlag(varbinder::VariableFlags::READONLY);
    }
    return copy;
}

// Recursive queries may borrow the active builder. Only a successful outer
// resolution publishes a completed immutable collection; failure discards all
// staged specializations, including constructors.
class ObjectMemberConstruction final {
public:
    ObjectMemberConstruction(ObjectMemberQuery &query, ObjectType const *object)
        : query_(query), object_(object), entered_(query.Begin(object))
    {
    }
    ~ObjectMemberConstruction()
    {
        if (entered_)
            query_.Abort(object_);
    }
    bool Entered() const
    {
        return entered_;
    }

private:
    ObjectMemberQuery &query_;
    ObjectType const *const object_;
    bool const entered_;
};

Substitution BuildApplicationSubstitution(ObjectType const *object)
{
    Substitution substitution;
    auto *base = object->GetBaseType();
    if (base == nullptr || base == object || object->GetUtilityProjection() != nullptr) {
        return substitution;
    }
    auto const &parameters = base->TypeArguments();
    auto const &arguments = object->TypeArguments();
    ES2PANDA_ASSERT(parameters.size() == arguments.size());
    for (size_t index = 0; index < parameters.size(); ++index) {
        ES2PANDA_ASSERT(arguments[index]->IsReferenceType());
        substitution.emplace(parameters[index]->AsTypeParameter(), arguments[index]);
    }
    return substitution;
}

void ResolveMembers(Checker *checker, ObjectType const *object)
{
    ObjectMemberQuery query(checker);
    if (query.IsActive(object)) {
        return;
    }
    auto *base = object->GetBaseType();
    if (base != nullptr && base != object) {
        ResolveMembers(checker, base);
    }
    if (query.IsComplete(object)) {
        return;
    }
    ObjectMemberConstruction construction(query, object);
    if (!construction.Entered()) {
        return;
    }
    auto *relation = checker->Relation();
    auto resolve = [&]() -> bool {
        auto *declNode = object->GetDeclNode();
        if (object->HasObjectFlag(ObjectFlags::BUILTIN_TYPE) && declNode == nullptr) {
            declNode = object->SuperType()->GetDeclNode();
        }
        if (declNode == nullptr) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            return false;
        }
        TypeStackElement tse {
            checker, object, {{diagnostic::CIRCULAR_DEPENDENCY, {object->Name()}}}, declNode->Start()};
        if (tse.HasTypeError()) {
            return false;
        }
        ES2PANDA_ASSERT(checker != nullptr && relation != nullptr);
        if (object->baseType_ == nullptr || object->baseType_ == object) {
            ResolveDeclaredMembers(checker, object);
            return true;
        }
        if (!query.IsComplete(base)) {
            return false;
        }
        auto subst = BuildApplicationSubstitution(object);
        ArenaVector<Signature const *> constructors(checker->Allocator()->Adapter());
        for (auto *signature : base->ConstructSignatures(checker)) {
            constructors.push_back(signature->Substitute(relation, &subst));
        }
        query.AddConstructors(object, constructors);
        auto copyGroup = [&](PropertyType type, auto mapFn) {
            auto &srcMap = (object->baseType_->*mapFn)(checker);
            for (auto const &[_, prop] : srcMap) {
                (void)_;
                auto *copied = CopyPropertyWithTypeArguments(prop, relation, &subst);
                if (type == PropertyType::INSTANCE_FIELD || type == PropertyType::STATIC_FIELD ||
                    type == PropertyType::INSTANCE_METHOD || type == PropertyType::STATIC_METHOD) {
                    copied = ProjectUtilityMember(checker, object, copied);
                }
                query.Insert(object, type, copied);
            }
        };
        copyGroup(PropertyType::INSTANCE_FIELD, &ObjectType::InstanceFields);
        copyGroup(PropertyType::STATIC_FIELD, &ObjectType::StaticFields);
        copyGroup(PropertyType::INSTANCE_METHOD, &ObjectType::InstanceMethods);
        copyGroup(PropertyType::STATIC_METHOD, &ObjectType::StaticMethods);
        copyGroup(PropertyType::INSTANCE_DECL, &ObjectType::InstanceDecls);
        copyGroup(PropertyType::STATIC_DECL, &ObjectType::StaticDecls);
        return true;
    };
    if (resolve()) {
        query.Publish(object, base != object ? base : nullptr);
    }
}

static Type *ValidateTypeArguments(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                                   const lexer::SourcePosition &pos)
{
    if (checker->Analyzer().HasStatus(CheckerStatus::IN_INSTANCEOF_CONTEXT) && typeArgs == nullptr) {
        // Omitted arguments in a class test name its erased application. Use
        // the same construction as cast erasure, not a second wildcard mapper.
        return checker->RemoveUndefinedType(EffectiveTypeQuery(checker).GetInstanceofUpperBound(type));
    }
    if (!checker->CheckNumberOfTypeArguments(type, typeArgs, pos)) {
        return checker->GlobalTypeError();
    }
    if (type->TypeArguments().empty()) {
        return type;
    }
    return nullptr;
}

template <typename Container>
static Substitution CreateInstantiationSubstitution(Checker *checker, ObjectType *type, Container &typeArgTypes)
{
    auto const &typeParams = type->TypeArguments();

    while (typeArgTypes.size() < typeParams.size()) {
        typeArgTypes.push_back(typeParams.at(typeArgTypes.size()));
    }

    auto substitution = Substitution {};
    for (size_t idx = 0; idx < typeParams.size(); idx++) {
        if (!substitution.empty()) {
            typeArgTypes[idx] = typeArgTypes[idx]->Substitute(checker->Relation(), &substitution);
        }
        if (!typeParams[idx]->IsTypeParameter()) {
            continue;
        }
        checker->EmplaceSubstituted(&substitution, typeParams[idx]->AsTypeParameter(), typeArgTypes[idx]);
    }

    return substitution;
}

static Type *InstantiateWithSubstitution(Checker *checker, ObjectType *type, Substitution &&substitution,
                                         const lexer::SourcePosition &pos)
{
    auto const &typeParams = type->TypeArguments();
    ConstraintCheckScope ctScope(checker);
    auto *result = type->Substitute(checker->Relation(), &substitution)->AsObjectType();
    checker->PendingConstraintCheckRecords().push_back({&typeParams, std::move(substitution), pos});

    ctScope.TryCheckConstraints();
    return result;
}
// CC-OFFNXT(huge_depth[C++]) solid logic
Type *InstantiateType(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                      const lexer::SourcePosition &pos)
{
    if (auto *result = ValidateTypeArguments(checker, type, typeArgs, pos); result != nullptr) {
        return result;
    }
    std::vector<Type *> typeArgTypes;
    typeArgTypes.reserve(type->TypeArguments().size());

    if (typeArgs != nullptr) {
        for (auto *const it : typeArgs->Params()) {
            auto *paramType = checker::TypeResolver(checker).Resolve(it);
            ES2PANDA_ASSERT(paramType != nullptr);
            if (paramType->IsTypeError()) {
                return paramType;
            }
            ES2PANDA_ASSERT(!paramType->IsPrimitiveType());
            typeArgTypes.push_back(paramType);
        }
    }

    while (typeArgTypes.size() < type->TypeArguments().size()) {
        Type *defaultType = nullptr;
        if (type->TypeArguments().at(typeArgTypes.size())->IsTypeParameter()) {
            defaultType = type->TypeArguments().at(typeArgTypes.size())->AsTypeParameter()->GetDefaultType();
        } else {
            defaultType = type->TypeArguments().at(typeArgTypes.size());
        }

        if (defaultType != nullptr && !defaultType->IsTypeError()) {
            typeArgTypes.emplace_back(defaultType);
        } else {
            ES2PANDA_ASSERT(checker->IsAnyError());
            typeArgTypes.emplace_back(checker->GlobalObjectType());
        }
    }

    auto substitutionPos =
        (typeArgs == nullptr) ? type->Variable()->Declaration()->Node()->Range().start : typeArgs->Range().start;
    auto *result = InstantiateWithSubstitution(
        checker, type, CreateInstantiationSubstitution(checker, type, typeArgTypes), substitutionPos);
    ES2PANDA_ASSERT(result->IsObjectType());
    return result;
}

Type *InstantiateType(Checker *checker, ObjectType *type, ArenaVector<Type *> &&typeArgs,
                      const lexer::SourcePosition &pos)
{
    if (type->HasObjectFlag(ObjectFlags::ENUM)) {
        return nullptr;
    }
    return InstantiateWithSubstitution(checker, type, CreateInstantiationSubstitution(checker, type, typeArgs), pos);
}

}  // namespace ark::es2panda::checker
