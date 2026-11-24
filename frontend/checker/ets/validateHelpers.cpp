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
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "varbinder/variableFlags.h"

namespace ark::es2panda::checker {

void Checker::ValidatePropertyAccess(varbinder::Variable *var, ObjectType *obj, ir::Expression const *expr)
{
    if ((Analyzer().State().Status() & CheckerStatus::IGNORE_VISIBILITY) != 0U) {
        return;
    }

    if (var->HasFlag(varbinder::VariableFlags::METHOD)) {
        return;
    }

    if (var->HasFlag(varbinder::VariableFlags::PRIVATE) || var->HasFlag(varbinder::VariableFlags::PROTECTED)) {
        ES2PANDA_ASSERT(var->Declaration() != nullptr);
        ES2PANDA_ASSERT(var->Declaration()->Node()->Parent()->IsClassDefinition());
        auto *propDeclaringObjType =
            var->Declaration()->Node()->Parent()->AsClassDefinition()->TsType()->AsObjectType();
        if ((Relation()->IsIdenticalTo(Analyzer().State().ContainingClass(), propDeclaringObjType) ||
             Relation()->IsIdenticalTo(Analyzer().State().ContainingClass()->GetOriginalBaseType(),
                                       propDeclaringObjType->GetOriginalBaseType())) &&
            (propDeclaringObjType->IsPropertyInherited(this, var) || obj->IsPropertyInherited(this, var))) {
            return;
        }

        if (var->HasFlag(varbinder::VariableFlags::PROTECTED) &&
            Relation()->IsRuntimeSubtypeOf(Analyzer().State().ContainingClass(), propDeclaringObjType) &&
            obj->IsPropertyInherited(this, var)) {
            return;
        }

        LogError(diagnostic::PROP_INVISIBLE, {var->Name()}, expr->Start());
    }
}

static bool IsStaticInvoke(ir::MemberExpression *const expr)
{
    ir::Identifier *ident = nullptr;
    if (expr->Object()->IsIdentifier()) {
        ident = expr->Object()->AsIdentifier();
    } else if (expr->Object()->IsMemberExpression()) {
        auto object = expr->Object();

        while (object->IsMemberExpression()) {
            object = object->AsMemberExpression()->Object();
        }
        if (object->IsIdentifier()) {
            ident = object->AsIdentifier();
        }
    }

    return (ident != nullptr &&
            (ident->Variable()->Declaration()->IsClassDecl() || ident->Variable()->Declaration()->IsImportDecl()));
}

void Checker::ValidateCallExpressionIdentifier(ir::Identifier *const ident, Type *const type)
{
    if (type->IsTypeError()) {
        return;
    }
    ir::CallExpression *callExpr = nullptr;
    if (ident->Parent()->IsMemberExpression() && IsStaticInvoke(ident->Parent()->AsMemberExpression())) {
        callExpr = ident->Parent()->Parent()->AsCallExpression();
    } else if (ident->Parent()->IsCallExpression()) {
        callExpr = ident->Parent()->AsCallExpression();
    } else {
        return;
    }

    if (ident->Variable()->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE)) {
        if (callExpr->Callee()->Variable() != nullptr && callExpr->Callee()->Variable()->Name().Is("with")) {
            LogError(diagnostic::ERROR_ARKTS_NO_WITH, callExpr->Start());
        }
    }

    if (ident->Variable()->HasFlag(varbinder::VariableFlags::CLASS) && callExpr->Callee() != ident &&
        callExpr->Callee() != ident->Parent()) {
        std::ignore = TypeError(ident, diagnostic::CLASS_AS_OBJ, {ident->ToString()}, ident->Start());
    }

    if (ident->Variable()->HasFlag(varbinder::VariableFlags::INTERFACE) && callExpr->Callee() != ident &&
        callExpr->Callee() != ident->Parent()) {
        std::ignore = TypeError(ident, diagnostic::INTERFACE_AS_OBJ, {ident->ToString()}, ident->Start());
    }

    if (ident->Variable()->HasFlag(varbinder::VariableFlags::ENUM_LITERAL) && callExpr->Callee() != ident &&
        callExpr->Callee() != ident->Parent()) {
        std::ignore = TypeError(ident, diagnostic::ENUM_AS_OBJ, {ident->ToString()}, ident->Start());
    }

    if (ident->Variable()->HasFlag(varbinder::VariableFlags::NAMESPACE) && callExpr->Callee() != ident &&
        callExpr->Callee() != ident->Parent()) {
        std::ignore = TypeError(ident, diagnostic::NAMESPACE_AS_OBJ, {ident->ToString()}, ident->Start());
    }

    if (callExpr->Callee() != ident && callExpr->Callee() != ident->Parent()) {
        return;
    }

    ES2PANDA_ASSERT(ident->Variable() != nullptr);
    if (ident->Variable()->Declaration()->Node() != nullptr &&
        ident->Variable()->Declaration()->Node()->IsOverloadDeclaration()) {
        return;
    }
    if (ident->Variable()->Declaration()->Node() != nullptr &&
        ident->Variable()->Declaration()->Node()->IsImportNamespaceSpecifier()) {
        std::ignore = TypeError(ident, diagnostic::NAMESPACE_CALL, {ident->ToString()}, ident->Start());
    }
    if (type->IsArrowType()) {
        return;
    }
    if (type->IsMethodType()) {
        return;
    }

    if (TryTransformingToStaticInvoke(ident, type)) {
        return;
    }

    // Invalid uses must not poison the shared declaration type: unreachable optional-call
    // branches are checked with diagnostics suppressed, then removed by lowering.
    std::ignore = TypeError(ident, diagnostic::EXPR_NOT_CALLABLE, {}, ident->Start());
}

static void ValidateNewClassInstanceIdentifier(Checker *checker, ir::Identifier *const ident)
{
    auto const resolved = ident->Variable();
    ES2PANDA_ASSERT_POS(resolved != nullptr, checker->GetPositionForDiagnostic());

    if (ident->Parent()->AsNewClassInstanceExpression()->GetTypeRef() == ident &&
        !resolved->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE) && !resolved->TsType()->IsTypeError()) {
        checker->LogError(diagnostic::REF_INVALID, {ident->Name()}, ident->Start());
    }
}

static void ValidateMemberIdentifier(Checker *checker, ir::Identifier *const ident)
{
    auto const resolved = ident->Variable();
    // Handles Enum[enumVar] MemberExpression
    if (resolved->Declaration()->Node()->IsClassDefinition() &&
        resolved->Declaration()->Node()->AsClassDefinition()->TsType()->IsEnumType() &&
        ident->Parent()->AsMemberExpression()->HasMemberKind(ir::MemberExpressionKind::ELEMENT_ACCESS)) {
        return;
    }
    if (ident->Parent()->AsMemberExpression()->IsComputed()) {
        if ((resolved != nullptr) && !resolved->Declaration()->PossibleTDZ()) {
            checker->WrongContextErrorClassifyByType(ident);
        }
        return;
    }
}

static void ValidateAssignmentIdentifier(Checker *checker, ir::Identifier *const ident, Type *const type)
{
    auto const resolved = ident->Variable();
    auto const resovledType = resolved->TsType();
    const auto *const assignmentExpr = ident->Parent()->AsAssignmentExpression();
    if (assignmentExpr->Left() == ident && resovledType != nullptr &&
        (resovledType->IsMethodType() && resovledType->AsMethodType()->HasGetter()) &&
        !(resovledType->IsMethodType() && resovledType->AsMethodType()->HasSetter())) {
        checker->LogError(diagnostic::ASSIGN_TO_READONLY_PROP, {}, ident->Start());
        return;
    }
    if (assignmentExpr->Left() == ident && (resolved != nullptr) && !resolved->Declaration()->PossibleTDZ() &&
        resovledType != nullptr && !(resovledType->IsMethodType() && resovledType->AsMethodType()->IsAccessor())) {
        checker->WrongContextErrorClassifyByType(ident);
        return;
    }

    if (assignmentExpr->Right() == ident && (resolved != nullptr) && !resolved->Declaration()->PossibleTDZ() &&
        !type->IsMethodType() && resovledType != nullptr &&
        !(resovledType->IsMethodType() && resovledType->AsMethodType()->IsAccessor())) {
        checker->WrongContextErrorClassifyByType(ident);
        return;
    }
}

static bool ValidateBinaryExpressionIdentifier(Checker *checker, ir::Identifier *const ident, Type *const type)
{
    auto const resolved = ident->Variable();
    const auto *const binaryExpr = ident->Parent()->AsBinaryExpression();
    bool isFinished = false;

    bool isInstanceOfKeyword = binaryExpr->OperatorType() == lexer::TokenType::KEYW_INSTANCEOF;
    if (isInstanceOfKeyword && binaryExpr->Left() == ident) {
        // Declaration metadata becomes an arrow at the identifier value boundary.
        // Validate that resulting value there, rather than treating MethodType as
        // a runtime reference representation here.
        if (!type->IsMethodType() && !checker->IsReferenceType(type)) {
            std::ignore = checker->TypeError(ident, diagnostic::INSTANCEOF_NONOBJECT, {ident->Name()}, ident->Start());
        }
        isFinished = true;
    }

    if (binaryExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING ||
        binaryExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_OR ||
        binaryExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) {
        if ((resolved != nullptr) && (!resolved->Declaration()->PossibleTDZ() && !type->IsMethodType())) {
            checker->WrongContextErrorClassifyByType(ident);
        }
        isFinished = true;
    }
    if (isInstanceOfKeyword && ident->Variable()->HasFlag(varbinder::VariableFlags::CLASS_OR_INTERFACE |
                                                          varbinder::VariableFlags::TYPE_ALIAS)) {
        checker->LogError(diagnostic::WRONG_LEFT_OF_INSTANCEOF, {}, ident->Start());
    }
    return isFinished;
}

void Checker::ValidateResolvedIdentifier(ir::Identifier *const ident)
{
    varbinder::Variable *const resolved = ident->Variable();
    if (resolved->Declaration()->IsAnnotationDecl() && !ident->IsAnnotationUsage()) {
        LogError(diagnostic::ANNOT_WITHOUT_AT, {}, ident->Start());
    }

    auto *smartType = Analyzer().State().GetSmartCast(resolved);

    auto *const resolvedType = GetApparentType(smartType != nullptr ? smartType : GetTypeOfVariable(resolved));
    bool isValidResolved =
        resolved != nullptr && !resolved->Declaration()->PossibleTDZ() && !IsVariableGetterSetter(resolved) &&
        !(resolvedType->IsMethodType() && !resolved->Declaration()->Node()->IsTSTypeAliasDeclaration());
    switch (ident->Parent()->Type()) {
        case ir::AstNodeType::CALL_EXPRESSION:

            ValidateCallExpressionIdentifier(ident, resolvedType);
            break;
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION:
            ValidateNewClassInstanceIdentifier(this, ident);
            break;
        case ir::AstNodeType::MEMBER_EXPRESSION:
            ValidateMemberIdentifier(this, ident);
            break;
        case ir::AstNodeType::BINARY_EXPRESSION:
            if (ValidateBinaryExpressionIdentifier(this, ident, resolvedType)) {
                return;
            }
            if (isValidResolved) {
                WrongContextErrorClassifyByType(ident);
            }
            break;
        case ir::AstNodeType::UPDATE_EXPRESSION:
        case ir::AstNodeType::UNARY_EXPRESSION:
            if (resolved != nullptr && !resolved->Declaration()->PossibleTDZ()) {
                WrongContextErrorClassifyByType(ident);
            }
            break;
        case ir::AstNodeType::ASSIGNMENT_EXPRESSION:
            ValidateAssignmentIdentifier(this, ident, resolvedType);
            break;
        default:
            if (isValidResolved) {
                WrongContextErrorClassifyByType(ident);
            }
    }
}

void Checker::ValidateUnaryOperatorOperand(varbinder::Variable *variable, ir::Expression *expr)
{
    if (IsVariableGetterSetter(variable) || IsInGeneratedSetterForReadonlyProperty()) {
        return;
    }
    const bool isConstVariable = variable->Declaration()->IsConstDecl();
    const bool isReadonlyVariable =
        variable->Declaration()->IsReadonlyDecl() || variable->HasFlag(varbinder::VariableFlags::READONLY);
    if (isConstVariable || isReadonlyVariable) {
        std::string_view fieldType = isConstVariable ? "constant" : "readonly";
        const bool inCtorOrStaticBlock = Analyzer().HasStatus(CheckerStatus::IN_CONSTRUCTOR | CheckerStatus::IN_STATIC_BLOCK);
        // Definite-assignment / interface-accessor backing fields may be written again in ctor or static block.
        const bool fieldAllowsExtraWriteInCtorOrStatic =
            variable->HasFlag(varbinder::VariableFlags::EXPLICIT_INIT_REQUIRED) ||
            IsVariableGetterSetterClassProperty(variable);
        const bool isRepeatWriteInStaticInitBlock = variable->HasFlag(varbinder::VariableFlags::INIT_IN_STATIC_BLOCK) &&
                                                    variable->HasFlag(varbinder::VariableFlags::INITIALIZED);
        if ((inCtorOrStaticBlock && !fieldAllowsExtraWriteInCtorOrStatic) || isRepeatWriteInStaticInitBlock) {
            std::ignore = TypeError(expr, diagnostic::FIELD_REASSIGNMENT, {fieldType, variable->Name()},
                                    variable->Declaration()->Node()->Start());
            return;
        }
        if (Analyzer().HasStatus(CheckerStatus::IN_CONSTRUCTOR)) {
            if (variable->HasFlag(varbinder::VariableFlags::STATIC) && isReadonlyVariable) {
                std::ignore =
                    TypeError(expr, diagnostic::FIELD_ASSIGN_TO_READONLY, {variable->Name()}, expr->Start());
            }
        } else if (!Analyzer().HasStatus(CheckerStatus::IN_STATIC_BLOCK)) {
            const auto &diagKind =
                isConstVariable ? diagnostic::FIELD_ASSIGN_TO_CONST : diagnostic::FIELD_ASSIGN_TO_READONLY;
            std::ignore = TypeError(expr, diagKind, {variable->Name()}, expr->Start());
        }
        if (variable->HasFlag(varbinder::VariableFlags::INIT_IN_STATIC_BLOCK)) {
            variable->AddFlag(varbinder::VariableFlags::INITIALIZED);
        }
    }
}

bool Checker::IsArrayExprSizeValidForTuple(const ir::ArrayExpression *const arrayExpr, const TupleType *const tuple)
{
    std::size_t size = 0;

    for (ir::Expression *const element : arrayExpr->Elements()) {
        if (element->IsSpreadElement()) {
            const Type *const argType = Analyzer().CheckNode(element->AsSpreadElement()->Argument());
            if (argType->IsTupleType()) {
                size += argType->AsTupleType()->GetTupleSize();
                continue;
            }
            LogError(diagnostic::INVALID_SPREAD_IN_TUPLE, {argType}, element->Start());
        }
        ++size;
    }

    if (size == tuple->GetTupleSize()) {
        return true;
    }

    LogError(diagnostic::TUPLE_WRONG_NUMBER_OF_ELEMS, {size, tuple->GetTupleSize()}, arrayExpr->Start());
    return false;
}
}  // namespace ark::es2panda::checker
