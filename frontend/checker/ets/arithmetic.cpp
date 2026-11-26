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
#include "checker/conditionFacts.h"
#include "checker/literalValue.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typePrinter.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeError.h"
#include "checker/types/typeRelation.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/unaryExpression.h"
#include "lexer/token/token.h"
#include "libarkbase/utils/bit_utils.h"
#include "util/helpers.h"

#include <cstdint>
#include <limits>
#include <optional>

namespace ark::es2panda::checker {

struct BinaryArithmOperands final {
    ir::BinaryExpression *expr;
    checker::Type *typeL;
    checker::Type *typeR;
    checker::Type *reducedL;
    checker::Type *reducedR;
};

// Operands are checked at the entry point; keep source and unboxed types together.
struct BinaryOperatorContext final {
    ir::Expression *left;
    ir::Expression *right;
    ir::Expression *expr;
    lexer::TokenType operationType;
    lexer::SourcePosition pos;
    bool isEqualOp;
    Type *leftType;
    Type *rightType;
    Type *unboxedL;
    Type *unboxedR;
};

enum class NumericOperatorKind { MULTIPLICATIVE, EXPONENTIATION, ADDITIVE, SHIFT, BITWISE };

struct RelationalContext final {
    lexer::TokenType op;
    lexer::SourcePosition pos;
};

static void LogOperatorCannotBeApplied(Checker *checker, lexer::TokenType op, Type *typeL, Type *typeR,
                                       lexer::SourcePosition pos)
{
    checker->LogError(diagnostic::BINOP_INVALID_TYPE, {TokenToString(op), typeL, typeR}, pos);
}

static inline void RepairTypeErrorsInOperands(Checker *checker, Type **left, Type **right)
{
    if (IsTypeError(*left)) {
        *left = checker->WidenStringLiterals(*right);
    }
    if (IsTypeError(*right)) {
        *right = checker->WidenStringLiterals(*left);
    }
}

static inline BinaryArithmOperands RepairTypeErrorsInOperands(Checker *checker, BinaryArithmOperands const &ops)
{
    BinaryArithmOperands res = ops;
    RepairTypeErrorsInOperands(checker, &res.typeL, &res.typeR);
    RepairTypeErrorsInOperands(checker, &res.reducedL, &res.reducedR);
    return res;
}

static inline void RepairTypeErrorWithDefault(Type **type, Type *dflt)
{
    if (IsTypeError(*type)) {
        *type = dflt;
    }
}

static bool IsNegativeBigIntLiteralExpression(const ir::Expression *expr)
{
    if (expr == nullptr || !expr->IsUnaryExpression()) {
        return false;
    }

    auto const *unaryExpr = expr->AsUnaryExpression();
    return unaryExpr->OperatorType() == lexer::TokenType::PUNCTUATOR_MINUS && unaryExpr->Argument()->IsBigIntLiteral();
}

static bool CheckOpArgsTypeEq(Checker *checker, Type *left, Type *right, Type *type)
{
    return ((left != nullptr) && (right != nullptr) && checker->IsTypeIdenticalTo(left, type) &&
            checker->IsTypeIdenticalTo(right, type));
}

static bool FindOpArgsType(Checker *checker, Type *left, Type *right, Type *target)
{
    return (checker->Relation()->IsSubtypeOf(left, target) || checker->Relation()->IsSubtypeOf(right, target));
}

bool Checker::CheckIfNumeric(Type *type)
{
    if (type == nullptr) {
        return false;
    }
    if (type->IsPrimitiveType()) {
        // NOTE(rsipka): Deprecated operations #28006, char should be removed from CONVERTIBLE_TO_NUMERIC flags
        return type->HasTypeFlag(TypeFlag::CONVERTIBLE_TO_NUMERIC) && !type->HasTypeFlag(TypeFlag::CHAR);
    }
    auto *unboxed = MaybeUnboxInRelation(type);
    // NOTE(rsipka): Deprecated operations #28006, char should be removed from CONVERTIBLE_TO_NUMERIC flags
    return (unboxed != nullptr) && unboxed->HasTypeFlag(TypeFlag::CONVERTIBLE_TO_NUMERIC) &&
           !unboxed->HasTypeFlag(TypeFlag::CHAR);
}

bool Checker::CheckIfFloatingPoint(Type *type)
{
    if (type == nullptr) {
        return false;
    }
    auto *unboxed = MaybeUnboxInRelation(type);
    return (unboxed != nullptr) && (unboxed->IsFloatType() || unboxed->IsDoubleType());
}

static Type *EffectivePrimitiveTypeOfNumericOp(Checker *checker, Type *left, Type *right)
{
    if (left->IsDoubleType() || right->IsDoubleType()) {
        return checker->GlobalDoubleType();
    }
    if (left->IsFloatType() || right->IsFloatType()) {
        return checker->GlobalFloatType();
    }
    if (left->IsLongType() || right->IsLongType()) {
        return checker->GlobalLongType();
    }
    // NOTE(dkofanov): Deprecated operations on 'char' #28006
    if (left->IsCharType() && right->IsCharType()) {
        return checker->GlobalCharType();
    }
    return checker->GlobalIntType();  // return int in case of primitive types by default
}

static Type *TryConvertToComparablePrimitiveType(Checker *checker, Type *type)
{
    if (type == nullptr) {
        return nullptr;
    }

    if (type->IsUndefinedType()) {
        return nullptr;
    }

    if (type->IsNumericEnumType()) {
        // Pull out the type argument to BaseEnum
        if (type->AsObjectType()->SuperType() != nullptr &&
            !type->AsObjectType()->SuperType()->TypeArguments().empty()) {
            auto *baseEnumArg = type->AsObjectType()->SuperType()->TypeArguments()[0];
            return checker->MaybeUnboxInRelation(baseEnumArg);
        }
        return checker->GlobalIntType();
    }

    if (type->IsStringEnumType()) {
        return checker->GlobalBuiltinStringType();
    }
    return checker->MaybeUnboxInRelation(type);
}

static Type *EffectiveTypeOfNumericOp(Checker *checker, Type *left, Type *right)
{
    ES2PANDA_ASSERT(checker->CheckIfNumeric(left) && checker->CheckIfNumeric(right));

    auto bothBoxed = left->IsUnboxableObject() && right->IsUnboxableObject();
    if (!bothBoxed) {
        return EffectivePrimitiveTypeOfNumericOp(checker, left, right);
    }

    auto globalTypesHolder = checker->GetGlobalTypesHolder();
    if (FindOpArgsType(checker, left, right, globalTypesHolder->GlobalDoubleBuiltinType())) {
        return globalTypesHolder->GlobalDoubleBuiltinType();
    }
    if (FindOpArgsType(checker, left, right, globalTypesHolder->GlobalFloatBuiltinType())) {
        return globalTypesHolder->GlobalFloatBuiltinType();
    }
    if (FindOpArgsType(checker, left, right, globalTypesHolder->GlobalLongBuiltinType())) {
        return globalTypesHolder->GlobalLongBuiltinType();
    }
    return globalTypesHolder->GlobalIntegerBuiltinType();  // return Int for Byte, Short, Int
}

// NOTE(dkofanov): Deprecated operations on 'char' #28006
static Type *BinaryGetPromotedType(Checker *checker, Type *left, Type *right, bool const promote)
{
    Type *const unboxedL = TryConvertToComparablePrimitiveType(checker, left);
    Type *const unboxedR = TryConvertToComparablePrimitiveType(checker, right);
    if (unboxedL == nullptr || unboxedR == nullptr) {
        return nullptr;
    }

    Type *typeL = left;
    Type *typeR = right;

    bool const bothBoxed = !typeL->IsPrimitiveType() && !typeR->IsPrimitiveType();

    if (!promote) {
        return typeR;
    }

    if (!bothBoxed) {
        if (unboxedL->IsEnumType() || unboxedR->IsEnumType()) {
            return nullptr;
        }
        if (!typeL->IsPrimitiveType()) {
            typeL = checker->MaybeUnboxType(typeL);
        }
        if (!typeR->IsPrimitiveType()) {
            typeR = checker->MaybeUnboxType(typeR);
        }
    }

    if (checker->CheckIfNumeric(typeL) && checker->CheckIfNumeric(typeR)) {
        return EffectiveTypeOfNumericOp(checker, typeL, typeR);
    }
    if (checker->CheckIfNumeric(typeR)) {
        return typeR;
    }

    return typeL;
}

static bool CheckBinaryOperatorForBigInt(Checker *checker, Type *left, Type *right, lexer::TokenType op)
{
    if ((left == nullptr) || (right == nullptr)) {
        return false;
    }

    // Allow operations between BigInt and numeric types - number will be converted to BigInt
    bool leftIsBigInt = left->IsBigIntType();
    bool rightIsBigInt = right->IsBigIntType();
    // Allow if either operand is BigInt.
    // The non-BigInt operand will be converted to BigInt during lowering.
    if ((leftIsBigInt && checker->CheckIfNumeric(right)) || (rightIsBigInt && checker->CheckIfNumeric(left))) {
        switch (op) {
            case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
            case lexer::TokenType::PUNCTUATOR_LESS_THAN:
            case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
            case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
            case lexer::TokenType::PUNCTUATOR_EQUAL:
            case lexer::TokenType::PUNCTUATOR_NOT_EQUAL:
            case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
            case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
                return true;
            default:
                break;
        }
    }

    if (!leftIsBigInt || !rightIsBigInt) {
        return false;
    }

    switch (op) {
        case lexer::TokenType::KEYW_INSTANCEOF:
        case lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT:
            // This is handled in the main CheckBinaryOperator function
            return false;
        default:
            break;
    }

    return true;
}

static bool CheckBinaryPlusMultDivOperandsForUnionType(Checker *checker, const Type *leftType, const Type *rightType,
                                                       const ir::Expression *left, const ir::Expression *right)
{
    std::stringstream ss;
    if (leftType->IsUnionType()) {
        checker->LogError(diagnostic::BINOP_ON_UNION, {leftType}, left->Start());
        return false;
    }
    if (rightType->IsUnionType()) {
        checker->LogError(diagnostic::BINOP_ON_UNION, {rightType}, right->Start());
        return false;
    }
    return true;
}

static bool TypeIsAppropriateForArithmetic(const checker::Type *type, Checker *checker)
{
    return type->HasTypeFlag(TypeFlag::CONVERTIBLE_TO_NUMERIC) ||
           (type->IsObjectType() &&
            checker->Relation()->IsSubtypeOf(type, checker->GetGlobalTypesHolder()->GlobalNumericBuiltinType()));
}

static checker::Type *CheckBinaryOperatorForNumericEnums(Checker *checker, checker::Type *const leftType,
                                                         checker::Type *const rightType)
{
    if (!leftType->IsEnumType() && !rightType->IsEnumType()) {
        return nullptr;
    }
    if (TypeIsAppropriateForArithmetic(leftType, checker) && TypeIsAppropriateForArithmetic(rightType, checker)) {
        Type *leftNumeric;
        if (leftType->IsNumericEnumType()) {
            leftNumeric = checker->MaybeBoxInRelation(TryConvertToComparablePrimitiveType(checker, leftType));
        } else {
            leftNumeric = leftType;
        }

        Type *rightNumeric;
        if (rightType->IsNumericEnumType()) {
            rightNumeric = checker->MaybeBoxInRelation(TryConvertToComparablePrimitiveType(checker, rightType));
        } else {
            rightNumeric = rightType;
        }

        return EffectiveTypeOfNumericOp(checker, leftNumeric, rightNumeric);
    }

    return nullptr;
}

static checker::Type *CheckBinaryBitwiseOperatorForNumericEnums(Checker *checker, checker::Type *const leftType,
                                                                checker::Type *const rightType)
{
    if (!leftType->IsEnumType() && !rightType->IsEnumType()) {
        return nullptr;
    }

    auto checkForEnumType = [=](auto type, bool hasLong) -> bool {
        ObjectFlags floatingPointType = hasLong ? ObjectFlags::BUILTIN_DOUBLE : ObjectFlags::BUILTIN_FLOAT;
        ObjectFlags integralType = hasLong ? ObjectFlags::BUILTIN_LONG : ObjectFlags::BUILTIN_INT;
        return (type->AsNumericEnumType()->CheckBuiltInType(checker, floatingPointType) ||
                type->AsNumericEnumType()->CheckBuiltInType(checker, integralType));
    };

    if (TypeIsAppropriateForArithmetic(leftType, checker) && TypeIsAppropriateForArithmetic(rightType, checker)) {
        if (leftType->IsNumericEnumType() && rightType->IsNumericEnumType()) {
            if (checkForEnumType(leftType, false) || checkForEnumType(rightType, false)) {
                return checker->GlobalIntBuiltinType();
            }
            if (checkForEnumType(leftType, true) || checkForEnumType(rightType, true)) {
                return checker->GlobalLongBuiltinType();
            }
        }
        if (leftType->IsFloatType() || rightType->IsFloatType()) {
            return checker->GlobalIntBuiltinType();
        }
        if (leftType->IsDoubleType() || rightType->IsDoubleType()) {
            return checker->GlobalLongBuiltinType();
        }
        if (leftType->IsLongType() || rightType->IsLongType()) {
            return checker->GlobalLongBuiltinType();
        }
        return checker->GlobalIntBuiltinType();
    }
    return nullptr;
}

static checker::Type *CheckBinaryOperatorPlusForEnums(Checker *checker, checker::Type *const leftType,
                                                      checker::Type *const rightType)
{
    if (auto numericType = CheckBinaryOperatorForNumericEnums(checker, leftType, rightType); numericType != nullptr) {
        return numericType;
    }
    if ((leftType->IsStringEnumType() && (rightType->IsStringType() || rightType->IsStringEnumType())) ||
        (rightType->IsStringEnumType() && (leftType->IsStringType() || leftType->IsStringEnumType()))) {
        return checker->GlobalBuiltinStringType();
    }
    return nullptr;
}

// Shift and bitwise operators share the result conversion, but not their promotion/recovery rules.
static Type *IntegralOperatorResult(Checker *checker, Type *promotedType)
{
    auto const isPrimitive = promotedType->IsPrimitiveType();
    auto *unboxed = checker->MaybeUnboxType(promotedType);
    if (unboxed->IsFloatType() || unboxed->IsIntType()) {
        return isPrimitive ? checker->GlobalIntType() : checker->GlobalIntBuiltinType();
    }
    if (unboxed->IsLongType() || unboxed->IsDoubleType()) {
        return isPrimitive ? checker->GlobalLongType() : checker->GlobalLongBuiltinType();
    }
    if (unboxed->IsByteType() || unboxed->IsShortType()) {
        return promotedType;
    }
    return nullptr;
}

static Type *CheckIntegralOperator(Checker *checker, const BinaryOperatorContext &op, NumericOperatorKind kind,
                                  Type *originalLeftType, Type *originalRightType)
{
    if (op.leftType->IsUnionType() || op.rightType->IsUnionType()) {
        checker->LogError(diagnostic::BINOP_UNION, {}, op.pos);
        return checker->GlobalTypeError();
    }
    if (kind == NumericOperatorKind::BITWISE &&
        CheckOpArgsTypeEq(checker, op.unboxedL, op.unboxedR, checker->GlobalBooleanType())) {
        return checker->GetGlobalTypesHolder()->GlobalBooleanBuiltinType();
    }

    Type *promotedType;
    bool numeric;
    if (kind == NumericOperatorKind::SHIFT) {
        promotedType = checker->GetUnaryOperatorPromotedType(op.leftType, !op.isEqualOp);
        auto *promotedRight = checker->GetUnaryOperatorPromotedType(op.rightType, !op.isEqualOp);
        numeric = promotedType != nullptr && promotedRight != nullptr && checker->CheckIfNumeric(promotedType) &&
                  checker->CheckIfNumeric(promotedRight);
    } else {
        promotedType = BinaryGetPromotedType(checker, op.leftType, op.rightType, !op.isEqualOp);
        numeric = promotedType != nullptr && checker->CheckIfNumeric(op.rightType) &&
                  checker->CheckIfNumeric(op.leftType);
    }
    if (!numeric) {
        if (auto *type = CheckBinaryBitwiseOperatorForNumericEnums(checker, op.leftType, op.rightType);
            type != nullptr) {
            return type;
        }
        checker->LogError(diagnostic::OP_NONNUMERIC, {}, op.pos);
        return checker->GlobalTypeError();
    }
    if (kind == NumericOperatorKind::BITWISE) {
        // These flags belong to the original operands, not error-recovery replacements.
        if (originalLeftType->IsEnumType()) {
            op.left->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
        if (originalRightType->IsEnumType()) {
            op.right->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
    }
    auto *result = IntegralOperatorResult(checker, promotedType);
    if (kind == NumericOperatorKind::SHIFT && result == nullptr) {
        ES2PANDA_UNREACHABLE();
    }
    return result;
}

static Type *CheckNumericOperator(Checker *checker, BinaryOperatorContext op, NumericOperatorKind kind)
{
    auto *originalLeftType = op.leftType;
    auto *originalRightType = op.rightType;
    if (kind == NumericOperatorKind::SHIFT) {
        RepairTypeErrorWithDefault(&op.leftType, checker->GlobalIntBuiltinType());
        RepairTypeErrorWithDefault(&op.rightType, checker->GlobalIntBuiltinType());
        RepairTypeErrorWithDefault(&op.unboxedL, checker->GlobalIntType());
        RepairTypeErrorWithDefault(&op.unboxedR, checker->GlobalIntType());
    } else {
        RepairTypeErrorsInOperands(checker, &op.leftType, &op.rightType);
        RepairTypeErrorsInOperands(checker, &op.unboxedL, &op.unboxedR);
        ERROR_TYPE_CHECK(checker, op.leftType, return checker->GlobalTypeError());
    }
    if (kind == NumericOperatorKind::SHIFT || kind == NumericOperatorKind::BITWISE) {
        return CheckIntegralOperator(checker, op, kind, originalLeftType, originalRightType);
    }
    if (kind == NumericOperatorKind::ADDITIVE) {
        if (op.leftType->IsStringType() || op.rightType->IsStringType()) {
            if (op.operationType == lexer::TokenType::PUNCTUATOR_MINUS ||
                op.operationType == lexer::TokenType::PUNCTUATOR_MINUS_EQUAL) {
                checker->LogError(diagnostic::OP_NONNUMERIC, {}, op.pos);
                return checker->GlobalTypeError();
            }
            return checker->HandleStringConcatenation(op.leftType, op.rightType);
        }
        if (!CheckBinaryPlusMultDivOperandsForUnionType(checker, op.leftType, op.rightType, op.left, op.right)) {
            return checker->GlobalTypeError();
        }
    }
    if (kind == NumericOperatorKind::EXPONENTIATION && IsNegativeBigIntLiteralExpression(op.right)) {
        checker->LogError(diagnostic::EXPONENTIATION_BIGINT_NEGATIVE_EXPONENT, {}, op.right->Start());
        return checker->GlobalTypeError();
    }
    // Multiplication diagnoses unions after promotion; addition diagnoses them before it.
    // Keep that order: relation-based unboxing and promotion can update conversion state.
    auto *promotedType = BinaryGetPromotedType(checker, op.leftType, op.rightType, !op.isEqualOp);
    if (kind == NumericOperatorKind::MULTIPLICATIVE &&
        !CheckBinaryPlusMultDivOperandsForUnionType(checker, op.leftType, op.rightType, op.left, op.right)) {
        return checker->GlobalTypeError();
    }
    bool numeric = promotedType != nullptr;
    if (numeric && kind == NumericOperatorKind::ADDITIVE) {
        numeric = checker->CheckIfNumeric(op.rightType) && checker->CheckIfNumeric(op.leftType);
    } else if (numeric) {
        numeric = checker->CheckIfNumeric(op.leftType) && checker->CheckIfNumeric(op.rightType);
    }
    if (numeric) {
        return kind == NumericOperatorKind::EXPONENTIATION ? checker->GlobalDoubleType() : promotedType;
    }
    switch (kind) {
        case NumericOperatorKind::ADDITIVE:
            if (auto *type = CheckBinaryOperatorPlusForEnums(checker, op.leftType, op.rightType); type != nullptr) {
                return type;
            }
            checker->LogError(diagnostic::BINOP_NONARITHMETIC_TYPE, {}, op.pos);
            break;
        case NumericOperatorKind::MULTIPLICATIVE:
            if (auto *type = CheckBinaryOperatorForNumericEnums(checker, op.leftType, op.rightType); type != nullptr) {
                return type;
            }
            checker->LogError(diagnostic::OP_NONNUMERIC, {}, op.pos);
            break;
        case NumericOperatorKind::EXPONENTIATION:
            if (op.operationType == lexer::TokenType::PUNCTUATOR_EXPONENTIATION) {
                checker->LogError(diagnostic::EXPONENTIATION_TYPE_LIMITATION, {}, op.pos);
            }
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }
    return checker->GlobalTypeError();
}

static checker::Type *CheckBinaryOperatorLogical(Checker *checker, BinaryOperatorContext const &op)
{
    auto *leftType = op.leftType;
    auto *rightType = op.rightType;
    RepairTypeErrorsInOperands(checker, &leftType, &rightType);
    ERROR_TYPE_CHECK(checker, leftType, return checker->GlobalTypeError());
    if (leftType->IsEnumType() || rightType->IsEnumType()) {
        op.left->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        op.right->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
    if (auto value = TryResolveConditionalTestValue(checker, op.left); value.has_value()) {
        bool takeRight = op.operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ? *value : !*value;
        return takeRight ? rightType : leftType;
    }
    // Logical selection preserves values. In particular a Double literal must
    // not acquire the other operand's Int/Long type (or change its truth value).
    return checker->GetNormalizedType(
        CreateUnionType(checker, {checker->MaybeBoxExpression(op.left), checker->MaybeBoxExpression(op.right)}));
}

static bool HasBigIntNonBigIntEqualityPairing(Checker *checker, Type *leftType, Type *rightType)
{
    auto *ul = checker->MaybeUnboxType(checker->GetApparentType(leftType));
    auto *ur = checker->MaybeUnboxType(checker->GetApparentType(rightType));
    if (ul == nullptr || ur == nullptr) {
        return false;
    }
    return ul->IsBigIntType() != ur->IsBigIntType();
}

static Type *GetEqualityOperandType(Checker *checker, BinaryArithmOperands const &ops)
{
    [[maybe_unused]] auto const [expr, typeL, typeR, reducedL, reducedR] = ops;
    ERROR_TYPE_CHECK(checker, typeL, return checker->GlobalTypeError());
    ERROR_TYPE_CHECK(checker, typeR, return checker->GlobalTypeError());

    if (reducedL->IsBooleanType() && reducedR->IsBooleanType()) {
        return reducedL;
    }
    // Equality has no overlap/admission gate. This is a representation hint;
    // unboxing selects numeric or Boolean value comparison only for matching
    // operand families. Other values use the existing reference equality path.
    return checker::CreateUnionType(checker, {checker->MaybeBoxType(typeL), checker->MaybeBoxType(typeR)});
}

// LEGACY ORDERING POLICY, not a comparability/intersection relation. These
// existing operator-admission rules remain separate from equality and casts;
// their enum/primitive policy still needs its own language-level review.
static bool NonNumericTypesAreAppropriateForComparison(Checker *checker, Type *leftType, Type *rightType)
{
    leftType = checker->MaybeUnboxType(leftType);
    rightType = checker->MaybeUnboxType(rightType);
    if (leftType->IsEnumType() && rightType->IsEnumType()) {
        return checker->Relation()->IsIdenticalTo(leftType, rightType);
    }
    if ((leftType->IsStringEnumType() && rightType->IsStringType()) ||
        (leftType->IsStringType() && rightType->IsStringEnumType())) {
        return true;
    }
    if ((leftType->IsPrimitiveType() && rightType->IsNumericEnumType()) ||
        (leftType->IsNumericEnumType() && rightType->IsPrimitiveType())) {
        return true;
    }
    return false;
}

static bool IsEqualityOperator(lexer::TokenType operationType)
{
    return operationType == lexer::TokenType::PUNCTUATOR_EQUAL ||
           operationType == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
           operationType == lexer::TokenType::PUNCTUATOR_STRICT_EQUAL ||
           operationType == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL;
}

static bool HasMismatchedBooleanComparands(Type *promotedType, Type *unboxedL, Type *unboxedR)
{
    return promotedType != nullptr && unboxedL != nullptr && unboxedR != nullptr &&
           unboxedL->IsBooleanType() != unboxedR->IsBooleanType();
}

static bool CheckUnionRelationalError(Checker *checker, Type *leftType, Type *rightType, const RelationalContext &ctx)
{
    if ((leftType->IsUnionType() || rightType->IsUnionType()) && !IsEqualityOperator(ctx.op)) {
        checker->LogError(diagnostic::BINOP_UNION, {}, ctx.pos);
        return true;
    }
    return false;
}

static bool CheckEnumBooleanConflict(Checker *checker, Type *leftType, Type *rightType, const RelationalContext &ctx)
{
    auto *ubL = checker->MaybeUnboxType(leftType);
    auto *ubR = checker->MaybeUnboxType(rightType);
    if ((leftType->IsEnumType() || rightType->IsEnumType()) &&
        ((ubL && ubL->IsBooleanType()) || (ubR && ubR->IsBooleanType()))) {
        if (leftType->IsNumericEnumType()) {
            ubL = leftType->AsEnumType()->Underlying();
            ubR = rightType;
        }
        if (rightType->IsNumericEnumType()) {
            ubR = rightType->AsEnumType()->Underlying();
            ubL = leftType;
        }
        LogOperatorCannotBeApplied(checker, ctx.op, ubL ? ubL : leftType, ubR ? ubR : rightType, ctx.pos);
        return true;
    }
    return false;
}

static bool CharRelationalOperandIsValid(Checker *checker, Type *leftType, Type *rightType)
{
    auto const leftUnboxed = checker->MaybeUnboxType(leftType);
    auto const rightUnboxed = checker->MaybeUnboxType(rightType);
    if (leftUnboxed == nullptr || rightUnboxed == nullptr) {
        return true;
    }
    auto const leftIsChar = leftUnboxed->IsCharType();
    auto const rightIsChar = rightUnboxed->IsCharType();
    if (!leftIsChar && !rightIsChar) {
        return true;
    }
    if (leftIsChar && rightIsChar) {
        return true;
    }
    auto const &otherUnboxed = leftIsChar ? rightUnboxed : leftUnboxed;
    // Check original type to exclude enums — enum is not a "numeric type" per spec
    auto const &otherOriginal = leftIsChar ? rightType : leftType;
    return checker->CheckIfNumeric(otherUnboxed) && !otherOriginal->IsEnumType() && !otherOriginal->IsStringEnumType();
}

static bool CheckCharRelationalError(Checker *checker, Type *leftType, Type *rightType, const RelationalContext &ctx)
{
    if (!CharRelationalOperandIsValid(checker, leftType, rightType)) {
        LogOperatorCannotBeApplied(checker, ctx.op, checker->WidenStringLiterals(leftType),
                                   checker->WidenStringLiterals(rightType), ctx.pos);
        return true;
    }
    return false;
}

// NOTE(dkofanov): Deprecated operations on 'char' #28006
static std::tuple<Type *, Type *> CheckBinaryOperatorLessGreater(Checker *checker, ir::Expression *left,
                                                                 ir::Expression *right, lexer::TokenType operationType,
                                                                 lexer::SourcePosition pos, bool isEqualOp,
                                                                 checker::Type *leftType, checker::Type *rightType,
                                                                 Type *unboxedL, Type *unboxedR)
{
    RepairTypeErrorsInOperands(checker, &leftType, &rightType);
    RepairTypeErrorsInOperands(checker, &unboxedL, &unboxedR);
    ERROR_TYPE_CHECK(checker, leftType,
                     return std::make_tuple(checker->GlobalBooleanBuiltinType(), checker->GlobalTypeError()));

    if (CheckUnionRelationalError(checker, leftType, rightType, {operationType, pos})) {
        return {checker->GlobalBooleanBuiltinType(), leftType};
    }

    auto const promotedType = BinaryGetPromotedType(checker, leftType, rightType, !isEqualOp);

    if (CheckEnumBooleanConflict(checker, leftType, rightType, {operationType, pos})) {
        return {checker->GlobalBooleanBuiltinType(), leftType};
    }

    if (leftType->IsUnionType() || rightType->IsUnionType()) {
        return {
            checker->GlobalBooleanBuiltinType(),
            checker::CreateUnionType(checker, {checker->MaybeBoxExpression(left), checker->MaybeBoxExpression(right)})};
    }

    if (HasMismatchedBooleanComparands(promotedType, unboxedL, unboxedR)) {
        if (HasBigIntNonBigIntEqualityPairing(checker, leftType, rightType)) {
            return {checker->GlobalBooleanBuiltinType(), checker->GlobalBooleanBuiltinType()};
        }
        LogOperatorCannotBeApplied(checker, operationType, leftType, rightType, pos);
    }

    if (CheckCharRelationalError(checker, leftType, rightType, {operationType, pos})) {
        return {checker->GlobalBooleanBuiltinType(), leftType};
    }

    if (promotedType == nullptr) {
        auto *stringType = checker->GlobalBuiltinStringType();
        auto *relation = checker->Relation();
        if (!leftType->IsNeverType() && !rightType->IsNeverType() && relation->IsSubtypeOf(leftType, stringType) &&
            relation->IsSubtypeOf(rightType, stringType)) {
            return {checker->GlobalBooleanBuiltinType(), stringType};
        }
        if (!NonNumericTypesAreAppropriateForComparison(checker, leftType, rightType)) {
            checker->LogError(diagnostic::BINOP_INCOMPARABLE, {}, pos);
        }
        return {checker->GlobalBooleanBuiltinType(), checker->GlobalBooleanBuiltinType()};
    }

    // Enum operands are converted to their values; record the comparison representation now.
    return {checker->GlobalBooleanBuiltinType(),
            promotedType->IsEnumType() ? promotedType->AsEnumType()->Underlying() : promotedType};
}

static std::tuple<Type *, Type *> CheckBinaryOperatorInstanceOf(Checker *checker, const ir::Expression *right,
                                                                Type *leftType, Type *rightType, lexer::SourcePosition)
{
    RepairTypeErrorsInOperands(checker, &leftType, &rightType);
    ERROR_TYPE_CHECK(checker, leftType,
                     return std::make_tuple(checker->GlobalBooleanBuiltinType(), checker->GlobalTypeError()));

    // instanceof promises a predicate for the written type. Unlike an unchecked
    // assertion, it cannot silently test only an erased restriction.
    // A source subtype already establishes every target restriction, including
    // erased generic arguments. Otherwise the runtime check must establish them.
    bool retained =
        checker->Relation()->IsSubtypeOf(leftType, rightType) ||
        checker->Relation()->IsIntersectionSubtypeOf(leftType, EffectiveTypeQuery(checker).GetInstanceofUpperBound(rightType), rightType);
    if (!retained) {
        checker->LogError(diagnostic::ERASED_TYPE_TEST, {rightType}, right->Start());
    }
    checker->Analyzer().RemoveStatus(checker::CheckerStatus::IN_INSTANCEOF_CONTEXT);
    return {checker->GlobalBooleanBuiltinType(), retained ? checker->GlobalObjectType() : leftType};
}

static Type *CheckBinaryOperatorNullishCoalescing(Checker *checker, ir::Expression *left, ir::Expression *right,
                                                  lexer::SourcePosition pos)
{
    auto *leftType = checker->GetNormalizedType(left->TsType());
    if (leftType->IsNeverType())
        return leftType;
    bool const alwaysLeft = checker->Relation()->IsDisjointFromNullish(leftType);
    bool const alwaysRight = checker->Relation()->IsNullishOnly(leftType);
    if (alwaysLeft) {
        checker->LogDiagnostic(diagnostic::NULLISH_COALESCING_ALWAYS_LEFT, pos);
    } else if (alwaysRight) {
        checker->LogDiagnostic(diagnostic::NULLISH_COALESCING_ALWAYS_RIGHT, pos);
    }
    leftType = checker->GetNormalizedType(checker->GetNonNullishType(leftType));
    if (leftType->IsTypeError() && checker->Analyzer().HasStatus(checker::CheckerStatus::IN_TYPE_INFER)) {
        return checker->GlobalTypeError();
    }

    ERROR_TYPE_CHECK(checker, leftType, return checker->GlobalTypeError());

    if (leftType->IsPrimitiveType()) {
        checker->LogError(diagnostic::COALESCE_NOT_REF, {}, pos);
    }

    if (alwaysLeft) {
        return leftType;
    }
    auto *rightType = checker->MaybeBoxType(right->TsType());
    if (alwaysRight) {
        return rightType;
    }
    if (checker->IsTypeIdenticalTo(leftType, rightType)) {
        return leftType;
    }

    return checker->GetNormalizedType(checker::CreateUnionType(checker, {leftType, rightType}));
}

static std::optional<NumericOperatorKind> NumericOperatorKindForToken(lexer::TokenType token)
{
    using Token = lexer::TokenType;
    switch (token) {
        case Token::PUNCTUATOR_MULTIPLY:
        case Token::PUNCTUATOR_MULTIPLY_EQUAL:
        case Token::PUNCTUATOR_DIVIDE:
        case Token::PUNCTUATOR_DIVIDE_EQUAL:
        case Token::PUNCTUATOR_MOD:
        case Token::PUNCTUATOR_MOD_EQUAL:
            return NumericOperatorKind::MULTIPLICATIVE;
        case Token::PUNCTUATOR_EXPONENTIATION:
        case Token::PUNCTUATOR_EXPONENTIATION_EQUAL:
            return NumericOperatorKind::EXPONENTIATION;
        case Token::PUNCTUATOR_MINUS:
        case Token::PUNCTUATOR_MINUS_EQUAL:
        case Token::PUNCTUATOR_PLUS:
        case Token::PUNCTUATOR_PLUS_EQUAL:
            return NumericOperatorKind::ADDITIVE;
        case Token::PUNCTUATOR_LEFT_SHIFT:
        case Token::PUNCTUATOR_LEFT_SHIFT_EQUAL:
        case Token::PUNCTUATOR_RIGHT_SHIFT:
        case Token::PUNCTUATOR_RIGHT_SHIFT_EQUAL:
        case Token::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT:
        case Token::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT_EQUAL:
            return NumericOperatorKind::SHIFT;
        case Token::PUNCTUATOR_BITWISE_OR:
        case Token::PUNCTUATOR_BITWISE_OR_EQUAL:
        case Token::PUNCTUATOR_BITWISE_AND:
        case Token::PUNCTUATOR_BITWISE_AND_EQUAL:
        case Token::PUNCTUATOR_BITWISE_XOR:
        case Token::PUNCTUATOR_BITWISE_XOR_EQUAL:
            return NumericOperatorKind::BITWISE;
        default:
            return std::nullopt;  // Logical, comparison, instanceof and nullish use their existing paths.
    }
}

// CC-OFFNXT(G.FUN.01, huge_method) solid logic
static std::tuple<Type *, Type *> CheckBinaryOperatorHelper(Checker *checker,
                                                            const BinaryOperatorContext &op)
{
    ir::Expression *left = op.left;
    ir::Expression *right = op.right;
    lexer::SourcePosition pos = op.pos;
    checker::Type *const leftType = op.leftType;
    checker::Type *const rightType = op.rightType;
    checker::Type *tsType {};

    // Both operands were already checked in evaluation order. Reading their
    // completed types must not replay operand completion or flow transfers.
    BinaryArithmOperands ops {op.expr->AsBinaryExpression(), op.leftType, op.rightType,
                              checker->MaybeUnboxType(op.leftType), checker->MaybeUnboxType(op.rightType)};
    BinaryArithmOperands opsRepaired = RepairTypeErrorsInOperands(checker, ops);

    switch (op.operationType) {
        case lexer::TokenType::PUNCTUATOR_LOGICAL_AND:
        case lexer::TokenType::PUNCTUATOR_LOGICAL_OR: {
            tsType = CheckBinaryOperatorLogical(checker, op);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_EQUAL: {
            return {checker->GlobalBooleanBuiltinType(), GetEqualityOperandType(checker, opsRepaired)};
        }
        case lexer::TokenType::PUNCTUATOR_LESS_THAN:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL: {
            return CheckBinaryOperatorLessGreater(checker, left, right, op.operationType, pos, op.isEqualOp, leftType,
                                                  rightType, op.unboxedL, op.unboxedR);
        }
        case lexer::TokenType::KEYW_INSTANCEOF: {
            return CheckBinaryOperatorInstanceOf(checker, right, leftType, rightType, pos);
        }
        case lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING: {
            tsType = CheckBinaryOperatorNullishCoalescing(checker, left, right, pos);
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
            break;
        }
    }

    return {tsType, tsType};
}

static void TryAddValueOfFlagToStringEnumOperand(ir::Expression *op, const ir::Expression *otherOp)
{
    auto type = op->TsType();
    auto otherType = otherOp->TsType();
    if (type->IsStringEnumType() && (otherType->IsStringType() || otherType->IsStringEnumType())) {
        op->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
}

static void TryAddValueOfFlagToNumericEnumOperand(ir::Expression *op, const ir::Expression *otherOp)
{
    auto type = op->TsType();
    auto otherType = otherOp->TsType();
    if (type->IsNumericEnumType() && ((otherType->IsObjectType() && otherType->AsObjectType()->IsBoxedPrimitive()) ||
                                      otherType->IsNumericEnumType())) {
        op->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
}

static void CheckEnumInOperatorContext(ir::Expression *expression, lexer::TokenType opType, ir::Expression *left,
                                       ir::Expression *right, Checker *checker)
{
    auto [lType, rType] = std::tuple {left->TsType(), right->TsType()};

    switch (opType) {
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL: {
            if (lType->IsEnumType() && rType->IsEnumType() && !checker->Relation()->IsIdenticalTo(lType, rType)) {
                checker->LogError(diagnostic::BINOP_INCOMPARABLE, {}, expression->Start());
                return;
            }
            [[fallthrough]];
        }
        case lexer::TokenType::PUNCTUATOR_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL: {
            if (lType->IsEnumType() && rType->IsEnumType() && !checker->Relation()->IsIdenticalTo(lType, rType) &&
                !(lType->IsStringEnumType() && rType->IsStringEnumType())) {
                checker->LogDiagnostic(diagnostic::DIFFERENT_ENUM_EQUALITY, {}, expression->Start());
            }
            // Reference equality retains the identity fast path for the same
            // enum value, then compares payloads for distinct enum objects.
            // Converting string enums here would bypass that shared operation.
            if (IsEqualityOperator(opType) && (lType->IsStringEnumType() || rType->IsStringEnumType())) {
                break;
            }
            [[fallthrough]];
        }
        case lexer::TokenType::PUNCTUATOR_PLUS: {
            TryAddValueOfFlagToStringEnumOperand(left, right);
            TryAddValueOfFlagToStringEnumOperand(right, left);
            [[fallthrough]];
        }
        case lexer::TokenType::PUNCTUATOR_MULTIPLY:
        case lexer::TokenType::PUNCTUATOR_DIVIDE:
        case lexer::TokenType::PUNCTUATOR_MOD:
        case lexer::TokenType::PUNCTUATOR_MINUS:
        case lexer::TokenType::PUNCTUATOR_LEFT_SHIFT:
        case lexer::TokenType::PUNCTUATOR_RIGHT_SHIFT:
        case lexer::TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT:
        case lexer::TokenType::PUNCTUATOR_BITWISE_AND:
        case lexer::TokenType::PUNCTUATOR_BITWISE_OR:
        case lexer::TokenType::PUNCTUATOR_BITWISE_XOR:
        case lexer::TokenType::PUNCTUATOR_LOGICAL_AND:
        case lexer::TokenType::PUNCTUATOR_LOGICAL_OR: {
            TryAddValueOfFlagToNumericEnumOperand(left, right);
            TryAddValueOfFlagToNumericEnumOperand(right, left);
            break;
        }
        default:
            // NOTE(dkofanov): What about the '+=' operation?
            break;
    }
}

static std::tuple<Type *, Type *> CheckArithmeticOperations(Checker *checker, BinaryOperatorContext op)
{
    if (op.leftType->IsUnionType()) {
        op.leftType = checker->WidenStringLiterals(op.leftType);
    }
    if (op.rightType->IsUnionType()) {
        op.rightType = checker->WidenStringLiterals(op.rightType);
    }
    CheckEnumInOperatorContext(op.expr, op.operationType, op.left, op.right, checker);

    if (auto kind = NumericOperatorKindForToken(op.operationType); kind.has_value()) {
        auto *type = CheckNumericOperator(checker, op, *kind);
        if (type == nullptr) {
            return {op.leftType, op.rightType};
        }
        if (type->IsPrimitiveType()) {
            type = checker->MaybeBoxType(type);
        }
        return {type, type};
    }
    return CheckBinaryOperatorHelper(checker, op);
}

static std::tuple<Type *, Type *> ResolveCheckBinaryOperatorForBigInt(Checker *checker, Type *leftType, Type *rightType,
                                                                      lexer::TokenType operationType,
                                                                      lexer::SourcePosition)
{
    switch (operationType) {
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
            return {checker->GlobalBooleanBuiltinType(), checker->GlobalBigIntType()};
        case lexer::TokenType::PUNCTUATOR_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
            return {checker->GlobalBooleanBuiltinType(), checker->GlobalBooleanBuiltinType()};
        default:
            return {leftType, rightType};
    }
}

static bool CanContextualizeIntegerLiteral(Checker *checker, Type const *target, lexer::Number const &number)
{
    if (!target->IsBuiltinNumeric()) {
        return false;
    }
    auto *unboxed = checker->MaybeUnboxType(target);
    if (!unboxed->IsFloatType() && !unboxed->IsDoubleType()) {
        return true;  // The literal checker validates the integral range.
    }
    auto value = number.GetValue<int64_t>();
    auto magnitude = value < 0 ? uint64_t {0} - static_cast<uint64_t>(value) : static_cast<uint64_t>(value);
    auto precision = unboxed->IsFloatType() ? std::numeric_limits<float>::digits : std::numeric_limits<double>::digits;
    // A floating-point value can represent this integer exactly if the bits
    // from its highest to its lowest set bit fit in the significand.
    return magnitude == 0 || MinimumBitsToStore(magnitude >> Ctz(magnitude)) <= static_cast<size_t>(precision);
}

std::tuple<Type *, Type *> Checker::CheckBinaryOperator(ir::Expression *left, ir::Expression *right,
                                                        ir::Expression *expr, lexer::TokenType operationType,
                                                        lexer::SourcePosition pos, bool forcePromotion)
{
    checker::Type *leftType = Analyzer().CheckNode(left);

    if (leftType == nullptr) {
        LogError(diagnostic::BINOP_UNEXPECTED_ERROR, {}, left->Start());
        auto rightType = Analyzer().CheckNode(right);
        return {rightType, rightType};
    }

    if (operationType == lexer::TokenType::KEYW_INSTANCEOF) {
        Analyzer().AddStatus(checker::CheckerStatus::IN_INSTANCEOF_CONTEXT);
    }

    bool const shortCircuit = operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ||
                              operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_OR ||
                              operationType == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING;
    if (shortCircuit && operationType != lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
        RecordConditionValue(this, left);
    }
    auto &state = Analyzer().State();
    auto entry = shortCircuit ? state.SaveFlowFacts() : FlowFacts {};
    auto leftCompletion = shortCircuit ? state.TakeCompletion() : CheckerStatus::NO_OPTS;
    std::optional<bool> takeRight;
    auto refine = [&](bool evaluatedRight, bool diagnostic = false) {
        bool const trueEdge = operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_AND;
        if (diagnostic) {
            ApplyDiagnosticConditionRefinements(this, left, trueEdge == evaluatedRight);
        }
        if (operationType == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
            auto *variable = left->IsIdentifier() ? left->AsIdentifier()->Variable() : nullptr;
            // A named method's binding describes a declaration, while evaluating
            // its reference produces an arrow value. Neither that descriptor nor
            // an extension lookup descriptor is a refinable source-value binding.
            if (variable != nullptr && variable->TsType() != nullptr && !leftType->IsTypeError() &&
                !variable->TsType()->IsMethodType() && !variable->TsType()->IsExtensionFuncHelperType()) {
                auto *source = diagnostic ? variable->TsType() : leftType;
                auto *partition = evaluatedRight ? CreateIntersectionType(this, {source, GlobalUnionUndefinedNull()})
                                                 : GetNonNullishType(source);
                ApplySmartCast(variable, GetNormalizedType(partition));
            }
        } else if (!diagnostic) {
            ApplyConditionRefinements(this, left, trueEdge == evaluatedRight);
        }
    };
    FlowFacts skippedState;
    if (shortCircuit) {
        if (operationType == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
            if (Relation()->IsDisjointFromNullish(leftType)) {
                takeRight = false;
            } else if (Relation()->IsNullishOnly(leftType)) {
                takeRight = true;
            }
        } else {
            if (auto value = TryResolveConditionalTestValue(this, left); value.has_value()) {
                takeRight = operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_AND ? *value : !*value;
            }
        }
        refine(false);
        skippedState = state.SaveFlowFacts();
        state.RestoreFlowFacts(entry);
        refine(true, takeRight == false || leftCompletion != CheckerStatus::NO_OPTS);
    }
    // Contextualize a fresh integer literal through the ordinary literal checker.
    // Bounds of T are read covers, not literal write targets. Fractional/suffixed
    // literals keep their own type; range failure falls back to the literal type.
    if (shortCircuit && right->IsNumberLiteral() && right->TsType() == nullptr &&
        !right->AsNumberLiteral()->Number().ConversionError() && right->AsNumberLiteral()->Number().IsInteger()) {
        auto *preferred = operationType == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING
                              ? GetNormalizedType(GetNonNullishType(leftType))
                              : leftType;
            if (CanContextualizeIntegerLiteral(this, preferred, right->AsNumberLiteral()->Number())) {
            right->SetPreferredType(preferred);
        }
    }
    if (shortCircuit && (takeRight == false || leftCompletion != CheckerStatus::NO_OPTS)) {
        // The skipped operand has no produced value. Complete its source checks
        // later, without giving this expression a provisional RHS type or
        // borrowing an active recursive declaration's return convention.
        Analyzer().CheckUnreachable(right);
        if (leftCompletion != CheckerStatus::NO_OPTS) {
            state.RestoreFlowFacts(entry);
            Analyzer().AddStatus(leftCompletion);
            return {leftType, leftType};
        }
        state.RestoreFlowFacts(skippedState);
        if (operationType == lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING) {
            auto *type = CheckBinaryOperatorNullishCoalescing(this, left, right, pos);
            return {type, type};
        }
        if (leftType->IsEnumType()) {
            left->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
        return {leftType, leftType};
    }
    checker::Type *rightType = Analyzer().CheckNode(right);
    if (shortCircuit) {
        auto rightCompletion = state.TakeCompletion();
        if (!takeRight.has_value() && rightCompletion != CheckerStatus::NO_OPTS) {
            state.RestoreFlowFacts(skippedState);
        } else if (!takeRight.has_value()) {
            state.JoinFlowFacts(skippedState);
        } else if (rightCompletion != CheckerStatus::NO_OPTS) {
            Analyzer().AddStatus(rightCompletion);
        }
    }

    if (right->IsTypeNode()) {
        rightType = checker::TypeResolver(this).Resolve(right->AsTypeNode());
    }

    if (operationType == lexer::TokenType::KEYW_INSTANCEOF) {
        Analyzer().RemoveStatus(checker::CheckerStatus::IN_INSTANCEOF_CONTEXT);
    }

    if (rightType == nullptr) {
        LogError(diagnostic::BINOP_UNEXPECTED_ERROR, {}, pos);
        return {leftType, leftType};
    }

    const bool isLogicalExtendedOperator = (operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_AND) ||
                                           (operationType == lexer::TokenType::PUNCTUATOR_LOGICAL_OR);
    Type *unboxedL =
        isLogicalExtendedOperator ? MaybeUnboxConditionalInRelation(leftType) : MaybeUnboxInRelation(leftType);
    Type *unboxedR =
        isLogicalExtendedOperator ? MaybeUnboxConditionalInRelation(rightType) : MaybeUnboxInRelation(rightType);

    ES2PANDA_ASSERT(operationType != lexer::TokenType::PUNCTUATOR_SUBSTITUTION);
    bool isEqualOp = lexer::Token::IsBinaryLvalueToken(operationType) && !forcePromotion;

    if ((operationType == lexer::TokenType::PUNCTUATOR_EXPONENTIATION ||
         operationType == lexer::TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL) &&
        IsNegativeBigIntLiteralExpression(right)) {
        LogError(diagnostic::EXPONENTIATION_BIGINT_NEGATIVE_EXPONENT, {}, right->Start());
        return {GlobalTypeError(), GlobalTypeError()};
    }

    if (leftType->IsBigIntType() && rightType->IsBigIntType() && operationType == lexer::TokenType::PUNCTUATOR_DIVIDE &&
        right->IsBigIntLiteral() && IsBigIntZeroLiteral(right)) {
        LogError(diagnostic::BIGINT_DIVISION_BY_ZERO, {}, right->Start());
        return {GlobalTypeError(), GlobalTypeError()};
    }

    if (CheckBinaryOperatorForBigInt(this, leftType, rightType, operationType)) {
        return ResolveCheckBinaryOperatorForBigInt(this, leftType, rightType, operationType, pos);
    }

    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    return CheckArithmeticOperations(this, {left, right, expr, operationType, pos, isEqualOp,
                                            leftType, rightType, unboxedL, unboxedR});
}

}  // namespace ark::es2panda::checker
