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

#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "ir/statements/forOfStatement.h"
#include "ir/astNodeHelpers.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/objectExpression.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/astNode.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/thisExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclarator.h"
#include <algorithm>

#include "semanticAnalyzerHelpers.h"
#include "ir/statement.h"
#include "checker/types/typeError.h"
#include "util/diagnostic.h"

namespace ark::es2panda::checker {

void ApplyReturnType(Checker *checker, ir::ReturnStatement *statement, Type *type)
{
    statement->SetReturnType(type);
    auto *argument = statement->Argument();
    if (argument == nullptr) {
        return;
    }
    Type *argumentType = checker->Analyzer().CheckNode(argument);
    if (type->IsReferenceType() && !argumentType->IsReferenceType()) {
        auto *relation = checker->Relation();
        relation->SetNode(argument);
        relation->SetFlags(TypeRelationFlag::NONE);
        argumentType = checker->MaybeBoxInRelation(argumentType);
        if (argumentType == nullptr) {
            checker->LogError(diagnostic::INVALID_EXPR_IN_RETURN, {}, argument->Start());
            return;
        }
        relation->SetNode(nullptr);
    }
}

// In assignment expression or object literal, we need the type of the setter instead of the type of the getter
checker::Type *GetSetterType(varbinder::Variable *const var, Checker *checker)
{
    if (var == nullptr || !checker->IsVariableGetterSetter(var)) {
        return nullptr;
    }

    if (var->TsType()->IsFunctionType()) {
        auto *funcType = var->TsType()->AsFunctionType();
        if (funcType->HasTypeFlag(checker::TypeFlag::SETTER)) {
            auto *setter = funcType->FindSetter();
            ES2PANDA_ASSERT(setter != nullptr && setter->Params().size() == 1);
            return setter->Params()[0]->TsType();
        }
    }

    return nullptr;
}

checker::Type *ReturnTypeForStatement([[maybe_unused]] const ir::Statement *const st)
{
    ES2PANDA_ASSERT(st->IsStatement());
    return nullptr;
}


static bool IsInterfaceObjLiteralAnnotation(ir::AnnotationUsage *annotation)
{
    if (annotation == nullptr || annotation->Expr() == nullptr) {
        return false;
    }
    ir::Expression *expr = annotation->Expr();
    if (expr->IsCallExpression()) {
        expr = expr->AsCallExpression()->Callee();
    }
    if (expr == nullptr || !expr->IsIdentifier()) {
        return false;
    }
    util::StringView const name = expr->AsIdentifier()->Name();
    return name == compiler::Signatures::INTERFACE_OBJ_LITERAL ||
           name == compiler::Signatures::ARKRUNTIME_ANNOTATION_INTERFACE_OBJECT_LITERAL;
}

static constexpr std::string_view OBJECT_LITERAL_SUFFIX = "$ObjectLiteral";

static bool IsIfaceMethodLiteralSyntheticClass(ObjectType *ty)
{
    if (ty == nullptr || ty->GetDeclNode() == nullptr || !ty->GetDeclNode()->IsClassDefinition() ||
        !ty->GetDeclNode()->AsClassDefinition()->HasAnnotations()) {
        return false;
    }
    auto *classDef = ty->GetDeclNode()->AsClassDefinition();
    for (auto *annotation : classDef->Annotations()) {
        if (IsInterfaceObjLiteralAnnotation(annotation)) {
            return true;
        }
    }
    std::string_view const mangled = ty->Name().Utf8();
    return mangled.find(OBJECT_LITERAL_SUFFIX) != std::string_view::npos;
}

static bool SyntheticIfaceLiteralImplementsReturnInterface(Checker *checker, ObjectType *literalClass,
                                                           ObjectType *returnIface)
{
    if (returnIface == nullptr || !returnIface->HasObjectFlag(ObjectFlags::INTERFACE)) {
        return false;
    }
    ir::AstNode *const returnDecl = returnIface->GetDeclNode();
    for (auto *impl : checker->GetInterfaces(literalClass)) {
        if (impl->GetDeclNode() == returnDecl) {
            return true;
        }
        if (checker->Relation()->IsIdenticalTo(impl, returnIface)) {
            return true;
        }
    }
    return false;
}

static bool IsValidReceiverParameter(Type *const thisType)
{
    if (thisType == nullptr) {
        return false;
    }

    if (thisType->IsArrayType() || thisType->IsTypeParameter()) {
        return true;
    }

    if (!thisType->IsObjectType() || thisType->IsEnumType()) {
        return false;
    }

    auto *const thisObjectType = thisType->AsObjectType();
    return thisObjectType->HasObjectFlag(ObjectFlags::CLASS | ObjectFlags::INTERFACE);
}

void CheckExtensionIsShadowedInCurrentClassOrInterface(checker::Checker *checker, checker::ObjectType *objType,
                                                       ir::ScriptFunction *extensionFunc, checker::Signature *signature)
{
    const auto methodName = extensionFunc->Id()->Name();

    // check if there are class and interfaces' instance fields with the same name as extensions.
    auto *const fieldVariable = objType->GetOwnProperty<checker::PropertyType::INSTANCE_FIELD>(checker, methodName);
    if (fieldVariable != nullptr) {
        checker->LogError(diagnostic::EXTENSION_NAME_CONFLICT_WITH_FIELD, {methodName, objType->Name()},
                          extensionFunc->Body()->Start());
        return;
    }

    // check if there are class and interfaces' instance methods with the same name as extensions.
    auto *const methodVariable = objType->GetOwnProperty<checker::PropertyType::INSTANCE_METHOD>(checker, methodName);
    if (methodVariable == nullptr || methodVariable->TsType()->IsTypeError()) {
        return;
    }

    if (methodVariable->TsType()->IsTypeError()) {
        return;
    }
    const auto *const funcType = methodVariable->TsType()->AsFunctionType();
    for (auto *funcSignature : funcType->CallSignatures()) {
        ES2PANDA_ASSERT(signature != nullptr);
        signature->SetReturnType(funcSignature->ReturnType());
        if (!checker::SignatureIsSupertypeOf(checker->Relation(), signature, funcSignature) &&
            !checker->HasSameAssemblySignature(signature, funcSignature)) {
            continue;
        }

        if (signature->Function()->IsGetter() || signature->Function()->IsSetter()) {
            checker->LogError(diagnostic::EXTENSION_NAME_CONFLICT_WITH_METHOD, {funcType->Name(), objType->Name()},
                              extensionFunc->Body()->Start());
        } else if (funcSignature->HasSignatureFlag(SignatureFlags::PUBLIC)) {
            checker->LogError(diagnostic::EXTENSION_FUNC_NAME_CONFLICT_WITH_METH, {funcType->Name(), objType->Name()},
                              extensionFunc->Body()->Start());
        } else {
            checker->LogDiagnostic(diagnostic::EXTENSION_NONPUBLIC_COLLISION, {funcType->Name(), objType->Name()},
                                   extensionFunc->Body()->Start());
        }
        return;
    }
}

void CheckExtensionIsShadowedByMethod(checker::Checker *checker, checker::ObjectType *objType,
                                      ir::ScriptFunction *extensionFunc, checker::Signature *signature)
{
    if (objType == nullptr) {
        return;
    }

    CheckExtensionIsShadowedInCurrentClassOrInterface(checker, objType, extensionFunc, signature);

    for (auto *interface : objType->Interfaces()) {
        CheckExtensionIsShadowedByMethod(checker, interface, extensionFunc, signature);
    }

    CheckExtensionIsShadowedByMethod(checker, objType->SuperType(), extensionFunc, signature);
}

static bool IsThisAssignmentTarget(const ir::ThisExpression *thisNode)
{
    auto *parent = thisNode->Parent();
    if (parent == nullptr || !parent->IsAssignmentExpression()) {
        return false;
    }
    return parent->AsAssignmentExpression()->Left() == thisNode;
}

static void ReplaceThisInExtensionMethod(checker::Checker *checker, ir::ScriptFunction *extensionFunc)
{
    //  Skip processing of possibly invalid extension method
    if (extensionFunc->Params().empty() ||
        !extensionFunc->Params()[0]->AsParameterExpression()->Ident()->IsReceiver()) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }

    auto thisVariable = extensionFunc->Params()[0]->Variable();
    extensionFunc->Body()->TransformChildrenRecursively(
        [=](ir::AstNode *ast) {
            if (ast->IsThisExpression()) {
                if (IsThisAssignmentTarget(ast->AsThisExpression())) {
                    checker->LogError(diagnostic::ASSIGNMENT_INVALID_LHS, {}, ast->Start());
                }
                auto *thisParam = checker->Allocator()->New<ir::Identifier>(varbinder::Binder::MANDATORY_PARAM_THIS,
                                                                            checker->Allocator());
                thisParam->SetRange(ast->Range());
                thisParam->SetParent(ast->Parent());
                thisParam->SetVariable(thisVariable);
                return static_cast<ir::AstNode *>(thisParam);
            }
            return ast;
        });
}

void CheckExtensionMethod(checker::Checker *checker, ir::ScriptFunction *extensionFunc, ir::AstNode *node)
{
    auto *const thisType =
        !extensionFunc->Signature()->Params().empty() ? extensionFunc->Signature()->Params()[0]->TsType() : nullptr;

    // "Extension Functions" are only allowed for classes, interfaces, arrays and type parameters extends from object.
    if (IsValidReceiverParameter(thisType)) {
        // Skip for arrays (array does not contain a class definition) and checked class definition.
        if (!thisType->IsArrayType() && !thisType->IsTypeParameter() &&
            thisType->Variable()->Declaration()->Node()->IsClassDefinition() &&
            !thisType->Variable()->Declaration()->Node()->AsClassDefinition()->IsClassDefinitionChecked()) {
            checker->Analyzer().CheckNode(thisType->Variable()->Declaration()->Node());
        }
        // NOTE(gogabr): should be done in a lowering
        ReplaceThisInExtensionMethod(checker, extensionFunc);
        if (extensionFunc->IsArrow()) {
            return;
        }

        checker::SignatureInfo *originalExtensionSigInfo = checker->Allocator()->New<checker::SignatureInfo>(
            extensionFunc->Signature()->GetSignatureInfo(), checker->Allocator());
        ES2PANDA_ASSERT(originalExtensionSigInfo != nullptr);
        originalExtensionSigInfo->minArgCount -= 1U;
        originalExtensionSigInfo->params.erase(originalExtensionSigInfo->params.begin());
        checker::Signature *originalExtensionSignature =
            checker->CreateSignature(originalExtensionSigInfo, extensionFunc->Signature()->ReturnType(), extensionFunc);

        // The shadowing check is only relevant for classes and interfaces,
        // since for arrays there are no other ways to declare a method other than "Extension Functions".
        if (thisType->IsObjectType()) {
            CheckExtensionIsShadowedByMethod(checker, thisType->AsObjectType(), extensionFunc,
                                             originalExtensionSignature);
        }

        // etsArrayType may extends method from GlobalObjectType
        if (thisType->IsArrayType()) {
            CheckExtensionIsShadowedByMethod(checker, checker->GlobalObjectType(), extensionFunc,
                                             originalExtensionSignature);
        }
    } else {
        checker->LogError(diagnostic::EXTENSION_FUNC_ON_INEXETENSIBLE, {}, node->Start());
    }
}

static void CheckMethodBodyForNativeAbstractDeclare(Checker *checker, ir::MethodDefinition *node,
                                                    ir::ScriptFunction *scriptFunc)
{
    if ((node->HasAnyModifier(ir::ModifierFlags::NATIVE) && !node->IsConstructor()) || node->HasAnyModifier(ir::ModifierFlags::ABSTRACT) || node->HasAnyModifier(ir::ModifierFlags::DECLARE)) {
        checker->LogError(diagnostic::UNEXPECTED_FUNC_BODY, {}, scriptFunc->Body()->Start());
    }
}

static void CheckNativeConstructorBody(Checker *checker, ir::MethodDefinition *node, ir::ScriptFunction *scriptFunc)
{
    if (node->HasAnyModifier(ir::ModifierFlags::NATIVE) && node->IsConstructor()) {
        checker->LogError(diagnostic::NATIVE_WITH_BODY, {}, scriptFunc->Body()->Start());
    }
}

void DoBodyTypeChecking(Checker *checker, ir::MethodDefinition *node, ir::ScriptFunction *scriptFunc)
{
    if (scriptFunc->HasBody()) {
        CheckMethodBodyForNativeAbstractDeclare(checker, node, scriptFunc);
        CheckNativeConstructorBody(checker, node, scriptFunc);
    }

    if (scriptFunc->WasChecked() || !scriptFunc->HasBody() ||
        (scriptFunc->IsExternal() && !scriptFunc->IsExternalOverload())) {
        return;
    }

    checker::ScopeContext scopeCtx(checker, scriptFunc->Scope());
    checker::SavedCheckerContext savedContext(checker, checker->Analyzer().State().Status(),
                                              checker->Analyzer().State().ContainingClass());
    checker->Analyzer().State().SetContainingSignature(checker->GetSignatureFromMethodDefinition(node));

    if (node->HasAnyModifier(ir::ModifierFlags::STATIC) && !node->IsConstructor() &&
        !checker->Analyzer().State().ContainingClass()->HasObjectFlag(checker::ObjectFlags::GLOBAL)) {
        checker->Analyzer().AddStatus(checker::CheckerStatus::IN_STATIC_CONTEXT);
    }

    if (node->IsConstructor()) {
        checker->Analyzer().AddStatus(checker::CheckerStatus::IN_CONSTRUCTOR);
    }

    if (node->IsExtensionMethod() && scriptFunc->Signature() != nullptr) {
        CheckExtensionMethod(checker, scriptFunc, node);
    }

    checker->Analyzer().CheckNode(scriptFunc->Body());
    scriptFunc->SetWasChecked();

    if (scriptFunc->ReturnTypeAnnotation() == nullptr) {
        /*
         * NOTE(knazarov): To not break compatibility with existing behaviour,
         * we keep return type of the AsyncImpl methods as Object.
         */
        if (scriptFunc->IsAsyncImplFunc()) {
            const auto oldReturnType = scriptFunc->Signature()->ReturnType();
            const auto newReturnType =
                checker::CreateUnionType(checker, {checker->CreatePromiseOf(oldReturnType), oldReturnType});
            scriptFunc->Signature()->SetReturnType(newReturnType);
        }

        for (auto &returnStatement : scriptFunc->ReturnStatements()) {
            returnStatement->SetReturnType(scriptFunc->Signature()->ReturnType());
        }
    }

    checker->Analyzer().State().SetContainingSignature(nullptr);
}

void CheckPredefinedMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc)
{
    if (scriptFunc->Signature() == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }

    auto const &position = scriptFunc->Start();

    bool isUndefined = scriptFunc->Signature()->ReturnType()->IsUndefinedType();

    auto const &name = scriptFunc->Id()->Name();
    auto const methodName = std::string {"The special predefined method '"} + std::string {name.Utf8()};

    if (name.Is(compiler::Signatures::GET_INDEX_METHOD)) {
        if (isUndefined) {
            checker->LogError(diagnostic::UNEXPECTED_VOID, {util::StringView(methodName)}, position);
        }
    } else if (name.Is(compiler::Signatures::SET_INDEX_METHOD)) {
        if (!isUndefined) {
            checker->LogError(diagnostic::UNEXPECTED_NONVOID, {util::StringView(methodName)}, position);
        }
    } else if (name.Is(compiler::Signatures::ITERATOR_METHOD)) {
        CheckIteratorMethodReturnType(checker, scriptFunc, position, methodName);
    }
}

static bool HasIteratorInterface(ObjectType const *const objectType)
{
    auto const hasIteratorInterfaceImpl = [](ObjectType const *const checkType, auto &&iteratorInterfaceImpl) -> bool {
        if (checkType->Name().Is(ir::ITERATOR_INTERFACE_NAME)) {
            return true;
        }
        for (const auto *const interface : checkType->Interfaces()) {
            if (iteratorInterfaceImpl(interface, iteratorInterfaceImpl)) {
                return true;
            }
        }
        return false;
    };

    return hasIteratorInterfaceImpl(objectType, hasIteratorInterfaceImpl);
}

void CheckIteratorMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc,
                                   const lexer::SourcePosition &position,
                                   [[maybe_unused]] const std::string &methodName)
{
    const auto *returnType = scriptFunc->Signature()->ReturnType();

    if (returnType->IsTypeParameter()) {
        returnType = checker->GetApparentType(returnType->AsTypeParameter()->GetConstraintType());
    }

    ES2PANDA_ASSERT(returnType != nullptr);
    if (returnType->IsObjectType() && HasIteratorInterface(returnType->AsObjectType())) {
        return;
    }

    while (returnType->IsObjectType() && returnType->AsObjectType()->SuperType() != nullptr) {
        returnType = returnType->AsObjectType()->SuperType();
        if (returnType->IsObjectType() && HasIteratorInterface(returnType->AsObjectType())) {
            return;
        }
    }

    checker->LogError(diagnostic::RETURN_ISNT_ITERATOR, {scriptFunc->Id()->Name()}, position);
}

static void SwitchMethodCallToFunctionCall(checker::Checker *checker, ir::CallExpression *expr, Signature *signature)
{
    ES2PANDA_ASSERT(expr->Callee()->IsMemberExpression());
    auto *memberExpr = expr->Callee()->AsMemberExpression();
    if (expr->Arguments().empty() || expr->Arguments()[0] != memberExpr->Object()) {
        expr->Arguments().insert(expr->Arguments().begin(), memberExpr->Object());
    }
    expr->SetSignature(signature);
    expr->SetCallee(memberExpr->Property());
    memberExpr->Property()->AsIdentifier()->SetParent(expr);
    expr->Arguments()[0]->SetParent(expr);
    auto scopeCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), ir::EnclosingScope(expr));
    checker->HandleUpdatedCallExpressionNode(expr);
    // Set TsType for new Callee(original member expression's Object)
    checker->Analyzer().CheckNode(expr->Callee());
}

checker::Signature *ResolveCallExtensionFunction(checker::Type *functionType, checker::Checker *checker,
                                                 ir::CallExpression *expr,
                                                 [[maybe_unused]] const TypeRelationFlag reportFlag)
{
    // We have to ways to call ExtensionFunction `function foo(this: A, ...)`:
    // 1. Make ExtensionFunction as FunctionCall: `foo(a,...);`
    // 2. Make ExtensionFunction as MethodCall: `a.foo(...)`, here `a` is the receiver;
    auto &signatures = expr->IsConstructorCall() ? functionType->AsObjectType()->ConstructSignatures(checker)
                                                 : functionType->AsFunctionType()->CallSignaturesOfMethodOrArrow();
    if (expr->Callee()->IsMemberExpression()) {
        // when handle extension function as MethodCall, we temporarily transfer the expr node from `a.foo(...)` to
        // `foo(a, ...)` and resolve the call. If we find the suitable signature, then switch the expr node to
        // function call.
        auto *memberExpr = expr->Callee()->AsMemberExpression();
        expr->Arguments().insert(expr->Arguments().begin(), memberExpr->Object());
        ArenaVector<Signature *> extSignatures(checker->Allocator()->Adapter());
        for (auto *sig : signatures) {
            if (sig->HasSignatureFlag(checker::SignatureFlags::EXTENSION_FUNCTION)) {
                extSignatures.push_back(sig);
            }
        }
        auto *signature = checker->FirstMatchSignatures(extSignatures, expr);
        if (signature == nullptr) {
            expr->Arguments().erase(expr->Arguments().begin());
            return nullptr;
        }

        SwitchMethodCallToFunctionCall(checker, expr, signature);
        return signature;
    }

    return checker->FirstMatchSignatures(signatures, expr);
}

checker::Signature *ResolveCallForClassMethod(checker::ExtensionFuncHelperType *type, checker::Checker *checker,
                                              ir::CallExpression *expr)
{
    ES2PANDA_ASSERT(expr->Callee()->IsMemberExpression());
    auto signature = checker->FirstMatchSignatures(type->ClassMethodType()->CallSignatures(), expr);
    if (signature != nullptr) {
        auto *memberExpr = expr->Callee()->AsMemberExpression();
        auto *var = type->ClassMethodType()->Variable();
        memberExpr->Property()->AsIdentifier()->SetVariable(var);
    }
    return signature;
}

checker::Signature *GetMostSpecificSigFromExtensionFuncAndClassMethod(checker::ExtensionFuncHelperType *type,
                                                                      checker::Checker *checker,
                                                                      ir::CallExpression *expr)
{
    // We try to find the most suitable signature for a.foo(...) both in ExtensionFunctionType and ClassMethodType.
    // So we temporarily transfer expr node from `a.foo(...)` to `a.foo(a, ...)`.
    // For allCallSignatures in ClassMethodType, temporarily insert the dummyReceiver into their signatureInfo,
    // otherwise we can't get the most suitable classMethod signature if all the extensionFunction signature mismatched.
    ArenaVector<Signature *> signatures(checker->Allocator()->Adapter());
    auto const &classMethodSignatures = type->ClassMethodType()->CallSignatures();
    auto const &extensionMethodSignatures = type->ExtensionMethodType()->CallSignaturesOfMethodOrArrow();

    signatures.insert(signatures.end(), classMethodSignatures.cbegin(), classMethodSignatures.cend());
    signatures.insert(signatures.end(), extensionMethodSignatures.cbegin(), extensionMethodSignatures.cend());

    auto *memberExpr = expr->Callee()->AsMemberExpression();
    auto *dummyReceiver = memberExpr->Object();
    auto *dummyReceiverVar = extensionMethodSignatures[0]->Params()[0];
    expr->Arguments().insert(expr->Arguments().begin(), dummyReceiver);
    const bool typeParamsNeeded = dummyReceiverVar->TsType()->IsObjectType();

    for (auto *methodCallSig : classMethodSignatures) {
        methodCallSig->GetSignatureInfo()->minArgCount++;
        auto &paramsVar = methodCallSig->Params();
        paramsVar.insert(paramsVar.begin(), dummyReceiverVar);
        auto &params = methodCallSig->Function()->ParamsForUpdate();
        params.insert(params.begin(), dummyReceiver);
        if (typeParamsNeeded) {
            auto &typeParams = methodCallSig->TypeParams();
            typeParams.insert(typeParams.end(), dummyReceiverVar->TsType()->AsObjectType()->TypeArguments().begin(),
                              dummyReceiverVar->TsType()->AsObjectType()->TypeArguments().end());
        }
    }

    auto *signature = checker->FirstMatchSignatures(signatures, expr);

    for (auto *methodCallSig : classMethodSignatures) {
        methodCallSig->GetSignatureInfo()->minArgCount--;
        auto &paramsVar = methodCallSig->Params();
        paramsVar.erase(paramsVar.begin());
        auto &params = methodCallSig->Function()->ParamsForUpdate();
        params.erase(params.begin());
        if (typeParamsNeeded) {
            auto &typeParams = methodCallSig->TypeParams();
            typeParams.resize(typeParams.size() - dummyReceiverVar->TsType()->AsObjectType()->TypeArguments().size());
        }
    }
    expr->Arguments().erase(expr->Arguments().begin());

    if (signature != nullptr) {
        if (signature->Owner()->GetDeclNode()->IsClassDefinition() &&
            signature->Owner()->GetDeclNode()->AsClassDefinition()->IsGlobal()) {
            SwitchMethodCallToFunctionCall(checker, expr, signature);
        } else {
            auto *var = type->ClassMethodType()->Variable();
            memberExpr->Property()->AsIdentifier()->SetVariable(var);
        }
    }
    return signature;
}

checker::Signature *ResolveCallForExtensionFuncHelperType(checker::ExtensionFuncHelperType *type,
                                                          checker::Checker *checker, ir::CallExpression *expr)
{
    ES2PANDA_ASSERT(expr->Callee()->IsMemberExpression());
    auto *calleeObj = expr->Callee()->AsMemberExpression()->Object();
    ERROR_SANITY_CHECK(checker, calleeObj->TsType()->IsObjectType(), return nullptr);
    bool isCalleeObjGlobal = calleeObj->TsType()->AsObjectType()->GetDeclNode()->IsClassDefinition() &&
                             calleeObj->TsType()->AsObjectType()->GetDeclNode()->AsClassDefinition()->IsGlobal();
    // for callExpr `a.foo`, there are 3 situations:
    // 1.`a.foo` is private method call of class A;
    // 2.`a.foo` is extension function of `A`(function with receiver `A`)
    // 3.`a.foo` is public method call of class A;
    Signature *signature = nullptr;
    if (checker->IsTypeIdenticalTo(checker->Analyzer().State().ContainingClass(), calleeObj->TsType()) || isCalleeObjGlobal) {
        // When called `a.foo` in `a.anotherFunc`, we should find signature through private or protected method firstly.
        signature = ResolveCallForClassMethod(type, checker, expr);
        if (signature != nullptr) {
            UpdateDeclarationFromSignature(checker, expr, signature);
            return signature;
        }
    }

    signature = GetMostSpecificSigFromExtensionFuncAndClassMethod(type, checker, expr);
    if (signature == nullptr) {
        checker->LogSignatureMismatch(type->ExtensionMethodType()->CallSignaturesOfMethodOrArrow(), expr->Arguments(),
                                      expr->Start(), "call");
    }

    UpdateDeclarationFromSignature(checker, expr, signature);
    return signature;
}

ArenaVector<checker::Signature *> GetUnionTypeSignatures(Checker *checker, checker::UnionType *etsUnionType)
{
    ArenaVector<checker::Signature *> callSignatures(checker->Allocator()->Adapter());

    for (auto *constituentType : etsUnionType->ConstituentTypes()) {
        if (constituentType->IsFunctionType()) {
            ArenaVector<checker::Signature *> tmpCallSignatures(checker->Allocator()->Adapter());
            tmpCallSignatures = constituentType->AsFunctionType()->CallSignatures();
            callSignatures.insert(callSignatures.end(), tmpCallSignatures.begin(), tmpCallSignatures.end());
        }
        if (constituentType->IsUnionType()) {
            ArenaVector<checker::Signature *> tmpCallSignatures(checker->Allocator()->Adapter());
            tmpCallSignatures = GetUnionTypeSignatures(checker, constituentType->AsUnionType());
            callSignatures.insert(callSignatures.end(), tmpCallSignatures.begin(), tmpCallSignatures.end());
        }
    }

    return callSignatures;
}

void ProcessExclamationMark(Checker *checker, ir::UnaryExpression *expr, checker::Type *operandType)
{
    FORWARD_VALUE_ON_TYPE_ERROR(checker, operandType, expr, EMPTY_VALUE);

    expr->SetTsType(checker->GlobalBooleanBuiltinType());
}

void SetTsTypeForUnaryExpression(Checker *checker, ir::UnaryExpression *expr, checker::Type *operandType)
{
    switch (expr->OperatorType()) {
        case lexer::TokenType::PUNCTUATOR_MINUS:
        case lexer::TokenType::PUNCTUATOR_PLUS:
        case lexer::TokenType::PUNCTUATOR_TILDE: {
            if (operandType == nullptr || !operandType->IsObjectType() ||
                !operandType->AsObjectType()->HasObjectFlag(checker::ObjectFlags::CONVERTIBLE_TO_NUMERIC)) {
                checker->LogError(diagnostic::OPERAND_NOT_NUMERIC, {}, expr->Argument()->Start());
                expr->SetTsType(checker->GlobalTypeError());
                break;
            }
            expr->SetTsType(expr->OperatorType() == lexer::TokenType::PUNCTUATOR_TILDE
                                ? checker->SelectGlobalIntegerTypeForNumeric(operandType)
                                : operandType);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK:
            ProcessExclamationMark(checker, expr, operandType);
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

checker::Type *GetIteratorType(Checker *checker, checker::Type *elemType, ir::AstNode *left)
{
    // Just to avoid extra nested level(s)
    // CC-OFFNXT(G.FMT.14-CPP) project code style
    auto const getIterType = [checker, elemType](ir::VariableDeclarator *const declarator) -> checker::Type * {
        if (declarator->TsType() == nullptr) {
            if (auto *resolved = checker->FindVariableInFunctionScope(declarator->Id()->AsIdentifier()->Name());
                resolved != nullptr) {
                resolved->SetTsType(elemType);
                return elemType;
            }
        } else {
            return declarator->Id()->Variable()->TsType();
        }
        return checker->GlobalTypeError();
    };

    checker::Type *iterType = nullptr;
    if (left->IsIdentifier()) {
        auto *const variable = left->Variable();
        ES2PANDA_ASSERT(variable != nullptr && variable->Declaration() != nullptr);

        auto *decl = variable->Declaration();
        if (decl->IsConstDecl() || decl->IsReadonlyDecl()) {
            const auto &errorMsg =
                decl->IsConstDecl() ? diagnostic::INVALID_CONST_ASSIGNMENT : diagnostic::INVALID_READONLY_ASSIGNMENT;
            checker->LogError(errorMsg, {variable->Name()}, decl->Node()->Start());
        }
        iterType = variable->TsType();
    } else if (left->IsVariableDeclaration()) {
        if (auto const &declarators = left->AsVariableDeclaration()->Declarators(); !declarators.empty()) {
            iterType = getIterType(declarators.front());
        }
    }

    if (iterType == nullptr) {
        checker->LogError(diagnostic::ITERATOR_TYPE_ABSENT, {}, left->Start());
        return checker->GlobalTypeError();
    }
    return checker->GetNonConstantType(iterType);
}

void CheckMainFunctionReturnType(checker::Type *funcReturnType, Checker *checker, ir::ScriptFunction *containingFunc,
                                 ir::ReturnStatement *st)
{
    const auto name = containingFunc->Scope()->InternalName().Mutf8();
    if (name.find(compiler::Signatures::MAIN_WITH_MANGLE_BEGIN) == std::string::npos) {
        return;
    }

    if (!containingFunc->IsDeclaredAsync()) {
        if (!funcReturnType->IsUndefinedType() &&
            !checker->Relation()->IsSupertypeOf(checker->GlobalIntBuiltinType(), funcReturnType)) {
            checker->LogError(diagnostic::MAIN_BAD_RETURN, {}, st->Start());
        }
        return;
    }

    if (!checker->IsPromiseType(funcReturnType) || !funcReturnType->IsObjectType()) {
        checker->LogError(diagnostic::ASYNC_MAIN_BAD_RETURN, {}, st->Start());
        return;
    }

    const auto rType = checker->PromiseTypeArg(funcReturnType->AsObjectType());
    if (!checker->Relation()->IsSupertypeOf(checker->GlobalUndefinedType(), rType) &&
        !checker->Relation()->IsSupertypeOf(checker->GlobalIntBuiltinType(), rType)) {
        checker->LogError(diagnostic::ASYNC_MAIN_BAD_RETURN, {}, st->Start());
        return;
    }
}

static bool CheckReturnTypeAssignability(Checker *checker, checker::Type *funcReturnType, checker::Type *argumentType,
                                         ir::Expression *stArgument)
{
    if (checker::AssignmentContext(checker->Relation(), stArgument, argumentType, funcReturnType, stArgument->Start(),
                                   std::nullopt, checker::TypeRelationFlag::DIRECT_RETURN)
            // CC-OFFNXT(G.FMT.02) project code style
            .IsAssignable()) {
        return true;
    }

    // InterfaceMethodObjectLiteralLowering replaces the literal TsType with a synthetic class before lambda
    // conversion; DIRECT_RETURN assignability still uses a relation that rejects that class vs the interface even
    // though the class implements it. Accept when the synthetic class is known to implement the declared return
    // interface.
    if (argumentType->IsObjectType() && funcReturnType->IsObjectType()) {
        auto *argObj = argumentType->AsObjectType();
        auto *retObj = funcReturnType->AsObjectType();
        if (IsIfaceMethodLiteralSyntheticClass(argObj) &&
            SyntheticIfaceLiteralImplementsReturnInterface(checker, argObj, retObj)) {
            return true;
        }
    }

    return false;
}

bool CheckReturnType(Checker *checker, checker::Type *funcReturnType, checker::Type *argumentType,
                     ir::Expression *stArgument, ir::ScriptFunction *containingFunc)
{
    // NOTE(knazarov): if false, funcReturnType is either invalid or under inference;
    // In first case, CTE will be thrown down the line;
    // In second case, no action is needed;
    if (containingFunc->IsAsyncFunc() && checker->IsPromiseType(funcReturnType)) {
        ES2PANDA_ASSERT(funcReturnType->IsObjectType() || funcReturnType->IsUnionType());
        if (funcReturnType->IsObjectType()) {
            if (CheckReturnTypeAssignability(checker, checker->PromiseTypeArg(funcReturnType->AsObjectType()),
                                             argumentType, stArgument)) {
                return true;
            }
        } else {
            /**
             * NOTE(knazarov): Since PREFERRED return type can be union (Promise<T1> | Promise<T2> <: Promise<Any>), we
             * should separately try and match the return statement arg to it's constituent types;
             * We do not match argumentType against Promise<T1 | T2>, since according to spec, such argumentType would
             * be invalid for preferred type Promise<T1> | Promise<T2> (actual return type can only be
             * Promise<T> <: Promise<T1> | Promise<T2>):
             * 16.3.1: An asynchronous function with the return type Promise<T> can explicitly return a Promise<T>
             * instance (in this case, the returned value is returned “as is”) or a value of type T;
             */
            // Check that we are indeed checking against PREFERRED return type; Otherwise, an error should have been
            // thrown before;
            ES2PANDA_ASSERT(containingFunc->ReturnTypeAnnotation() == nullptr);
            ES2PANDA_ASSERT(funcReturnType == containingFunc->GetPreferredReturnType());
            const auto constituentTypes = funcReturnType->AsUnionType()->ConstituentTypes();
            const auto isReturnTypeAssignable = [checker, argumentType, stArgument](checker::Type *t) {
                ES2PANDA_ASSERT(checker->IsPromiseType(t));
                ES2PANDA_ASSERT(t->IsObjectType());
                return CheckReturnTypeAssignability(checker, checker->PromiseTypeArg(t->AsObjectType()), argumentType,
                                                    stArgument);
            };
            if (std::any_of(constituentTypes.begin(), constituentTypes.end(), isReturnTypeAssignable)) {
                return true;
            }
        }
    }

    if (CheckReturnTypeAssignability(checker, funcReturnType, argumentType, stArgument)) {
        return true;
    }

    checker->LogError(diagnostic::ARROW_TYPE_MISMATCH, {argumentType, funcReturnType}, stArgument->Start());
    return false;
}

bool HasSingleReturnStatement(const ir::AstNode *node)
{
    auto count = 0;
    node->Iterate([&count](const ir::AstNode *child) {
        if (child->IsReturnStatement()) {
            count++;
        }
        count += HasSingleReturnStatement(child) ? 1 : 0;
    });
    return count == 1;
}

checker::Type *InferReturnType(Checker *checker, ir::ScriptFunction *containingFunc, ir::Expression *stArgument)
{
    ES2PANDA_ASSERT(containingFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    ES2PANDA_ASSERT(containingFunc->ReturnTypeAnnotation() == nullptr);

    //  First (or single) return statement in the function:
    const auto baseFuncReturnType =
        stArgument ? checker->GetNormalizedType(checker->GetNonConstantType(checker->Analyzer().CheckNode(stArgument)))
                   : checker->GlobalUndefinedType();
    /**
     * 15.7.2: If a function, a method, or a lambda is async, a return type is inferred by applying the above rules, and
     * if the return type T is not Promise, then the return type is assumed to be Promise<T>;
     */
    // NOTE(knazarov): Already implemented as `... and the return type is assumed to be Promise<Awaited<T>>` here, need
    // to consult with the spec before merge;
    const auto funcReturnType = containingFunc->IsAsyncFunc()
                                    ? checker->CreatePromiseOf(checker->UnwrapPromiseType(baseFuncReturnType))
                                    : baseFuncReturnType;
    containingFunc->Signature()->RemoveSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE);

    ES2PANDA_ASSERT(funcReturnType != nullptr);
    if (funcReturnType->IsTypeError()) {
        return funcReturnType;
    }

    /*
    when st_argment is ArrowFunctionExpression, need infer type for st_argment
    example code:
    ```
    return () => {}
    ```
    */

    containingFunc->Signature()->SetReturnType(funcReturnType);
    if (stArgument != nullptr && stArgument->IsIdentifier() && stArgument->OriginalNode() != nullptr &&
        stArgument->OriginalNode()->IsThisExpression() && containingFunc->IsMethod()) {
        containingFunc->Signature()->AddSignatureFlag(SignatureFlags::THIS_RETURN_TYPE);
    } else {
        containingFunc->Signature()->AddSignatureFlag(checker::SignatureFlags::INFERRED_RETURN_TYPE);
    }
    checker->Binder()->BuildFunctionName(containingFunc);

    if (stArgument != nullptr) {
        stArgument->SetPreferredType(funcReturnType);
    }

    return funcReturnType;
}

bool IsArrayExpressionValidInitializerForType(Checker *checker, const Type *const arrayExprPreferredType)
{
    const auto validForTarget = arrayExprPreferredType == nullptr  // preferred type will be inferred from elements
                                || arrayExprPreferredType->IsAnyArrayOrTupleType()  // valid for array or tuple types
                                || checker->Relation()->IsSupertypeOf(arrayExprPreferredType,  // valid for 'Object'
                                                                      checker->GlobalObjectType());

    return validForTarget;
}

checker::Type *ProcessReturnStatements(Checker *checker, ir::ScriptFunction *containingFunc, ir::ReturnStatement *st,
                                       ir::Expression *stArgument)
{
    const auto funcReturnType = containingFunc->Signature()->ReturnType();

    checker::Type *argumentType = nullptr;
    if (stArgument == nullptr) {
        // Assert that we did not deduce the type as `never` beforehand;
        ES2PANDA_ASSERT(
            !(containingFunc->IsDeclaredAsync() && checker->UnwrapPromiseType(funcReturnType)->IsNeverType()) &&
            !(!containingFunc->IsDeclaredAsync() && funcReturnType->IsNeverType()));
        /**
         * 15.7.2: If at least one of return statements has no expression, then type undefined is added to the return
         * type union.
         */
        argumentType = checker->GlobalUndefinedType();
    } else {
        if (stArgument->IsObjectExpression()) {
            stArgument->AsObjectExpression()->SetPreferredType(funcReturnType);
        }

        if (stArgument->IsMemberExpression()) {
            checker->SetArrayPreferredTypeForNestedMemberExpressions(stArgument->AsMemberExpression(), funcReturnType);
        }

        argumentType = checker->GetNonConstantType(checker->Analyzer().CheckNode(stArgument));
    }

    CheckMainFunctionReturnType(funcReturnType, checker, containingFunc, st);
    ES2PANDA_ASSERT(argumentType != nullptr);

    auto *const relation = checker->Relation();

    /*
     * 15.7.2: If there are k return statements (where k is 1 or more) with the identical type (see Type Identity)
     * expression R, then R is the return type;
     */
    if (!relation->IsIdenticalTo(funcReturnType, argumentType)) {
        /*
         * 15.7.2: If there are k return statements (where k is 2 or more) with expressions of types T1, ..., Tk,
         * then R is the union type of these types (T1 | ... | Tk), and its normalized version is the return type.
         * If at least one of return statements has no expression, then type undefined is added to the return type
         * union;
         */
        checker->ResolveReturnStatement(containingFunc, argumentType, st);
    }

    relation->SetFlags(checker::TypeRelationFlag::NONE);

    return containingFunc->Signature()->ReturnType();
}

bool CheckReturnTypeNecessity(ir::MethodDefinition *node)
{
    bool needReturnType = true;
    auto *scriptFunc = node->Function();
    needReturnType &= (node->HasAnyModifier(ir::ModifierFlags::NATIVE) || node->HasAnyModifier(ir::ModifierFlags::DECLARE));
    needReturnType &= !node->IsConstructor();
    ES2PANDA_ASSERT(scriptFunc != nullptr);
    needReturnType &= !scriptFunc->IsSetter();
    return needReturnType;
}

void CheckAllConstPropertyInitialized(checker::Checker *checker, ir::Module *pkg)
{
    auto globalDecl = std::find_if(pkg->Statements().begin(), pkg->Statements().end(), [](ir::AstNode *node) {
        return node->IsClassDeclaration() && node->AsClassDeclaration()->Definition()->IsGlobal();
    });
    if (globalDecl == pkg->Statements().end()) {
        return;
    }

    auto const &globalClassBody = (*globalDecl)->AsClassDeclaration()->Definition()->AsClassDefinition()->Body();
    for (auto const *prop : globalClassBody) {
        if (!prop->IsClassProperty()) {
            continue;
        }

        auto *classProp = prop->AsClassProperty();
        if (classProp->Key()->Variable() == nullptr) {
            continue;
        }

        if (classProp->Key()->Variable()->HasFlag(varbinder::VariableFlags::INIT_IN_STATIC_BLOCK) &&
            !classProp->Key()->Variable()->HasFlag(varbinder::VariableFlags::INITIALIZED)) {
            checker->LogError(diagnostic::MISSING_INIT_FOR_CONST_PACKAGE_PROP, {}, prop->Start());
        }
    }
}

// NOLINTBEGIN(readability-else-after-return)
bool IsBigIntZeroLiteral(const ir::Expression *expr)
{
    ES2PANDA_ASSERT(expr->IsBigIntLiteral());
    return expr->AsBigIntLiteral()->Str() == "0";
}

std::tuple<bool, bool> IsConstantTestValue(ir::Expression const *expr)
{
    if (expr->IsNullLiteral() || expr->IsUndefinedLiteral()) {
        return {true, false};
    } else if (expr->IsBooleanLiteral()) {
        return {true, expr->AsBooleanLiteral()->Value()};
    } else if (expr->IsStringLiteral()) {
        return {true, expr->AsStringLiteral()->Str().Length() != 0};
    } else if (expr->IsCharLiteral()) {
        return {true, expr->AsCharLiteral()->Char() != 0};
    } else if (expr->IsBigIntLiteral()) {
        return {true, !IsBigIntZeroLiteral(expr)};
    } else if (expr->IsNumberLiteral()) {
        auto num = expr->AsNumberLiteral()->Number();
        return {true, !num.IsZero()};
    } else if (expr->TsType()->IsEnumType() && expr->TsType()->IsConstantType()) {
        // NOTE(gogabr): Should handle enum constants
        return {false, false};
    }
    return {false, false};
}
// NOLINTEND(readability-else-after-return)

static bool IsNullishComparisonOperand(const ir::Expression *const expr, bool &compareAgainstNull)
{
    if (expr->IsNullLiteral()) {
        compareAgainstNull = true;
        return true;
    }
    if (expr->IsUndefinedLiteral()) {
        compareAgainstNull = false;
        return true;
    }

    auto *const exprType = expr->TsType();
    if (exprType == nullptr) {
        return false;
    }
    if (exprType->IsNullType()) {
        compareAgainstNull = true;
        return true;
    }
    if (exprType->IsUndefinedType()) {
        compareAgainstNull = false;
        return true;
    }

    return false;
}

static bool ExtractNullishComparisonOperands(const ir::BinaryExpression *binary, const ir::Expression *&checkedExpr,
                                             bool &compareAgainstNull)
{
    if (IsNullishComparisonOperand(binary->Left(), compareAgainstNull)) {
        checkedExpr = binary->Right();
        return true;
    }

    if (IsNullishComparisonOperand(binary->Right(), compareAgainstNull)) {
        checkedExpr = binary->Left();
        return true;
    }

    return false;
}

static std::optional<bool> EvaluateNullishEqualityTypeResult(const Type *checkedType, bool compareAgainstNull,
                                                             bool strict)
{
    if (!strict) {
        if (checkedType->DefinitelyNotNullish()) {
            return false;
        }
        if (checkedType->DefinitelyNullish()) {
            return true;
        }
        return std::nullopt;
    }

    if (compareAgainstNull) {
        if (checkedType->IsNullType()) {
            return true;
        }
        if (checkedType->DefinitelyNotNullish() || checkedType->IsUndefinedType()) {
            return false;
        }
        return std::nullopt;
    }

    if (checkedType->IsUndefinedType()) {
        return true;
    }
    if (checkedType->DefinitelyNotNullish() || checkedType->IsNullType()) {
        return false;
    }

    return std::nullopt;
}

static std::optional<bool> TryResolveNullishEqualityTestValue(const ir::Expression *const test)
{
    ES2PANDA_ASSERT(test != nullptr);

    if (!test->IsBinaryExpression()) {
        return std::nullopt;
    }

    auto *const binary = test->AsBinaryExpression();
    if (!binary->IsEquality()) {
        return std::nullopt;
    }

    bool strict = false;
    bool negate = false;
    switch (binary->OperatorType()) {
        case lexer::TokenType::PUNCTUATOR_EQUAL:
            break;
        case lexer::TokenType::PUNCTUATOR_NOT_EQUAL:
            negate = true;
            break;
        case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
            strict = true;
            break;
        case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
            strict = true;
            negate = true;
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }

    const ir::Expression *checkedExpr = nullptr;
    bool compareAgainstNull = false;
    if (!ExtractNullishComparisonOperands(binary, checkedExpr, compareAgainstNull)) {
        return std::nullopt;
    }

    auto *const checkedType = checkedExpr->TsType();
    if (checkedType == nullptr) {
        return std::nullopt;
    }
    auto const result = EvaluateNullishEqualityTypeResult(checkedType, compareAgainstNull, strict);
    if (!result.has_value()) {
        return std::nullopt;
    }

    return negate ? !result.value() : result.value();
}

static bool IsValueBasedTruthinessType(const Type *const conditionType)
{
    ES2PANDA_ASSERT(conditionType != nullptr);

    if (conditionType->IsEnumType()) {
        return true;
    }

    return conditionType->IsObjectType() && conditionType->AsObjectType()->HasObjectFlag(ObjectFlags::VALUE_TYPED);
}

static std::optional<bool> TryResolveTypeKnownTruthiness(const ir::Expression *const test)
{
    ES2PANDA_ASSERT(test != nullptr);

    auto *const testType = const_cast<Type *>(test->TsType());
    if (testType == nullptr) {
        return std::nullopt;
    }

    if (test->TsType()->DefinitelyNullish()) {
        return false;
    }

    auto [resolved, value] = IsConstantTestValue(test);
    if (resolved) {
        return value;
    }

    if (test->IsBinaryExpression()) {
        return std::nullopt;
    }

    if (testType->DefinitelyNotNullish() && !IsValueBasedTruthinessType(testType)) {
        return true;
    }

    return std::nullopt;
}

std::optional<bool> TryResolveConditionalTestValue(const ir::Expression *const test)
{
    if (auto const value = TryResolveTypeKnownTruthiness(test); value.has_value()) {
        return value;
    }

    return TryResolveNullishEqualityTestValue(test);
}

void UpdateDeclarationFromSignature(Checker *checker, ir::CallExpression *expr, checker::Signature *signature)
{
    if (signature == nullptr) {
        return;
    }

    ir::AstNode *callIdentifier = expr->Callee();
    while (callIdentifier != nullptr && callIdentifier->IsMemberExpression()) {
        callIdentifier = callIdentifier->AsMemberExpression()->Property();
    }
    if (callIdentifier == nullptr || !callIdentifier->IsIdentifier()) {
        return;
    }

    auto signatureVar = callIdentifier->Variable();
    if (signatureVar == nullptr || !signatureVar->HasFlag(varbinder::VariableFlags::METHOD) ||
        !signature->HasFunction()) {
        return;
    }

    auto sigName = signature->Function()->Id()->Name();
    if (callIdentifier->AsIdentifier()->Name() != sigName) {
        return;
    }

    ir::AstNode *declNode = signature->Function();
    while (!declNode->IsMethodDefinition()) {
        declNode = declNode->Parent();
    }
    auto allocator = checker->Allocator();
    auto newDecl = allocator->New<varbinder::FunctionDecl>(allocator, sigName, declNode);
    auto newVar = allocator->New<varbinder::LocalVariable>(newDecl, varbinder::VariableFlags::METHOD |
                                                                        varbinder::VariableFlags::SYNTHETIC);
    newVar->SetTsType(declNode->AsMethodDefinition()->TsType()->Clone(checker));
    callIdentifier->SetVariable(newVar);
}

}  // namespace ark::es2panda::checker
