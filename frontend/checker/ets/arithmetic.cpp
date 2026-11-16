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
#include "checker/typeResolver.h"
#include "ir/expressions/unaryExpression.h"
#include "util/helpers.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "arithmetic.h"

#include <algorithm>
#include <optional>
#include <string>

#include "checker/semanticAnalyzerHelpers.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeError.h"
#include "ir/ets/unionType.h"
#include "lexer/token/token.h"
#include "compiler/lowering/util.h"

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

enum class BinaryExpressionValidity {
    NO_ERR = 0U,
    LHS_ERR = 1U << 0U,
    RHS_ERR = 1U << 1U,
    EITHER_ERR = 1U << 2U,
    // NOLINTNEXTLINE(hicpp-signed-bitwise)
    BOTH_ERR = LHS_ERR | RHS_ERR,
};

static BinaryArithmOperands GetBinaryOperands(Checker *checker, ir::BinaryExpression *expr)
{
    auto typeL = checker->Analyzer().CheckNode(expr->Left());
    auto typeR = checker->Analyzer().CheckNode(expr->Right());
    auto unboxedL = checker->MaybeUnboxType(typeL);
    auto unboxedR = checker->MaybeUnboxType(typeR);
    return {expr, typeL, typeR, unboxedL, unboxedR};
}

static void LogOperatorCannotBeApplied(Checker *checker, lexer::TokenType op, Type *typeL, Type *typeR,
                                       lexer::SourcePosition pos)
{
    checker->LogError(diagnostic::BINOP_INVALID_TYPE, {TokenToString(op), typeL, typeR}, pos);
}

static void LogOperatorCannotBeApplied(Checker *checker, BinaryArithmOperands const &ops)
{
    LogOperatorCannotBeApplied(checker, ops.expr->OperatorType(), ops.typeL, ops.typeR, ops.expr->Start());
}

static inline void RepairTypeErrorsInOperands(Checker *checker, Type **left, Type **right)
{
    if (IsTypeError(*left)) {
        *left = checker->GetNonConstantType(*right);
    }
    if (IsTypeError(*right)) {
        *right = checker->GetNonConstantType(*left);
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
    return (checker->Relation()->IsSupertypeOf(target, left) || checker->Relation()->IsSupertypeOf(target, right));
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
        return checker->GlobalStringLiteralType();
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

bool Checker::CheckBinaryOperatorForBigInt(Type *left, Type *right, lexer::TokenType op)
{
    if ((left == nullptr) || (right == nullptr)) {
        return false;
    }

    // Allow operations between BigInt and numeric types - number will be converted to BigInt
    bool leftIsBigInt = left->IsBigIntType();
    bool rightIsBigInt = right->IsBigIntType();
    // Allow if either operand is BigInt.
    // The non-BigInt operand will be converted to BigInt during lowering.
    if ((leftIsBigInt && CheckIfNumeric(right)) || (rightIsBigInt && CheckIfNumeric(left))) {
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

bool Checker::CheckBinaryPlusMultDivOperandsForUnionType(const Type *leftType, const Type *rightType,
                                                         const ir::Expression *left, const ir::Expression *right)
{
    std::stringstream ss;
    if (leftType->IsUnionType()) {
        LogError(diagnostic::BINOP_ON_UNION, {leftType}, left->Start());
        return false;
    }
    if (rightType->IsUnionType()) {
        LogError(diagnostic::BINOP_ON_UNION, {rightType}, right->Start());
        return false;
    }
    return true;
}

static bool TypeIsAppropriateForArithmetic(const checker::Type *type, Checker *checker)
{
    return type->HasTypeFlag(TypeFlag::CONVERTIBLE_TO_NUMERIC) ||
           (type->IsObjectType() &&
            checker->Relation()->IsSupertypeOf(checker->GetGlobalTypesHolder()->GlobalNumericBuiltinType(), type));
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

checker::Type *Checker::CheckBinaryBitwiseOperatorForNumericEnums(checker::Type *const leftType,
                                                                  checker::Type *const rightType)
{
    if (!leftType->IsEnumType() && !rightType->IsEnumType()) {
        return nullptr;
    }

    auto checkForEnumType = [=](auto type, bool hasLong) -> bool {
        ObjectFlags floatingPointType = hasLong ? ObjectFlags::BUILTIN_DOUBLE : ObjectFlags::BUILTIN_FLOAT;
        ObjectFlags integralType = hasLong ? ObjectFlags::BUILTIN_LONG : ObjectFlags::BUILTIN_INT;
        return (type->AsNumericEnumType()->CheckBuiltInType(this, floatingPointType) ||
                type->AsNumericEnumType()->CheckBuiltInType(this, integralType));
    };

    if (TypeIsAppropriateForArithmetic(leftType, this) && TypeIsAppropriateForArithmetic(rightType, this)) {
        if (leftType->IsNumericEnumType() && rightType->IsNumericEnumType()) {
            if (checkForEnumType(leftType, false) || checkForEnumType(rightType, false)) {
                return GlobalIntBuiltinType();
            }
            if (checkForEnumType(leftType, true) || checkForEnumType(rightType, true)) {
                return GlobalLongBuiltinType();
            }
        }
        if (leftType->IsFloatType() || rightType->IsFloatType()) {
            return GlobalIntBuiltinType();
        }
        if (leftType->IsDoubleType() || rightType->IsDoubleType()) {
            return GlobalLongBuiltinType();
        }
        if (leftType->IsLongType() || rightType->IsLongType()) {
            return GlobalLongBuiltinType();
        }
        return GlobalIntBuiltinType();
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
        return checker->GlobalStringLiteralType();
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
        if (auto *type = checker->CheckBinaryBitwiseOperatorForNumericEnums(op.leftType, op.rightType); type != nullptr) {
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
        if (!checker->CheckBinaryPlusMultDivOperandsForUnionType(op.leftType, op.rightType, op.left, op.right)) {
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
        !checker->CheckBinaryPlusMultDivOperandsForUnionType(op.leftType, op.rightType, op.left, op.right)) {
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

checker::Type *Checker::CheckBinaryOperatorLogical(ir::Expression *left, ir::Expression *right, checker::Type *leftType,
                                                   checker::Type *rightType, Type *unboxedL, Type *unboxedR)
{
    RepairTypeErrorsInOperands(this, &leftType, &rightType);
    RepairTypeErrorsInOperands(this, &unboxedL, &unboxedR);
    ERROR_TYPE_CHECK(this, leftType, return GlobalTypeError());

    // Don't do any boxing for primitive type when another operand is Enum. Enum will become primitive type later.
    if (leftType->IsEnumType() || rightType->IsEnumType()) {
        left->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        right->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        return checker::CreateUnionType(this, {MaybeBoxExpression(left), MaybeBoxExpression(right)});
    }

    if (right->IsNumberLiteral() && !left->IsNumberLiteral() && leftType->IsBuiltinNumeric()) {
        return leftType;
    }
    if (left->IsNumberLiteral() && !right->IsNumberLiteral() && rightType->IsBuiltinNumeric()) {
        return rightType;
    }

    if (IsTypeIdenticalTo(leftType, rightType)) {
        return GetNonConstantType(leftType);
    }

    return checker::CreateUnionType(this, {MaybeBoxExpression(left), MaybeBoxExpression(right)});
}

static bool ContainsNumbers(Checker *checker, Type *tp)
{
    auto isSubtypeOfNumeric = [checker](Type *tp2) {
        return checker->Relation()->IsSupertypeOf(checker->GetGlobalTypesHolder()->GlobalNumericBuiltinType(), tp2);
    };
    if (isSubtypeOfNumeric(tp)) {
        return true;
    }
    if (tp->IsUnionType()) {
        for (auto *constituent : tp->AsUnionType()->ConstituentTypes()) {
            if (isSubtypeOfNumeric(constituent)) {
                return true;
            }
        }
    }

    return false;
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

// CC-OFFNXT(huge_cyclomatic_complexity, huge_cca_cyclomatic_complexity[C++]) solid logic
// NOTE: code inside this function follows the broken logic
bool Checker::CheckValidEqualReferenceType(checker::Type *const leftType, checker::Type *const rightType)
{
    auto isRelaxedType {[&](checker::Type *const type) -> bool {
        return (type->IsObjectType() && type->AsObjectType()->IsGlobalObjectType()) || type->IsAnyType() ||
               type->IsNullType() || type->IsUndefinedType();
    }};

    // Equality expression is always allowed for *magic types*
    if (isRelaxedType(leftType) || isRelaxedType(rightType)) {
        return true;
    }

    if (HasBigIntNonBigIntEqualityPairing(this, leftType, rightType)) {
        return true;
    }

    // Any two types that can be numeric are comparable
    if (ContainsNumbers(this, leftType) && ContainsNumbers(this, rightType)) {
        return true;
    }

    // Boolean and any type that can be numeric or char are not comparable
    if ((FindOpArgsType(this, leftType, rightType, GetGlobalTypesHolder()->GlobalNumericBuiltinType()) ||
         FindOpArgsType(this, leftType, rightType, GetGlobalTypesHolder()->GlobalCharBuiltinType())) &&
        FindOpArgsType(this, leftType, rightType, GetGlobalTypesHolder()->GlobalBooleanBuiltinType())) {
        return false;
    }

    // NOTE (mxlgv): Skip for unions. Required implementation of the specification section:
    // 7.25.6 Reference Equality Based on Actual Type (Union Equality Operators)
    if (leftType->IsUnionType()) {
        return leftType->AsUnionType()->IsOverlapWith(Relation(), rightType);
    }
    if (rightType->IsUnionType()) {
        return rightType->AsUnionType()->IsOverlapWith(Relation(), leftType);
    }

    // NOTE (mxlgv): Skip for generic. Required implementation of the specification section:
    // 7.25.6 Reference Equality Based on Actual Type (Type Parameter Equality Operators)
    if (leftType->HasTypeFlag(TypeFlag::GENERIC) || rightType->HasTypeFlag(TypeFlag::GENERIC)) {
        return true;
    }

    // Equality expression can only be applied to String and String, and BigInt and BigInt
    if (leftType->IsStringType() || rightType->IsStringType() || leftType->IsBigIntType() ||
        rightType->IsBigIntType()) {
        auto *const nonConstLhs = GetNonConstantType(leftType);
        auto *const nonConstRhs = GetNonConstantType(rightType);
        if (!Relation()->IsIdenticalTo(nonConstLhs, nonConstRhs) &&
            !Relation()->IsIdenticalTo(nonConstRhs, nonConstLhs)) {
            return false;
        }
    }

    if (FindOpArgsType(this, leftType, rightType, GetGlobalTypesHolder()->GlobalNumericBuiltinType()) &&
        (leftType->IsEnumType() || rightType->IsEnumType())) {
        return true;
    }

    // 7.24.5 Enumeration Relational Operators
    return leftType->IsEnumType() == rightType->IsEnumType();
}

std::tuple<Type *, Type *> Checker::CheckBinaryOperatorStrictEqual(ir::Expression *left, lexer::TokenType operationType,
                                                                   lexer::SourcePosition pos, checker::Type *leftType,
                                                                   checker::Type *rightType)
{
    RepairTypeErrorsInOperands(this, &leftType, &rightType);
    // We still know that operation result should be boolean, so recover.
    ERROR_TYPE_CHECK(this, leftType, return std::make_tuple(GlobalBooleanBuiltinType(), GlobalObjectType()));

    if (!IsReferenceType(leftType) || !IsReferenceType(rightType)) {
        LogError(diagnostic::BINOP_NOT_REFERENCE, {}, pos);
        return {GlobalBooleanType(), GlobalObjectType()};
    }

    Relation()->SetNode(left);

    if (!CheckValidEqualReferenceType(leftType, rightType)) {
        LogOperatorCannotBeApplied(this, operationType, leftType, rightType, pos);
    } else if (!Relation()->IsCastableTo(leftType, rightType) && !Relation()->IsCastableTo(rightType, leftType)) {
        LogOperatorCannotBeApplied(this, operationType, leftType, rightType, pos);
    }

    return {GlobalBooleanType(), GlobalObjectType()};
}

static Type *HandelReferenceBinaryEquality(Checker *checker, BinaryArithmOperands const &ops)
{
    [[maybe_unused]] auto const [expr, typeL, typeR, reducedL, reducedR] = ops;
    if ((typeR->IsNullType() && typeL->IsPrimitiveType()) || (typeL->IsNullType() && typeR->IsPrimitiveType())) {
        return checker::CreateUnionType(checker, {typeL, typeR});
    }

    if (typeL->IsReferenceType() && typeR->IsReferenceType()) {
        checker->Relation()->SetNode(expr->Left());
        if (!checker->CheckValidEqualReferenceType(typeL, typeR)) {
            LogOperatorCannotBeApplied(checker, ops);
            return typeL;
        }
        return checker::CreateUnionType(checker, {typeL, typeR});
    }

    if ((reducedL->IsReferenceType() || reducedR->IsReferenceType()) &&
        !(typeL->IsNullType() || typeL->IsUndefinedType()) && !(typeR->IsNullType() || typeR->IsUndefinedType())) {
        auto *const boxedL = checker->MaybeBoxType(typeL);
        auto *const boxedR = checker->MaybeBoxType(typeR);
        checker->Relation()->SetNode(expr->Left());
        if (!checker->CheckValidEqualReferenceType(boxedL, boxedR) ||
            (!checker->Relation()->IsCastableTo(boxedL, boxedR) &&
             !checker->Relation()->IsCastableTo(boxedR, boxedL))) {
            LogOperatorCannotBeApplied(checker, ops);
            return typeL;
        }

        return checker::CreateUnionType(
            checker, {checker->MaybeBoxExpression(expr->Left()), checker->MaybeBoxExpression(expr->Right())});
    }

    return nullptr;
}

static bool IsStaticallyDistinctReference(const ir::Expression *left, const ir::Expression *right)
{
    if (left->IsNewClassInstanceExpression() && right->IsNewClassInstanceExpression()) {
        return true;
    }

    auto isScriptFunctionReference = [](const ir::Expression *expr) {
        if (!expr->IsIdentifier()) {
            return false;
        }

        auto *var = expr->Variable();
        if (var == nullptr || var->Declaration() == nullptr) {
            return false;
        }

        return var->Declaration()->IsFunctionDecl();
    };
    if (isScriptFunctionReference(left) && isScriptFunctionReference(right) && left->Variable() != right->Variable()) {
        return true;
    }

    return false;
}

static std::optional<bool> ShouldReturnPredefinedEqualityExpressionResult(Checker *checker, const ir::Expression *left,
                                                                          const ir::Expression *right,
                                                                          checker::Type *leftType,
                                                                          checker::Type *rightType)
{
    if (IsStaticallyDistinctReference(left, right)) {
        return false;
    }

    if ((leftType->DefinitelyNullish() && !rightType->PossiblyNullish()) ||
        (rightType->DefinitelyNullish() && !leftType->PossiblyNullish())) {
        return false;
    }

    if (leftType->DefinitelyNullish() && rightType->DefinitelyNullish()) {
        return true;
    }

    if (leftType->IsObjectType() && rightType->IsObjectType() &&
        !checker->Relation()->IsCastableTo(leftType, rightType) &&
        !checker->Relation()->IsCastableTo(rightType, leftType)) {
        return false;
    }

    return std::nullopt;
}

static std::optional<bool> EvaluateEqualityExpressionResult(Checker *checker, ir::Expression *left,
                                                            ir::Expression *right, checker::Type *leftType,
                                                            checker::Type *rightType)
{
    if (IsTypeError(leftType) || IsTypeError(rightType)) {
        return std::nullopt;
    }

    if (HasBigIntNonBigIntEqualityPairing(checker, leftType, rightType)) {
        return false;
    }

    leftType = checker->MaybeUnboxType(checker->GetApparentType(leftType));
    rightType = checker->MaybeUnboxType(checker->GetApparentType(rightType));
    if (leftType->IsEnumType() && rightType->IsEnumType() && !checker->Relation()->IsIdenticalTo(leftType, rightType)) {
        return std::nullopt;
    }

    if (leftType->IsConstantType() && rightType->IsConstantType()) {
        return checker->Relation()->IsIdenticalTo(leftType, rightType);
    }

    return ShouldReturnPredefinedEqualityExpressionResult(checker, left, right, leftType, rightType);
}

static void MaybeLogCompileTimeEqualityWarning(Checker *checker, const BinaryArithmOperands &ops,
                                               lexer::TokenType operationType, const lexer::SourcePosition &pos)
{
    ir::Expression *left = ops.expr->Left();
    ir::Expression *right = ops.expr->Right();
    auto result = EvaluateEqualityExpressionResult(checker, left, right, ops.typeL, ops.typeR);
    if (!result.has_value()) {
        return;
    }

    auto value = *result;
    if (operationType == lexer::TokenType::PUNCTUATOR_NOT_EQUAL ||
        operationType == lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL) {
        value = !value;
    }

    //  Check that equality expression was synthetically generated from optional chaining expression
    //  via Optional Lowering (that is structural lowering thus we don't have types on that phase)
    bool isOptionalChaining =
        left->IsIdentifier() && left->AsIdentifier()->Name().StartsWith(compiler::GENSYM_CORE) &&
        util::Helpers::FindAncestorGivenByType(ops.expr, ir::AstNodeType::CONDITIONAL_EXPRESSION) != nullptr;
    if (isOptionalChaining) {
        auto blockExpression = util::Helpers::FindAncestorGivenByType(ops.expr, ir::AstNodeType::BLOCK_EXPRESSION);
        if (blockExpression == nullptr || blockExpression->OriginalNode() == nullptr ||
            !blockExpression->OriginalNode()->IsChainExpression()) {
            isOptionalChaining = false;
        }
    }

    if (isOptionalChaining) {
        checker->LogDiagnostic(value ? diagnostic::NULLISH_OPERAND : diagnostic::NON_NULLISH_OPERAND,
                               {"optional-chaining"}, pos);
    } else {
        checker->LogDiagnostic(
            value ? diagnostic::EQUALITY_EXPRESSION_ALWAYS_TRUE : diagnostic::EQUALITY_EXPRESSION_ALWAYS_FALSE, pos);
    }
}

static Type *CheckBinaryOperatorEqual(Checker *checker, BinaryArithmOperands const &ops)
{
    [[maybe_unused]] auto const [expr, typeL, typeR, reducedL, reducedR] = ops;

    ERROR_TYPE_CHECK(checker, typeL, return checker->GlobalTypeError());

    auto *const appL = checker->GetApparentType(typeL);
    auto *const appR = checker->GetApparentType(typeR);
    auto isPrimitiveLikeRef = [](Type *tp) { return tp->IsObjectType() && tp->AsObjectType()->IsBoxedPrimitive(); };
    if ((appL->IsFunctionType() && (!appR->IsReferenceType() || isPrimitiveLikeRef(appR))) ||
        (appR->IsFunctionType() && (!appL->IsReferenceType() || isPrimitiveLikeRef(appL)))) {
        LogOperatorCannotBeApplied(checker, ops);
        return typeL;
    }

    if (reducedL->IsBooleanType() && reducedR->IsBooleanType()) {
        if (reducedL->IsConstantType() && reducedR->IsConstantType()) {
            return checker->GetGlobalTypesHolder()->GlobalBooleanBuiltinType();
        }
        if (checker->CheckIfNumeric(typeL) && checker->CheckIfNumeric(typeR) && typeL->IsUnboxableObject() &&
            typeR->IsUnboxableObject()) {
            return typeL;
        }
        return reducedL;
    }

    return HandelReferenceBinaryEquality(checker, ops);
}

// Satisfying the Chinese checker
static bool NonNumericTypesAreAppropriateForComparison(Checker *checker, Type *leftType, Type *rightType)
{
    leftType = checker->MaybeUnboxType(leftType);
    rightType = checker->MaybeUnboxType(rightType);
    if (rightType->IsStringType() && leftType->IsStringType()) {
        return true;
    }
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
        LogOperatorCannotBeApplied(checker, ctx.op, checker->GetNonConstantType(leftType),
                                   checker->GetNonConstantType(rightType), ctx.pos);
        return true;
    }
    return false;
}

// NOTE(dkofanov): Deprecated operations on 'char' #28006
std::tuple<Type *, Type *> Checker::CheckBinaryOperatorLessGreater(ir::Expression *left, ir::Expression *right,
                                                                   lexer::TokenType operationType,
                                                                   lexer::SourcePosition pos, bool isEqualOp,
                                                                   checker::Type *leftType, checker::Type *rightType,
                                                                   Type *unboxedL, Type *unboxedR)
{
    RepairTypeErrorsInOperands(this, &leftType, &rightType);
    RepairTypeErrorsInOperands(this, &unboxedL, &unboxedR);
    ERROR_TYPE_CHECK(this, leftType, return std::make_tuple(GlobalBooleanBuiltinType(), GlobalTypeError()));

    if (CheckUnionRelationalError(this, leftType, rightType, {operationType, pos})) {
        return {GlobalBooleanBuiltinType(), leftType};
    }

    auto const promotedType = BinaryGetPromotedType(this, leftType, rightType, !isEqualOp);

    if (CheckEnumBooleanConflict(this, leftType, rightType, {operationType, pos})) {
        return {GlobalBooleanBuiltinType(), leftType};
    }

    if (leftType->IsUnionType() || rightType->IsUnionType()) {
        return {GlobalBooleanBuiltinType(),
                checker::CreateUnionType(this, {MaybeBoxExpression(left), MaybeBoxExpression(right)})};
    }

    if (HasMismatchedBooleanComparands(promotedType, unboxedL, unboxedR)) {
        if (HasBigIntNonBigIntEqualityPairing(this, leftType, rightType)) {
            return {GlobalBooleanBuiltinType(), GlobalBooleanBuiltinType()};
        }
        LogOperatorCannotBeApplied(this, operationType, leftType, rightType, pos);
    }

    if (CheckCharRelationalError(this, leftType, rightType, {operationType, pos})) {
        return {GlobalBooleanBuiltinType(), leftType};
    }

    if (promotedType == nullptr) {
        if (!NonNumericTypesAreAppropriateForComparison(this, leftType, rightType)) {
            LogError(diagnostic::BINOP_INCOMPARABLE, {}, pos);
        }
        return {GlobalBooleanBuiltinType(), GlobalBooleanBuiltinType()};
    }

    // Enum operands are converted to their values; record the comparison representation now.
    return {GlobalBooleanBuiltinType(),
            promotedType->IsEnumType() ? promotedType->AsEnumType()->Underlying() : promotedType};
}

static bool IsTypeRetainedAfterErasure(const Type *const typeToCheck)
{
    // NOTE (smartin): #30480 - Many checks are missing from this function, to be able to merge this patch in time.
    // These must be added.
    if (typeToCheck->IsTypeParameter()) {
        return false;
    }

    if (typeToCheck->IsFunctionType()) {
        auto *callSig = typeToCheck->AsFunctionType()->CallSignaturesOfMethodOrArrow().front();
        bool isSigRetained = IsTypeRetainedAfterErasure(callSig->ReturnType());
        for (const auto *param : callSig->Params()) {
            isSigRetained &= IsTypeRetainedAfterErasure(param->TsType());
        }

        return isSigRetained;
    }

    if (typeToCheck->IsUnionType()) {
        return typeToCheck->AsUnionType()->AllOfConstituentTypes(IsTypeRetainedAfterErasure);
    }

    return true;
}

static BinaryExpressionValidity AreTypesValidInInstanceofExpression(const ir::Expression *const right,
                                                                    const Type *const rightType)
{
    // NOTE (smartin): #30480 - many checks were removed intentionally, to be able to merge the fix in time, these will
    // need to be added
    bool isRightExprStringLiteral = right->IsStringLiteralType();
    if (right->IsUnionType()) {
        const auto &unionTypeTypes = right->AsUnionType()->Types();
        isRightExprStringLiteral |= std::any_of(unionTypeTypes.begin(), unionTypeTypes.end(),
                                                [](auto *type) { return type->IsStringLiteralType(); });
    }
    const bool isRightTypeRetained = IsTypeRetainedAfterErasure(rightType) && !isRightExprStringLiteral;
    return isRightTypeRetained ? BinaryExpressionValidity::NO_ERR : BinaryExpressionValidity::RHS_ERR;
}

constexpr std::string_view INSTANCEOF_ALWAYS_TRUE_WORD = "true";
constexpr std::string_view INSTANCEOF_ALWAYS_FALSE_WORD = "false";

static bool HasInterfaceConstituent(Type *t)
{
    if (t->IsUnionType()) {
        return t->AsUnionType()->AnyOfConstituentTypes(
            [](Type *ct) { return ct->IsObjectType() && ct->AsObjectType()->IsInterface(); });
    }
    return t->IsObjectType() && t->AsObjectType()->IsInterface();
}

static void ReportIfInstanceofTrivialKnown(Checker *checker, Type *lhs, Type *rhs, lexer::SourcePosition pos)
{
    if (lhs == nullptr || rhs == nullptr || lhs->IsTypeError() || rhs->IsTypeError()) {
        return;
    }
    if (lhs == checker->GlobalAnyType() || rhs == checker->GlobalAnyType()) {
        return;
    }
    SavedTypeRelationFlagsContext const erasedContext(checker->Relation(), TypeRelationFlag::IGNORE_TYPE_PARAMETERS);
    auto *intersectionType = checker->Analyzer().State().GetIntersectionOfTypes(lhs, rhs);

    if (intersectionType != nullptr && checker->Relation()->IsIdenticalTo(lhs, intersectionType)) {
        checker->LogDiagnostic(diagnostic::INSTANCEOF_ALWAYS_KNOWN,
                               util::DiagnosticMessageParams {INSTANCEOF_ALWAYS_TRUE_WORD}, pos);
        return;
    }

    if (intersectionType == nullptr) {
        if (HasInterfaceConstituent(lhs) && HasInterfaceConstituent(rhs)) {
            return;
        }
        checker->LogDiagnostic(diagnostic::INSTANCEOF_ALWAYS_KNOWN,
                               util::DiagnosticMessageParams {INSTANCEOF_ALWAYS_FALSE_WORD}, pos);
    }
}

std::tuple<Type *, Type *> Checker::CheckBinaryOperatorInstanceOf(const ir::Expression *right, checker::Type *leftType,
                                                                  checker::Type *rightType, lexer::SourcePosition pos)
{
    RepairTypeErrorsInOperands(this, &leftType, &rightType);
    ERROR_TYPE_CHECK(this, leftType, return std::make_tuple(GlobalBooleanBuiltinType(), GlobalTypeError()));

    const BinaryExpressionValidity exprValidity = AreTypesValidInInstanceofExpression(right, rightType);
    switch (exprValidity) {
        case BinaryExpressionValidity::NO_ERR: {
            ReportIfInstanceofTrivialKnown(this, leftType, rightType, pos);
            break;
        }
        case BinaryExpressionValidity::RHS_ERR: {
            std::string rightTypeName = rightType->ToString();
        rightTypeName.erase(std::remove(rightTypeName.begin(), rightTypeName.end(), '\0'), rightTypeName.end());
        LogError(diagnostic::INVALID_INSTANCEOF_RHS_TYPE, {rightTypeName}, right->Start());
            break;
        }
        default:
            ES2PANDA_UNREACHABLE();
    }

    Analyzer().RemoveStatus(checker::CheckerStatus::IN_INSTANCEOF_CONTEXT);

    return {GlobalBooleanBuiltinType(),
            exprValidity == BinaryExpressionValidity::NO_ERR ? GlobalObjectType() : leftType};
}

template <typename T>
static void ConvertNumberLiteralTo(Checker *checker, ir::NumberLiteral *lit, Type *toType)
{
    auto &number = lit->Number();
    number.SetValue(number.GetValueAndCastTo<T>());
    lit->SetTsType(checker->GetConstantBuiltinType(toType));
}

template <typename From, typename To>
static bool CheckNumberLiteralValue(Checker *checker, ir::NumberLiteral const *const lit)
{
    auto const maxTo = static_cast<From>(std::numeric_limits<To>::max());
    auto const minTo = static_cast<From>(std::numeric_limits<To>::min());
    auto const val = lit->Number().GetValue<From>();
    if (val < minTo || val > maxTo) {
        checker->LogError(diagnostic::CONSTANT_VALUE_OUT_OF_RANGE, {}, lit->Start());
        return false;
    }
    return true;
}

//  Just to reduce the size of 'ConvertNumberLiteral'
static void ConvertIntegerNumberLiteral(Checker *checker, ir::NumberLiteral *lit, ObjectType *fromType,
                                        ObjectType *toType)
{
    if (toType->HasObjectFlag(ObjectFlags::BUILTIN_LONG)) {
        ConvertNumberLiteralTo<int64_t>(checker, lit, checker->GlobalLongBuiltinType());
    } else if (toType->HasObjectFlag(ObjectFlags::BUILTIN_INT)) {
        if (!fromType->HasObjectFlag(ObjectFlags::BUILTIN_LONG) ||
            CheckNumberLiteralValue<int64_t, int32_t>(checker, lit)) {
            ConvertNumberLiteralTo<int32_t>(checker, lit, checker->GlobalIntBuiltinType());
        }
    } else if (toType->HasObjectFlag(ObjectFlags::BUILTIN_SHORT)) {
        if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_LONG) &&
            !CheckNumberLiteralValue<int64_t, int16_t>(checker, lit)) {
            return;
        }
        if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_INT) &&
            !CheckNumberLiteralValue<int32_t, int16_t>(checker, lit)) {
            return;
        }
        ConvertNumberLiteralTo<int16_t>(checker, lit, checker->GlobalShortBuiltinType());
    } else if (toType->HasObjectFlag(ObjectFlags::BUILTIN_BYTE)) {
        if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_LONG) &&
            !CheckNumberLiteralValue<int64_t, int8_t>(checker, lit)) {
            return;
        }
        if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_INT) &&
            !CheckNumberLiteralValue<int32_t, int8_t>(checker, lit)) {
            return;
        }
        if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_SHORT) &&
            !CheckNumberLiteralValue<int16_t, int8_t>(checker, lit)) {
            return;
        }
        ConvertNumberLiteralTo<int8_t>(checker, lit, checker->GlobalByteBuiltinType());
    }
}

static void ConvertNumberLiteral(Checker *checker, ir::NumberLiteral *lit, ObjectType *toType)
{
    ES2PANDA_ASSERT(toType->IsBuiltinNumeric() && lit->TsType()->IsBuiltinNumeric());

    if (auto *fromType = lit->TsType()->AsObjectType(); !checker->Relation()->IsIdenticalTo(fromType, toType)) {
        switch (static_cast<ObjectFlags>(toType->GetObjectFlags() & ObjectFlags::BUILTIN_NUMERIC)) {
            case ObjectFlags::BUILTIN_DOUBLE:
                ConvertNumberLiteralTo<double>(checker, lit, checker->GlobalDoubleBuiltinType());
                break;

            case ObjectFlags::BUILTIN_FLOAT:
                if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_DOUBLE)) {
                    checker->LogError(diagnostic::INVALID_ASSIGNMNENT, {fromType, toType}, lit->Start());
                } else {
                    ConvertNumberLiteralTo<float>(checker, lit, checker->GlobalFloatBuiltinType());
                }
                break;

            case ObjectFlags::BUILTIN_LONG:
            case ObjectFlags::BUILTIN_INT:
            case ObjectFlags::BUILTIN_SHORT:
            case ObjectFlags::BUILTIN_BYTE:
                if (fromType->HasObjectFlag(ObjectFlags::BUILTIN_FLOATING_POINT)) {
                    checker->LogError(diagnostic::INVALID_ASSIGNMNENT, {fromType, toType}, lit->Start());
                } else {
                    ConvertIntegerNumberLiteral(checker, lit, fromType, toType);
                }
                break;

            default:
                ES2PANDA_UNREACHABLE();
        }
    }
}

Type *Checker::CheckBinaryOperatorNullishCoalescing(ir::Expression *left, ir::Expression *right,
                                                    lexer::SourcePosition pos)
{
    auto *leftType = left->TsType();
    if (leftType->DefinitelyNotNullish()) {
        LogDiagnostic(diagnostic::NULLISH_COALESCING_ALWAYS_LEFT, pos);
    } else if (leftType->DefinitelyNullish()) {
        LogDiagnostic(diagnostic::NULLISH_COALESCING_ALWAYS_RIGHT, pos);
    }
    leftType = GetNonNullishType(leftType);
    if (leftType->IsTypeError() && Analyzer().HasStatus(checker::CheckerStatus::IN_TYPE_INFER)) {
        return GlobalTypeError();
    }

    ERROR_TYPE_CHECK(this, leftType, return GlobalTypeError());

    if (leftType->IsPrimitiveType()) {
        LogError(diagnostic::COALESCE_NOT_REF, {}, pos);
    }

    auto *rightType = MaybeBoxType(right->TsType());
    if (IsTypeIdenticalTo(leftType, rightType)) {
        return leftType;
    }

    //  If possible and required update number literal type to the proper value (identical to left-side type)
    if (right->IsNumberLiteral() && leftType->IsBuiltinNumeric()) {
        ConvertNumberLiteral(this, right->AsNumberLiteral(), leftType->AsObjectType());
        return leftType;
    }

    return checker::CreateUnionType(this, {leftType, rightType});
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

    BinaryArithmOperands ops = GetBinaryOperands(checker, op.expr->AsBinaryExpression());
    BinaryArithmOperands opsRepaired = RepairTypeErrorsInOperands(checker, ops);

    switch (op.operationType) {
        case lexer::TokenType::PUNCTUATOR_LOGICAL_AND:
        case lexer::TokenType::PUNCTUATOR_LOGICAL_OR: {
            tsType = checker->CheckBinaryOperatorLogical(left, right, leftType, rightType, op.unboxedL,
                                                         op.unboxedR);
            break;
        }
        case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
        case lexer::TokenType::PUNCTUATOR_EQUAL:
        case lexer::TokenType::PUNCTUATOR_NOT_EQUAL: {
            if (auto res = CheckBinaryOperatorEqual(checker, opsRepaired); res != nullptr) {
                bool canEmitWarning = true;
                if (opsRepaired.typeL->IsReferenceType() && opsRepaired.typeR->IsReferenceType()) {
                    checker->Relation()->SetNode(left);
                    canEmitWarning = checker->CheckValidEqualReferenceType(opsRepaired.typeL, opsRepaired.typeR);
                }
                if (canEmitWarning) {
                    MaybeLogCompileTimeEqualityWarning(checker, opsRepaired, op.operationType, pos);
                }
                return {checker->GetGlobalTypesHolder()->GlobalBooleanBuiltinType(), res};
            }
            [[fallthrough]];
        }
        case lexer::TokenType::PUNCTUATOR_LESS_THAN:
        case lexer::TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN:
        case lexer::TokenType::PUNCTUATOR_GREATER_THAN_EQUAL: {
            return checker->CheckBinaryOperatorLessGreater(left, right, op.operationType, pos,
                                                           op.isEqualOp, leftType, rightType,
                                                           op.unboxedL, op.unboxedR);
        }
        case lexer::TokenType::KEYW_INSTANCEOF: {
            return checker->CheckBinaryOperatorInstanceOf(right, leftType, rightType, pos);
        }
        case lexer::TokenType::PUNCTUATOR_NULLISH_COALESCING: {
            tsType = checker->CheckBinaryOperatorNullishCoalescing(left, right, pos);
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
            if (lType->IsEnumType() && rType->IsEnumType() && !checker->Relation()->IsIdenticalTo(lType, rType)) {
                checker->LogDiagnostic(diagnostic::DIFFERENT_ENUM_EQUALITY, {}, expression->Start());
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
        op.leftType = checker->GetNonConstantType(op.leftType);
    }
    if (op.rightType->IsUnionType()) {
        op.rightType = checker->GetNonConstantType(op.rightType);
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
                                                                      lexer::SourcePosition pos)
{
    if (HasBigIntNonBigIntEqualityPairing(checker, leftType, rightType)) {
        switch (operationType) {
            case lexer::TokenType::PUNCTUATOR_EQUAL:
            case lexer::TokenType::PUNCTUATOR_STRICT_EQUAL:
                checker->LogDiagnostic(diagnostic::EQUALITY_EXPRESSION_ALWAYS_FALSE, pos);
                break;
            case lexer::TokenType::PUNCTUATOR_NOT_EQUAL:
            case lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
                checker->LogDiagnostic(diagnostic::EQUALITY_EXPRESSION_ALWAYS_TRUE, pos);
                break;
            default:
                break;
        }
    }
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

    Analyzer().State().CheckTestSmartCastCondition(operationType);

    checker::Type *rightType = Analyzer().CheckNode(right);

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

    if (CheckBinaryOperatorForBigInt(leftType, rightType, operationType)) {
        return ResolveCheckBinaryOperatorForBigInt(this, leftType, rightType, operationType, pos);
    }

    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    return CheckArithmeticOperations(this, {left, right, expr, operationType, pos, isEqualOp,
                                            leftType, rightType, unboxedL, unboxedR});
}

}  // namespace ark::es2panda::checker
