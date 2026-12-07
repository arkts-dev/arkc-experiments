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

#include "checker/accessorResolution.h"
#include "checker/checkedOperations.h"
#include "checker/controlFlow.h"
#include "checker/declarations.h"
#include "checker/literalValue.h"
#include "checker/scopeContext.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/module.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/bigIntLiteral.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/charLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/thisExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statement.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "util/diagnostic.h"
#include "util/helpers.h"

#include <algorithm>
#include <cmath>
#include <unordered_set>

namespace ark::es2panda::checker {

static void CheckIteratorMethodReturnType(Checker *checker, ir::ScriptFunction *function,
                                          lexer::SourcePosition const &position, std::string const &methodName);

Type *GetReturnOperandType(Checker *checker, ir::ScriptFunction const *function, Type *returnType)
{
    if (!function->IsAsyncFunc() || !checker->IsPromiseType(returnType)) {
        return returnType;
    }

    // A callable returns Promise<T>, but its async body accepts T or Promise<T>.
    // Keep that operand contract for both contextual typing and bytecode guards;
    // treating it as Promise<T> alone casts a valid returned value to Promise.
    // Unwrap one layer here: recursive Awaited normalization is a different query.
    std::vector<Type *> alternatives {returnType};
    if (returnType->IsUnionType()) {
        for (auto *member : returnType->AsUnionType()->ConstituentTypes()) {
            ES2PANDA_ASSERT(member->IsObjectType() && checker->IsPromiseType(member));
            alternatives.push_back(checker->PromiseTypeArg(member->AsObjectType()));
        }
    } else {
        ES2PANDA_ASSERT(returnType->IsObjectType());
        alternatives.push_back(checker->PromiseTypeArg(returnType->AsObjectType()));
    }
    return checker::CreateUnionType(checker, std::move(alternatives));
}

void ApplyReturnType(Checker *checker, ir::ReturnStatement *statement, Type *type)
{
    statement->SetReturnType(type);
    auto *argument = statement->Argument();
    if (argument == nullptr) {
        return;
    }
    Type *argumentType = argument->TsType();
    if (argumentType == nullptr) {
        // An earlier invalid return contract can prevent operand checking.
        // Do not evaluate it again here or publish new flow effects while
        // applying a completed function result to its existing return metadata.
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }
    if (type->IsReferenceType() && !argumentType->IsReferenceType() &&
        checker->MaybeBoxInRelation(argumentType) == nullptr) {
        checker->LogError(diagnostic::INVALID_EXPR_IN_RETURN, {}, argument->Start());
    }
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

static void CheckExtensionIsShadowedInCurrentClassOrInterface(checker::Checker *checker, checker::ObjectType *objType,
                                                              ir::ScriptFunction *extensionFunc,
                                                              checker::Signature const *signature)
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
    const auto *const funcType = methodVariable->TsType()->AsMethodType();
    // LEGACY: shadowing compares erased applied source-call parameter shapes.
    // The receiver-free extension signature and instantiated member signature
    // are deliberate projections, not two methods emitted in a common record.
    // Keep these views explicit instead of recovering their functions' raw
    // declarations. The source-level shadowing rule requires a separate audit.
    auto const extension = checker::RuntimeSignature(signature, signature);
    for (auto *funcSignature : funcType->CallSignatures()) {
        ES2PANDA_ASSERT(signature != nullptr);
        auto const member = checker::RuntimeSignature(funcSignature, funcSignature);
        if (!checker::SignatureParametersIdentical(checker->Relation(), signature, funcSignature) &&
            !checker::RuntimeSignatureParametersIdentical(extension, member)) {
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

static void CheckExtensionIsShadowedByMethod(checker::Checker *checker, checker::ObjectType *objType,
                                             ir::ScriptFunction *extensionFunc, checker::Signature const *signature)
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
        // NOTE(gogabr): should be done in a lowering
        ReplaceThisInExtensionMethod(checker, extensionFunc);
        if (extensionFunc->IsArrow()) {
            return;
        }

        checker::SignatureInfo *originalExtensionSigInfo =
            checker->Allocator()->New<checker::SignatureInfo>(extensionFunc->Signature()->GetSignatureInfo());
        ES2PANDA_ASSERT(originalExtensionSigInfo != nullptr);
        originalExtensionSigInfo->minArgCount -= 1U;
        originalExtensionSigInfo->params.erase(originalExtensionSigInfo->params.begin());
        checker::Signature const *originalExtensionSignature =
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

static bool HasSourceSpelling(Checker *checker, Type const *result)
{
    std::unordered_set<Type const *> visited;
    std::vector<Type const *> work {result};
    auto visit = [&](Type const *child) {
        if (child != nullptr) {
            work.push_back(child);
        }
    };
    while (!work.empty()) {
        auto *type = work.back();
        work.pop_back();
        if (!visited.insert(type).second || type->IsTypeParameter()) {
            continue;
        }
        // Nominal types and aliases name a declaration. Only their arguments
        // form part of the written type at this use site.
        if (type->IsTypeAliasType()) {
            auto const &arguments = type->AsTypeAliasType()->TypeArguments();
            work.insert(work.end(), arguments.begin(), arguments.end());
            continue;
        }
        if (type->IsObjectType()) {
            auto *object = type->AsObjectType();
            if (auto *projection = object->GetUtilityProjection(); projection != nullptr) {
                visit(projection->source);
            } else {
                auto const &arguments = object->TypeArguments();
                work.insert(work.end(), arguments.begin(), arguments.end());
            }
            continue;
        }
        if (type->IsIntersectionType() || type->IsDifferenceType()) {
            auto *normalized = checker->GetNormalizedType(type);
            if (!normalized->IsIntersectionType() && !normalized->IsDifferenceType()) {
                work.push_back(normalized);
                continue;
            }
            if (!normalized->IsDifferenceType() ||
                !checker->Relation()->IsIdenticalTo(normalized->AsDifferenceType()->Subtrahend(),
                                                    checker->GlobalUnionUndefinedNull())) {
                return false;
            }
            // NonNullable<T> expresses this difference directly.
            type = normalized;
        }
        type->Iterate(visit);
    }
    return true;
}

void DoBodyTypeChecking(Checker *checker, ir::MethodDefinition *node, ir::ScriptFunction *scriptFunc)
{
    if (scriptFunc->HasBody()) {
        CheckMethodBodyForNativeAbstractDeclare(checker, node, scriptFunc);
        CheckNativeConstructorBody(checker, node, scriptFunc);
    }

    if (scriptFunc->WasChecked() || !scriptFunc->HasBody() ||
        (scriptFunc->IsExternal() && !scriptFunc->IsExternalOverload() &&
         !scriptFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE))) {
        return;
    }

    auto *const headerSignature = scriptFunc->Signature();
    FunctionBodyCheck body {checker, scriptFunc};
    if (body.HasTypeError()) {
        auto flags = scriptFunc->Signature()->Flags();
        flags &= ~SignatureFlags::NEED_RETURN_TYPE;
        scriptFunc->SetSignature(scriptFunc->Signature()->WithReturnType(checker->GlobalTypeError())->WithFlags(flags));
        PublishDeclarationSignature(scriptFunc, headerSignature);
        return;
    }

    if (scriptFunc->IsExternal()) {
        checker->Binder()->ResolveReferencesForScopeWithContext(scriptFunc->Body(), scriptFunc->Scope());
    }
    checker::ScopeContext scopeCtx(checker, scriptFunc->Scope());
    FlowScope flow(checker->Analyzer());
    if (node->IsExtensionMethod() && scriptFunc->Signature() != nullptr) {
        CheckExtensionMethod(checker, scriptFunc, node);
    }

    CheckFunctionBody(checker, scriptFunc);
    scriptFunc->SetWasChecked();

    if (scriptFunc->ReturnTypeAnnotation() == nullptr && !scriptFunc->IsConstructor()) {
        // Setters retain the accessor protocol's result slot. A throwing
        // optional-property default cannot specialize that slot to Never.
        if (!scriptFunc->IsAsyncImplFunc() && !scriptFunc->IsSetter()) {
            auto flags = scriptFunc->Signature()->Flags();
            flags &= ~SignatureFlags::NEED_RETURN_TYPE;
            auto *result = InferReturnTypeFromBody(checker, scriptFunc);
            if (checker->IsCheckingSource() && !HasSourceSpelling(checker, result)) {
                checker->LogError(diagnostic::INFERRED_RETURN_REQUIRES_ANNOTATION, {result}, scriptFunc->Id()->Start());
                result = checker->GlobalTypeError();
            }
            scriptFunc->SetSignature(scriptFunc->Signature()->WithReturnType(result)->WithFlags(flags));
        }
        /*
         * NOTE(knazarov): To not break compatibility with existing behaviour,
         * we keep return type of the AsyncImpl methods as Object.
         */
        if (scriptFunc->IsAsyncImplFunc()) {
            const auto oldReturnType = scriptFunc->Signature()->ReturnType();
            const auto newReturnType =
                checker::CreateUnionType(checker, {checker->CreatePromiseOf(oldReturnType), oldReturnType});
            scriptFunc->SetSignature(scriptFunc->Signature()->WithReturnType(newReturnType));
        }

        body.ValidateReturnType();
        auto *operandType = GetReturnOperandType(checker, scriptFunc, scriptFunc->Signature()->ReturnType());
        for (auto *statement : checker->Analyzer().State().ReturnStatements()) {
            ApplyReturnType(checker, statement, operandType);
        }
    }

    PublishDeclarationSignature(scriptFunc, headerSignature);
}

void CheckPredefinedMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc)
{
    // These restrictions belong to the source declaration. An adapter's carrier
    // annotation can spell undefined for a boxed generic result; that does not
    // turn its source getter into a void getter. The body and runtime layout of
    // the generated method are checked separately.
    // LEGACY: the predefined-method restrictions below still inspect the exact
    // source return form, rather than defining a general type-equivalence rule.
    if (auto *declaration = scriptFunc->BridgeDeclaration(); declaration != nullptr) {
        scriptFunc = declaration->Function();
    }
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

static void CheckIteratorMethodReturnType(Checker *checker, ir::ScriptFunction *scriptFunc,
                                          const lexer::SourcePosition &position,
                                          [[maybe_unused]] const std::string &methodName)
{
    const auto *returnType = scriptFunc->Signature()->ReturnType();

    if (returnType->IsTypeParameter()) {
        returnType = checker->GetMemberLookupType(const_cast<Type *>(returnType));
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

static void SwitchMethodCallToFunctionCall(checker::Checker *checker, ir::CallExpression *expr, Signature const *signature)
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

std::optional<SignatureMatch> ResolveCallExtensionFunction(checker::MethodType *functionType, checker::Checker *checker,
                                                           ir::CallExpression *expr)
{
    if (expr->Callee()->IsIdentifier()) {
        if (auto *accessors = expr->Callee()->AsIdentifier()->Accessors(); accessors != nullptr) {
            // Lowering supplied the checked declaration choice, then constructed
            // an ordinary static call with real receiver/value operands. Run the
            // normal argument checking against that exact immutable signature.
            auto *selected = accessors->Getter() != nullptr ? accessors->Getter() : accessors->Setter();
            ES2PANDA_ASSERT(selected != nullptr && selected->IsExtensionAccessor());
            ES2PANDA_ASSERT(accessors->Getter() == nullptr || accessors->Setter() == nullptr);
            return checker->FirstMatchSignatures({&selected, 1U}, expr->Arguments(), expr);
        }
    }
    // We have to ways to call ExtensionFunction `function foo(this: A, ...)`:
    // 1. Make ExtensionFunction as FunctionCall: `foo(a,...);`
    // 2. Make ExtensionFunction as MethodCall: `a.foo(...)`, here `a` is the receiver;
    auto const &signatures = functionType->CallSignatures();
    if (expr->Callee()->IsMemberExpression()) {
        // Match the explicit receiver argument without modifying the call or
        // any candidate declaration. Adapt the selected call only after resolution.
        auto *memberExpr = expr->Callee()->AsMemberExpression();
        ArenaVector<ir::Expression *> arguments(checker->Allocator()->Adapter());
        arguments.push_back(memberExpr->Object());
        arguments.insert(arguments.end(), expr->Arguments().begin(), expr->Arguments().end());
        ArenaVector<Signature const *> extSignatures(checker->Allocator()->Adapter());
        for (auto *sig : signatures) {
            if (sig->HasSignatureFlag(checker::SignatureFlags::EXTENSION_FUNCTION)) {
                extSignatures.push_back(sig);
            }
        }
        auto match = checker->FirstMatchSignatures(Span<Signature const *const>(extSignatures), arguments, expr);
        if (!match.has_value()) {
            return std::nullopt;
        }

        SwitchMethodCallToFunctionCall(checker, expr, match->applied);
        return match;
    }

    return checker->FirstMatchSignatures(Span<Signature const *const>(signatures), expr->Arguments(), expr);
}

std::optional<SignatureMatch> ResolveCallForExtensionFuncHelperType(checker::ExtensionFuncHelperType *type,
                                                                    checker::Checker *checker, ir::CallExpression *expr)
{
    ES2PANDA_ASSERT(expr->Callee()->IsMemberExpression());
    auto *member = expr->Callee()->AsMemberExpression();
    // Methods precede extensions, but an inaccessible or inapplicable method
    // must not prevent an extension from matching. Each group sees its actual
    // argument list: a method has an implicit receiver, an extension an explicit
    // first argument. Never insert dummy parameters or receiver type arguments
    // into shared signatures (or their source declarations) to combine the groups.
    util::DiagnosticStorage methodErrors;
    {
        auto entry = checker->Analyzer().State().ForkForTrial();
        InferMatchContext context {checker, util::DiagnosticType::SEMANTIC, expr->Range(), false};
        auto const firstDiagnostic = checker->DiagnosticEngine().GetDiagnosticStorage(util::DiagnosticType::SEMANTIC).size();
        auto const &methods = type->ClassMethodType()->CallSignatures();
        auto match = checker->FirstMatchSignatures(Span<Signature const *const>(methods), expr->Arguments(), expr);
        if (match.has_value() && context.ValidMatchStatus()) {
            member->Property()->AsIdentifier()->SetVariable(type->ClassMethodType()->Variable());
            return match;
        }
        // A failed method must not pollute a successful extension call. Retain
        // its local diagnostics until we know that both candidate sets failed.
        auto const &diagnostics = checker->DiagnosticEngine().GetDiagnosticStorage(util::DiagnosticType::SEMANTIC);
        std::copy_if(diagnostics.begin() + firstDiagnostic, diagnostics.end(), std::back_inserter(methodErrors),
                     [&context](auto const &diagnostic) { return context.IsInRange(*diagnostic); });
        context.Discard();
        checker->Analyzer().State() = std::move(entry);
    }
    // Contextual inference from a rejected method must not constrain extensions.
    for (auto *argument : expr->Arguments()) {
        checker->Analyzer().DiscardUnreachableChecks(argument);
        argument->CleanCheckInformation();
    }
    auto match = ResolveCallExtensionFunction(type->ExtensionMethodType(), checker, expr);
    if (!match.has_value()) {
        for (auto &diagnostic : methodErrors) {
            checker->DiagnosticEngine().InsertLog(std::move(diagnostic));
        }
        checker->LogSignatureMismatch(Span<Signature const *const>(type->ExtensionMethodType()->CallSignatures()),
                                      expr->Arguments(), expr->Start(), "call");
    }
    return match;
}

static void ProcessExclamationMark(Checker *checker, ir::UnaryExpression *expr, checker::Type *operandType)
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
        auto *binding = declarator->Id()->Variable();
        if (binding == nullptr) {
            return checker->GlobalTypeError();
        }
        return declarator->TsType() == nullptr ? binding->SetTsType(elemType) : binding->TsType();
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
    return checker->WidenStringLiterals(iterType);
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
            !checker->Relation()->IsSubtypeOf(funcReturnType, checker->GlobalIntBuiltinType())) {
            checker->LogError(diagnostic::MAIN_BAD_RETURN, {}, st->Start());
        }
        return;
    }

    if (!checker->IsPromiseType(funcReturnType) || !funcReturnType->IsObjectType()) {
        checker->LogError(diagnostic::ASYNC_MAIN_BAD_RETURN, {}, st->Start());
        return;
    }

    const auto rType = checker->PromiseTypeArg(funcReturnType->AsObjectType());
    if (!checker->Relation()->IsSubtypeOf(rType, checker->GlobalUndefinedType()) &&
        !checker->Relation()->IsSubtypeOf(rType, checker->GlobalIntBuiltinType())) {
        checker->LogError(diagnostic::ASYNC_MAIN_BAD_RETURN, {}, st->Start());
        return;
    }
}

static bool CheckReturnTypeAssignability(Checker *checker, checker::Type *funcReturnType, checker::Type *argumentType,
                                         ir::Expression *stArgument)
{
    return checker::AssignmentContext(checker->Relation(), stArgument, argumentType, funcReturnType, stArgument->Start(),
                                      std::nullopt)
        .IsAssignable();
}

bool CheckReturnType(Checker *checker, checker::Type *funcReturnType, checker::Type *argumentType,
                     ir::Expression *stArgument, ir::ScriptFunction *containingFunc)
{
    // Whether an async return needs unwrapping depends on the completed
    // contextual return type. Defer the operation, not a guessed inner branch.
    auto *conditional = stArgument != nullptr && stArgument->IsConditionalExpression() && argumentType->IsUnionType()
                            ? stArgument->AsConditionalExpression()
                            : nullptr;
    auto operands = conditional == nullptr ? std::array<ir::Expression *, 2> {}
                                           : GetConditionalValueOperands(checker, conditional);
    std::array<Type *, 2> types {operands[0] == nullptr ? nullptr : operands[0]->TsType(),
                                 operands[1] == nullptr ? nullptr : operands[1]->TsType()};
    if (checker->Analyzer().DeferArgumentCheck(
            argumentType, funcReturnType,
            [=](Substitution const &substitution) {
                if (conditional != nullptr) {
                    auto *target = funcReturnType->Substitute(checker->Relation(), &substitution);
                    bool accepted = true;
                    for (size_t index = 0; index < operands.size(); ++index) {
                        if (operands[index] != nullptr) {
                            auto *type = types[index]->Substitute(checker->Relation(), &substitution);
                            accepted =
                                CheckReturnType(checker, target, type, operands[index], containingFunc) && accepted;
                        }
                    }
                    return accepted;
                }

                return CheckReturnType(checker, funcReturnType->Substitute(checker->Relation(), &substitution),
                                       argumentType->Substitute(checker->Relation(), &substitution), stArgument,
                                       containingFunc);
            },
            stArgument)) {
        return true;
    }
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

// Only expressions producing a fresh string literal widen. A conditional
// forwards the value of its selected arm, including any freshness.
static bool HasFreshStringLiteral(Checker *checker, ir::Expression *value)
{
    if (value->IsConditionalExpression()) {
        for (auto *arm : GetConditionalValueOperands(checker, value->AsConditionalExpression())) {
            if (arm != nullptr && HasFreshStringLiteral(checker, arm)) {
                return true;
            }
        }
        return false;
    }
    return value->IsStringLiteral() || value->IsTemplateLiteral();
}

Type *WidenFreshStringLiterals(Checker *checker, ir::Expression *value, Type *type)
{
    if ((type->IsStringLiteralType() || type->IsUnionType()) && HasFreshStringLiteral(checker, value)) {
        return checker->WidenStringLiterals(type);
    }
    return type;
}

Type *InferReturnTypeFromBody(checker::Checker *checker, ir::ScriptFunction *func)
{
    ES2PANDA_ASSERT(func->ReturnTypeAnnotation() == nullptr && func->HasBody());

    // LEGACY: loop and exception edges still use conservative snapshots.
    // Infer only from return statements the body checker recorded as reachable.
    const bool isAsyncFunc = func->IsAsyncFunc();
    const bool noNormalExit = !checker->Analyzer().State().HasNormalContinuation();
    // UNDECIDED: only an arrow with an explicit throw and no return infers
    // Never. A named method with the same body can satisfy a void override.
    if (func->IsArrow() && !func->HasReturnStatement() && func->HasThrowStatement() && noNormalExit) {
        return isAsyncFunc ? checker->CreatePromiseOf(checker->GlobalNeverType()) : checker->GlobalNeverType();
    }

    std::vector<Type *> returnTypes {};
    for (auto *ret : checker->Analyzer().State().ReturnStatements()) {
        if (ret->Argument() == nullptr) {
            returnTypes.push_back(checker->GlobalUndefinedType());
            continue;
        }

        auto *source = ret->Argument()->TsType();
        ES2PANDA_ASSERT(source != nullptr);
        auto *widened = WidenFreshStringLiterals(checker, ret->Argument(), source);
        auto *target = ret->ReturnType();
        auto *relation = checker->Relation();
        // A checked return conversion determines the produced value's type.
        // Otherwise preserve a proven contextual refinement (for example a
        // String literal result) instead of widening it away. An unresolved
        // inference target supplies no such evidence about its own solution.
        if (target != nullptr && !ContainsTypeError(source) && !ContainsTypeError(target) &&
            !checker->Analyzer().ContainsInferenceParameter(target) &&
            relation->GetAssignmentResult(source, target) == AssignmentResult::ACCEPTED &&
            (!relation->IsSubtypeOf(source, target) || relation->IsSubtypeOf(target, widened))) {
            returnTypes.push_back(target);
        } else {
            ES2PANDA_ASSERT(widened != nullptr);
            returnTypes.push_back(widened);
        }
    }

    auto *result = returnTypes.empty() ? checker->GlobalUndefinedType()
                                       : checker->GetNormalizedType(CreateUnionType(checker, std::move(returnTypes)));
    return isAsyncFunc ? checker->CreatePromiseOf(checker->UnwrapPromiseType(result)) : result;
}

checker::Type *InferReturnType(Checker *checker, ir::ScriptFunction *containingFunc, ir::Expression *stArgument)
{
    ES2PANDA_ASSERT(containingFunc->Signature()->HasSignatureFlag(checker::SignatureFlags::NEED_RETURN_TYPE));
    ES2PANDA_ASSERT(containingFunc->ReturnTypeAnnotation() == nullptr);

    auto *baseFuncReturnType = checker->GlobalUndefinedType();
    if (stArgument != nullptr) {
        Type *type = checker->Analyzer().CheckNode(stArgument);
        baseFuncReturnType = checker->GetNormalizedType(WidenFreshStringLiterals(checker, stArgument, type));
    }
    /**
     * 15.7.2: If a function, a method, or a lambda is async, a return type is inferred by applying the above rules, and
     * if the return type T is not Promise, then the return type is assumed to be Promise<T>;
     */
    // NOTE(knazarov): Already implemented as `... and the return type is assumed to be Promise<Awaited<T>>` here, need
    // to consult with the spec before merge;
    const auto funcReturnType = containingFunc->IsAsyncFunc()
                                    ? checker->CreatePromiseOf(checker->UnwrapPromiseType(baseFuncReturnType))
                                    : baseFuncReturnType;
    auto flags = containingFunc->Signature()->Flags();
    flags &= ~SignatureFlags::NEED_RETURN_TYPE;

    ES2PANDA_ASSERT(funcReturnType != nullptr);
    if (funcReturnType->IsTypeError()) {
        containingFunc->SetSignature(containingFunc->Signature()->WithReturnType(funcReturnType)->WithFlags(flags));
        return funcReturnType;
    }

    /*
    when st_argment is ArrowFunctionExpression, need infer type for st_argment
    example code:
    ```
    return () => {}
    ```
    */

    if (stArgument != nullptr && stArgument->IsIdentifier() && stArgument->OriginalNode() != nullptr &&
        stArgument->OriginalNode()->IsThisExpression() && containingFunc->IsMethod()) {
        flags |= SignatureFlags::THIS_RETURN_TYPE;
    } else {
        flags |= SignatureFlags::INFERRED_RETURN_TYPE;
    }
    containingFunc->SetSignature(containingFunc->Signature()->WithReturnType(funcReturnType)->WithFlags(flags));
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
                                || checker->Relation()->IsSubtypeOf(                // valid for 'Object'
                                       checker->GlobalObjectType(), arrayExprPreferredType);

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

        Type *type = checker->Analyzer().CheckNode(stArgument);
        argumentType = WidenFreshStringLiterals(checker, stArgument, type);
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
        checker->ResolveReturnStatement(containingFunc, argumentType);
    }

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

std::optional<bool> GetLiteralTruthiness(ir::Expression const *expr)
{
    if (expr->IsNullLiteral() || expr->IsUndefinedLiteral())
        return false;
    if (expr->IsBooleanLiteral())
        return expr->AsBooleanLiteral()->Value();
    if (expr->IsStringLiteral())
        return !expr->AsStringLiteral()->Str().Empty();
    if (expr->IsCharLiteral())
        return expr->AsCharLiteral()->Char() != 0;
    if (expr->IsBigIntLiteral())
        return !IsBigIntZeroLiteral(expr);
    if (expr->IsNumberLiteral()) {
        auto const &number = expr->AsNumberLiteral()->Number();
        if (number.ConversionError())
            return std::nullopt;
        return !number.IsZero() && !(number.IsReal() && std::isnan(number.GetDouble()));
    }
    return std::nullopt;
}
// NOLINTEND(readability-else-after-return)

static Type const *NullishComparisonOperand(Checker *checker, ir::Expression const *expression)
{
    if (expression->IsNullLiteral()) {
        return checker->GlobalNullType();
    }
    if (expression->IsUndefinedLiteral()) {
        return checker->GlobalUndefinedType();
    }
    auto *type = expression->TsType();
    return type != nullptr && (type->IsNullType() || type->IsUndefinedType()) ? type : nullptr;
}

static std::optional<bool> TryResolveNullishEqualityTestValue(Checker *checker, ir::Expression const *test)
{
    ES2PANDA_ASSERT(test != nullptr);
    if (!test->IsBinaryExpression() || !test->AsBinaryExpression()->IsEquality()) {
        return std::nullopt;
    }
    auto *binary = test->AsBinaryExpression();
    auto *marker = NullishComparisonOperand(checker, binary->Left());
    auto *source = binary->Right()->TsType();
    if (marker == nullptr) {
        marker = NullishComparisonOperand(checker, binary->Right());
        source = binary->Left()->TsType();
    }
    auto *relation = checker->Relation();
    if (marker == nullptr || source == nullptr || relation->IsSubtypeOf(source, checker->GlobalNeverType())) {
        return std::nullopt;
    }

    auto op = binary->OperatorType();
    bool strict = op == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
                  op == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
    bool negate = op == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
                  op == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
    if (relation->IsSubtypeOf(source, strict ? marker : checker->GlobalUnionUndefinedNull())) {
        return !negate;
    }
    bool excluded = !strict               ? relation->IsDisjointFromNullish(source)
                    : marker->IsNullType() ? relation->IsDisjointFromNull(source)
                                           : relation->IsDisjointFromUndefined(source);
    return excluded ? std::optional<bool>(negate) : std::nullopt;
}

static std::optional<bool> TryResolveTypeKnownTruthiness(Checker *checker, const ir::Expression *const test)
{
    ES2PANDA_ASSERT(test != nullptr);

    auto const *const testType = test->TsType();
    if (testType == nullptr) {
        return std::nullopt;
    }

    if (checker->Relation()->IsSubtypeOf(testType, checker->GlobalNeverType()))
        return std::nullopt;
    if (checker->Relation()->IsNullishOnly(test->TsType())) {
        return false;
    }

    if (auto value = GetLiteralTruthiness(test); value.has_value())
        return value;

    if (test->IsBinaryExpression()) {
        return std::nullopt;
    }

    if (checker->Relation()->IsDisjointFromNullish(testType) &&
        checker->Relation()->HasOnlyTruthyNonNullishValues(testType)) {
        return true;
    }

    return std::nullopt;
}

std::optional<bool> TryResolveConditionalTestValue(Checker *checker, const ir::Expression *const test)
{
    if (auto value = test->ConditionValue(); value.has_value()) {
        return value;
    }
    if (auto const value = TryResolveTypeKnownTruthiness(checker, test); value.has_value()) {
        return value;
    }

    // LEGACY source-type result: reflection can pass undefined to a reference parameter,
    // so the declared source type alone cannot establish this comparison at runtime.
    if (auto value = TryResolveNullishEqualityTestValue(checker, test); value.has_value()) {
        return value;
    }

    if (test->IsBinaryExpression()) {
        auto *binary = test->AsBinaryExpression();
        auto *source = binary->Left()->TsType();
        auto *target = binary->Right()->TsType();
        if (binary->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF && source != nullptr && target != nullptr &&
            !checker->Relation()->IsSubtypeOf(source, checker->GlobalNeverType())) {
            if (checker->Relation()->IsCoveredByInstanceof(source, GetInstanceofCheck(checker, target))) {
                // This certifies the actual emitted predicate, including its nil
                // branches. Source subtyping alone does not certify a carrier test.
                return true;
            }
            auto *accepted = EffectiveTypeQuery(checker).GetInstanceofUpperBound(const_cast<Type *>(target));
            if (!ContainsTypeError(accepted) &&
                checker->Relation()->IsIntersectionSubtypeOf(source, accepted, checker->GlobalNeverType())) {
                return false;
            }
        }
    }
    return std::nullopt;
}

std::array<ir::Expression *, 2> GetConditionalValueOperands(Checker *checker, ir::ConditionalExpression *expression)
{
    auto contributes = [checker](ir::Expression *operand) {
        return CanCompleteNormally(checker, operand, operand->TsType()) ? operand : nullptr;
    };
    if (!CanCompleteNormally(checker, expression->Test(), expression->Test()->TsType())) {
        return {};
    }
    if (auto known = TryResolveConditionalTestValue(checker, expression->Test()); known.has_value()) {
        return {contributes(*known ? expression->Consequent() : expression->Alternate()), nullptr};
    }
    return {contributes(expression->Consequent()), contributes(expression->Alternate())};
}


}  // namespace ark::es2panda::checker
