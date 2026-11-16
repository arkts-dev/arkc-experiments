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

#include "checker/typeCreation.h"
#include "checker/declarations.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "util/helpers.h"
#include "checker/checker.h"
#include "checker/types/typeError.h"
#include "ir/typeNode.h"
#include "ir/base/spreadElement.h"
#include "checker/typeResolver.h"
#include "checker/ets/typeRelationContext.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include <vector>
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/functionType.h"
#include "checker/types/ets/typeParameter.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "varbinder/binder.h"

namespace ark::es2panda::checker {
Signature *ComposeSignature(Checker *checker, ir::ScriptFunction *func, SignatureInfo *signatureInfo, Type *returnType,
                            varbinder::Variable *nameVar)
{
    auto *signature = checker->CreateSignature(signatureInfo, returnType, func);
    if (signature == nullptr) {  // #23134
        ES2PANDA_ASSERT(checker->IsAnyError());
        return nullptr;
    }
    signature->SetOwner(checker->Analyzer().State().ContainingClass());
    signature->SetOwnerVar(nameVar);

    const auto *returnTypeAnnotation = func->ReturnTypeAnnotation();
    if (returnTypeAnnotation == nullptr && func->HasReturnStatement()) {
        signature->AddSignatureFlag(SignatureFlags::NEED_RETURN_TYPE);
    }

    if (returnTypeAnnotation != nullptr && returnTypeAnnotation->IsTSThisType()) {
        // #22951: the original signature retains the arbitrary this type
        // (sometimes GLOBAL_CLASS_NAME). should be resolved woth proper `this` functions support
        signature->AddSignatureFlag(SignatureFlags::THIS_RETURN_TYPE);
    }

    if (signature->Owner() != nullptr && signature->Owner()->GetDeclNode()->HasAnyModifier(ir::ModifierFlags::FINAL)) {
        signature->AddSignatureFlag(SignatureFlags::FINAL);
    }
    return signature;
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

    sigInfo->params.push_back(variable);
    if (!param->IsOptional()) {
        ++sigInfo->minArgCount;
    }
    ERROR_SANITY_CHECK(checker,
                       !param->IsOptional() || param->Ident()->TsType()->IsTypeError() ||
                           checker->Relation()->IsSupertypeOf(param->Ident()->TsType(), checker->GlobalUndefinedType()),
                       return false);
    return true;
}

static void InitializeSignatureTypeParameters(Checker *checker, SignatureInfo *signatureInfo,
                                              ir::TSTypeParameterDeclaration *typeParams)
{
    if (typeParams == nullptr) {
        return;
    }

    auto [typeParamTypes, ok] = checker->CreateUnconstrainedTypeParameters(typeParams);
    ES2PANDA_ASSERT(signatureInfo != nullptr);
    signatureInfo->typeParams = std::move(typeParamTypes);
    if (ok) {
        ok = checker->PrecheckTypeParameterConstraintCycles(typeParams);
    }
    if (ok) {
        checker->AssignTypeParameterConstraints(typeParams);
    }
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

    signatureInfo->restVar = SetupSignatureParameter(lastParam, restParamType);
    ES2PANDA_ASSERT(signatureInfo->restVar != nullptr);

    size_t nOpt =
        std::count_if(signatureInfo->params.begin(), signatureInfo->params.end(), [](varbinder::LocalVariable *var) {
            return var->Declaration()->Node()->AsParameterExpression()->IsOptional();
        });
    if (signatureInfo->restVar->TsType()->IsTupleType()) {
        signatureInfo->minArgCount += nOpt;
    }

    return true;
}

SignatureInfo *ComposeSignatureInfo(Checker *checker, ir::TSTypeParameterDeclaration *typeParams,
                                    ArenaVector<ir::Expression *> const &params)
{
    auto *const signatureInfo = checker->CreateSignatureInfo();
    InitializeSignatureTypeParameters(checker, signatureInfo, typeParams);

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

void BuildFunctionSignature(Checker *checker, ir::ScriptFunction *func, bool isConstructSig)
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

    if (isConstructSig) {
        signature->AddSignatureFlag(SignatureFlags::CONSTRUCT);
    } else {
        signature->AddSignatureFlag(SignatureFlags::CALL);
    }

    if (funcName.Is(compiler::Signatures::MAIN) &&
        func->Scope()->Name().Utf8().find(compiler::Signatures::GLOBAL_CLASS) != std::string::npos) {
        func->AddFlag(ir::ScriptFunctionFlags::ENTRY_POINT);
    }
    if (func->IsEntryPoint()) {
        ValidateMainSignature(checker, func);
    }

    checker->Binder()->BuildFunctionName(func);
}

checker::FunctionType *BuildMethodType(Checker *checker, ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(!func->IsArrow());
    ES2PANDA_ASSERT(func != nullptr);
    auto *ident = func->Id();
    FunctionType *funcType = checker->Allocator()->New<FunctionType>(
        checker->Types(), ident->Name(),
        ArenaVector<Signature *> {{func->Signature()}, checker->Allocator()->Adapter()});
    funcType->SetVariable(ident->Variable());
    return funcType;
}

// Note: checker function is extracted to reduce the size of `BuildMethodSignature`
static bool CollectOverload(checker::Checker *checker, ir::MethodDefinition *method, FunctionType *funcType)
{
    for (ir::MethodDefinition *const currentFunc : method->Overloads()) {
        currentFunc->Function()->Id()->SetVariable(currentFunc->Id()->Variable());
        BuildFunctionSignature(checker, currentFunc->Function(), method->IsConstructor());
        if (currentFunc->Function()->Signature() == nullptr) {
            auto *methodId = method->Id();
            ES2PANDA_ASSERT(methodId != nullptr);
            methodId->Variable()->SetTsType(checker->GlobalTypeError());
            return false;
        }

        auto *const overloadType = BuildMethodType(checker, currentFunc->Function());
        checker->CheckIdenticalOverloads(funcType, overloadType, currentFunc);

        if (currentFunc->TsType() == nullptr) {
            currentFunc->SetTsType(overloadType);
        }

        auto overloadSig = currentFunc->Function()->Signature();
        funcType->AddCallSignature(overloadSig);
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
    BuildFunctionSignature(checker, method->Function(), method->IsConstructor());
    if (method->Function()->Signature() == nullptr) {
        return methodId->Variable()->SetTsType(checker->GlobalTypeError());
    }
    auto *funcType = BuildMethodType(checker, method->Function());
    if (!CollectOverload(checker, method, funcType)) {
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
        type->AddProperty<PropertyType::INSTANCE_FIELD>(it->AsLocalVariable());
    }

    for (auto &[_, it] : scope->StaticFieldScope()->Bindings()) {
        (void)_;
        ES2PANDA_ASSERT(it->Declaration()->Node()->IsClassProperty());
        auto *classProp = it->Declaration()->Node()->AsClassProperty();
        CheckAmbientInitializer(checker, classProp->Id(), classProp->Value(), classProp->Modifiers());
        it->AddFlag(checker->GetAccessFlagFromNode(classProp));
        type->AddProperty<PropertyType::STATIC_FIELD>(it->AsLocalVariable());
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
            type->AddProperty<PropertyType::INSTANCE_METHOD>(it->AsLocalVariable());
        } else if (it->Declaration()->Node()->IsOverloadDeclaration()) {
            type->AddProperty<PropertyType::INSTANCE_METHOD>(it->AsLocalVariable());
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

            if (method->IsConstructor() && funcType->IsFunctionType()) {
                type->AddConstructSignature(funcType->AsFunctionType()->CallSignatures());
                continue;
            }

            type->AddProperty<PropertyType::STATIC_METHOD>(it->AsLocalVariable());
        } else if (it->Declaration()->Node()->IsOverloadDeclaration()) {
            type->AddProperty<PropertyType::STATIC_METHOD>(it->AsLocalVariable());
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
        type->AddProperty<PropertyType::INSTANCE_DECL>(it->AsLocalVariable());
    }

    for (auto &[_, it] : scope->StaticDeclScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        type->AddProperty<PropertyType::STATIC_DECL>(it->AsLocalVariable());
    }
    for (auto &[_, it] : scope->TypeAliasScope()->Bindings()) {
        (void)_;
        it->AddFlag(checker->GetAccessFlagFromNode(it->Declaration()->Node()));
        type->AddProperty<PropertyType::STATIC_DECL>(it->AsLocalVariable());
    }
}

void ResolveDeclaredMembers(Checker *checker, const Type *type)
{
    if (!type->IsObjectType() || type->AsObjectType()->IsPropertiesInstantiated()) {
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
        ResolveDeclaredMembers(checker, baseType);
        return;
    }

    checker::CheckerStatus status =
        declNode->IsTSInterfaceDeclaration() ? checker::CheckerStatus::IN_INTERFACE : checker::CheckerStatus::IN_CLASS;
    auto *scope = declNode->IsTSInterfaceDeclaration() ? declNode->AsTSInterfaceDeclaration()->Scope()
                                                       : declNode->AsClassDefinition()->Scope();
    auto savedContext = checker::SavedCheckerContext(checker, status, objectType);
    checker::ScopeContext scopeCtx(checker, scope);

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

static Type *SubstituteVariableType(TypeRelation *relation, const Substitution *substitution, Type *const varType)
{
    auto *substitutedType = varType->Substitute(relation, substitution);

    if (varType->HasTypeFlag(TypeFlag::REQUIRED_TYPE_PARAMETER)) {
        substitutedType = relation->GetChecker()->HandleRequiredType(substitutedType);
    }

    return substitutedType;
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

void ResolveInferredReturnType(Checker *checker, Signature *signature)
{
    if (!signature->HasSignatureFlag(SignatureFlags::NEED_RETURN_TYPE) || !signature->HasFunction()) {
        return;
    }
    auto *owner = util::Helpers::GetContainingObjectType(signature->Function());
    SavedCheckerContext savedCtx(ReconstructOwnerClassContext(checker, owner));

    ir::AstNode *methodDef = signature->Function();
    while (!methodDef->IsMethodDefinition()) {
        methodDef = methodDef->Parent();
        ES2PANDA_ASSERT(methodDef != nullptr);
    }
    ES2PANDA_ASSERT(methodDef->IsMethodDefinition());
    auto *function = signature->Function();
    if (function->IsGetter() || function->IsSetter()) {
        checker->Analyzer().AddStatus(function->IsGetter() ? CheckerStatus::IN_GETTER : CheckerStatus::IN_SETTER);
    }
    DoBodyTypeChecking(checker, methodDef->AsMethodDefinition(), function);
    if (signature->Function()->Signature()->ReturnType()->IsTypeError()) {
        signature->SetReturnType(checker->GlobalTypeError());
        signature->RemoveSignatureFlag(SignatureFlags::NEED_RETURN_TYPE);
    }
}

static varbinder::LocalVariable *CopyPropertyWithTypeArguments(varbinder::LocalVariable *prop, TypeRelation *relation,
                                                               const Substitution *substitution)
{
    auto *const checker = relation->GetChecker();
    auto *const varType = Checker::IsVariableGetterSetter(prop) ? prop->TsType() : checker->GetTypeOfVariable(prop);
    if (varType->IsMethodType()) {
        for (auto *signature : varType->AsFunctionType()->CallSignatures()) {
            ResolveInferredReturnType(checker, signature);
        }
    }
    auto *const copiedPropType = SubstituteVariableType(relation, substitution, varType);
    auto *const copiedProp = prop->Copy(checker->Allocator(), prop->Declaration());
    ES2PANDA_ASSERT(copiedProp != nullptr);
    copiedProp->SetTsType(copiedPropType);
    return copiedProp;
}

void ResolveMembers(Checker *checker, ObjectType const *object)
{
    if (object->propertiesInstantiated_) {
        return;
    }
    auto *relation = checker->Relation();
    // Keep legacy completion on failed declaration queries until publication has
    // an explicit failure state. This extraction does not change retry behavior.
    auto resolve = [&]() {
        auto *declNode = object->GetDeclNode();
        if (object->HasObjectFlag(ObjectFlags::BUILTIN_TYPE) && declNode == nullptr) {
            declNode = object->SuperType()->GetDeclNode();
        }
        if (declNode == nullptr) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            return;
        }
        TypeStackElement tse {
            checker, object, {{diagnostic::CIRCULAR_DEPENDENCY, {object->Name()}}}, declNode->Start()};
        if (tse.HasTypeError()) {
            return;
        }
        ES2PANDA_ASSERT(checker != nullptr && relation != nullptr);
        if (object->baseType_ == nullptr || object->baseType_ == object) {
            ResolveDeclaredMembers(checker, object);
            return;
        }
        ES2PANDA_ASSERT(!object->propertiesInstantiated_);
        auto subst = object->effectiveSubstitution_ == nullptr
                         ? Substitution {}
                         : Checker::ArenaSubstitutionToSubstitution(object->effectiveSubstitution_);
        for (auto *const it : object->baseType_->ConstructSignatures(checker)) {
            auto *newSig = it->Substitute(relation, &subst);
            object->constructSignatures_.push_back(newSig);
        }
        auto copyGroup = [&](PropertyType type, auto mapFn) {
            auto &srcMap = (object->baseType_->*mapFn)(checker);
            for (auto const &[_, prop] : srcMap) {
                (void)_;
                auto *copied = CopyPropertyWithTypeArguments(prop, relation, &subst);
                object->EnsurePropertyMapInitialized(type);
                object->properties_[static_cast<size_t>(type)]->emplace(prop->Name(), copied);
            }
        };
        copyGroup(PropertyType::INSTANCE_FIELD, &ObjectType::InstanceFields);
        copyGroup(PropertyType::STATIC_FIELD, &ObjectType::StaticFields);
        copyGroup(PropertyType::INSTANCE_METHOD, &ObjectType::InstanceMethods);
        copyGroup(PropertyType::STATIC_METHOD, &ObjectType::StaticMethods);
        copyGroup(PropertyType::INSTANCE_DECL, &ObjectType::InstanceDecls);
        copyGroup(PropertyType::STATIC_DECL, &ObjectType::StaticDecls);
    };
    resolve();
    object->propertiesInstantiated_ = true;
}

static Type *ValidateTypeArguments(Checker *checker, ObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                                   const lexer::SourcePosition &pos)
{
    if (checker->Analyzer().HasStatus(CheckerStatus::IN_INSTANCEOF_CONTEXT)) {
        if (typeArgs != nullptr) {
            checker->LogError(diagnostic::INSTANCEOF_ERASED, {type->Name()}, pos);
        } else {
            return type;
        }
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
    checker->PendingConstraintCheckRecords().emplace_back(&typeParams, std::move(substitution), pos);

    result->AddTypeFlag(TypeFlag::GENERIC);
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
    result->AsObjectType()->AddObjectFlag(ObjectFlags::NO_OPTS);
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
