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
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "compiler/lowering/ets/enumPostCheckLowering.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/classProperty.h"
#include "ir/base/property.h"
#include "ir/ets/newArrayInstanceExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/newMultiDimArrayInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/doWhileStatement.h"
#include "ir/statements/forUpdateStatement.h"
#include "ir/statements/ifStatement.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/whileStatement.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/variable.h"

#include <algorithm>

namespace ark::es2panda::compiler {

static auto *InlineValueOf(ir::MemberExpression *enumMemberRef, ArenaAllocator *allocator)
{
    auto key = enumMemberRef->Property()->AsIdentifier()->Name().Utf8();
    auto enumType = enumMemberRef->TsType()->AsEnumType();
    auto ord = enumType->GetOrdinalFromMemberName(key);
    auto origLiteral = enumType->GetValueLiteralFromOrdinal(ord);
    auto literal = origLiteral->Clone(allocator, enumMemberRef->Parent())->AsExpression();
    literal->SetTsType(enumType->Underlying());
    literal->SetRange(enumMemberRef->Range());
    if (literal->IsNumberLiteral()) {
        literal->AsNumberLiteral()->SetNarrowingBlocked();
    }
    return literal;
}

static ir::Expression *ExtractValue(public_lib::Context *ctx, ir::Expression *expression)
{
    auto *source = expression->TsType();
    if (source->IsEnumType() && source->AsEnumType()->NodeIsEnumLiteral(expression) &&
        source->AsEnumType()->EnumAnnotedType() == nullptr) {
        return InlineValueOf(expression->AsMemberExpression(), ctx->Allocator());
    }

    auto *allocator = ctx->Allocator();
    auto *parent = expression->Parent();
    auto *method = ctx->AllocNode<ir::Identifier>(checker::EnumType::VALUE_OF_METHOD_NAME, allocator);
    auto *callee = ctx->AllocNode<ir::MemberExpression>(expression, method, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                       false, false);
    auto *call = ctx->AllocNode<ir::CallExpression>(callee, ArenaVector<ir::Expression *> {allocator->Adapter()},
                                                   nullptr, false);
    call->SetParent(parent);
    call->SetRange(expression->Range());

    auto *checker = ctx->GetChecker();
    CheckLoweredNode(checker->Binder(), checker, call);
    return call;
}

static ir::Expression *AdjustAssignedValue(public_lib::Context *ctx, ir::Expression *expression,
                                           checker::Type const *target);

static void AdjustConditionalBranches(public_lib::Context *ctx, ir::ConditionalExpression *conditional,
                                      checker::Type const *target)
{
    auto *checker = ctx->GetChecker();
    auto *consequent = conditional->Consequent();
    auto *alternate = conditional->Alternate();
    for (auto *operand : checker::GetConditionalValueOperands(checker, conditional)) {
        if (operand == consequent) {
            conditional->SetConsequent(AdjustAssignedValue(ctx, operand, target));
        } else if (operand == alternate) {
            conditional->SetAlternate(AdjustAssignedValue(ctx, operand, target));
        }
    }
    if (consequent != conditional->Consequent() || alternate != conditional->Alternate()) {
        // The extracted payload can change the join of the operand types.
        conditional->SetTsType(nullptr);
        CheckLoweredNode(checker->Binder(), checker, conditional);
    }
}

static ir::Expression *AdjustAssignedValue(public_lib::Context *ctx, ir::Expression *expression,
                                           checker::Type const *target)
{
    if (expression == nullptr || target == nullptr || expression->TsType() == nullptr ||
        expression->TsType()->IsTypeError() || target->IsTypeError()) {
        return expression;
    }
    auto *checker = ctx->GetChecker();
    auto *relation = checker->Relation();
    auto *source = expression->TsType();
    if (expression->IsConditionalExpression() &&
        relation->GetAssignmentResult(source, target) != checker::AssignmentResult::ACCEPTED) {
        AdjustConditionalBranches(ctx, expression->AsConditionalExpression(), target);
        return expression;
    }

    auto *bound = relation->GetConversionBound(source);
    if (bound != nullptr && bound->IsEnumType() && !relation->IsSubtypeOf(bound, target) &&
        relation->GetAssignmentResult(bound, target) == checker::AssignmentResult::ACCEPTED) {
        return ExtractValue(ctx, expression);
    }
    return expression;
}

static bool IsNumericEnumObject(checker::Type const *type)
{
    return type != nullptr && type->IsObjectType() &&
           type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::NUMERIC_ENUM_OBJECT);
}

static ir::Expression *AdjustDimension(public_lib::Context *ctx, ir::Expression *expression)
{
    return IsNumericEnumObject(expression->TsType())
               ? ExtractValue(ctx, expression)
               : AdjustAssignedValue(ctx, expression, ctx->GetChecker()->GlobalIntBuiltinType());
}

static void AdjustArguments(public_lib::Context *ctx, ArenaVector<ir::Expression *> &args,
                            checker::Signature const *signature)
{
    if (signature == nullptr) {
        return;
    }
    for (size_t index = 0; index < args.size(); ++index) {
        if (!args[index]->IsSpreadElement()) {
            auto *target = checker::GetCallParameterType(ctx->GetChecker(), signature, index, false);
            args[index] = AdjustAssignedValue(ctx, args[index], target);
        }
    }
}

void LowerEnumCallArguments(public_lib::Context *ctx, ir::CallExpression *call)
{
    AdjustArguments(ctx, call->Arguments(), call->Signature());
}

static void AdjustArrayElements(public_lib::Context *ctx, ir::ArrayExpression *array)
{
    auto *type = array->TsType();
    if (type == nullptr || type->IsTypeError()) {
        return;
    }
    auto &elements = array->Elements();
    if (type->IsTupleType()) {
        auto const *tuple = type->AsTupleType();
        for (size_t i = 0; i < std::min(elements.size(), tuple->GetTupleSize()); ++i) {
            elements[i] = AdjustAssignedValue(ctx, elements[i], tuple->GetTypeAtIndex(i));
        }
    } else if (util::Helpers::IsArrayType(type)) {
        auto *expected = ctx->GetChecker()->GetElementTypeOfArray(type);
        for (auto *&element : elements) {
            element = AdjustAssignedValue(ctx, element, expected);
        }
    }
}

static bool IsOrderedComparison(lexer::TokenType operation)
{
    using lexer::TokenType;
    return operation == TokenType::PUNCTUATOR_LESS_THAN || operation == TokenType::PUNCTUATOR_LESS_THAN_EQUAL ||
           operation == TokenType::PUNCTUATOR_GREATER_THAN || operation == TokenType::PUNCTUATOR_GREATER_THAN_EQUAL;
}

static bool IsShift(lexer::TokenType operation)
{
    using lexer::TokenType;
    return operation == TokenType::PUNCTUATOR_LEFT_SHIFT || operation == TokenType::PUNCTUATOR_RIGHT_SHIFT ||
           operation == TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT;
}

static bool UsesEnumValue(ir::BinaryExpression const *expression, checker::Type const *source,
                          checker::Type const *other)
{
    if (!source->IsEnumType()) {
        return false;
    }
    if (expression->IsEquality() && (source->IsStringEnumType() || other->IsStringEnumType())) {
        // String enums use the shared equality operation, which has an
        // identity fast path and compares payloads for distinct objects.
        return false;
    }
    auto op = expression->OperatorType();
    if (source->IsStringEnumType()) {
        return (op == lexer::TokenType::PUNCTUATOR_PLUS || IsOrderedComparison(op)) &&
               (other->IsStringType() || other->IsStringEnumType());
    }
    if (expression->IsBitwise()) {
        return true;
    }
    return (expression->IsArithmetic() || expression->IsEquality() || IsOrderedComparison(op) ||
            IsShift(op)) &&
           (other->IsNumericEnumType() || (other->IsObjectType() && other->AsObjectType()->IsBoxedPrimitive()));
}

static void AdjustBinaryOperands(public_lib::Context *ctx, ir::BinaryExpression *expression)
{
    auto *left = expression->Left();
    auto *right = expression->Right();
    if (left->TsType() == nullptr || right->TsType() == nullptr) {
        return;
    }
    bool convertLeft = UsesEnumValue(expression, left->TsType(), right->TsType());
    bool convertRight = UsesEnumValue(expression, right->TsType(), left->TsType());
    if (convertLeft) {
        expression->SetLeft(ExtractValue(ctx, left));
    }
    if (convertRight) {
        expression->SetRight(ExtractValue(ctx, right));
    }
}

static ir::Expression *AdjustCondition(public_lib::Context *ctx, ir::Expression *test)
{
    return test != nullptr && test->TsType() != nullptr && test->TsType()->IsEnumType() ? ExtractValue(ctx, test) : test;
}

static void AdjustConditional(public_lib::Context *ctx, ir::ConditionalExpression *expression)
{
    AdjustConditionalBranches(ctx, expression, expression->TsType());
    expression->SetTest(AdjustCondition(ctx, expression->Test()));
}

static void AdjustConstructArguments(public_lib::Context *ctx, ir::NewClassInstanceExpression *construction)
{
    auto *type = construction->TsType();
    auto &args = construction->GetArguments();
    if (type == nullptr || type->IsTypeError()) {
        return;
    }
    if (type->IsArrayType()) {
        args.front() = AdjustDimension(ctx, args.front());
        return;
    }
    if (type->IsResizableArrayType() && args.size() == 2U && args[1]->IsArrowFunctionExpression()) {
        args.front() = AdjustDimension(ctx, args.front());
    }
    AdjustArguments(ctx, args, construction->Signature());
}

static void AdjustEnumUses(public_lib::Context *ctx, ir::AstNode *node)
{
    switch (node->Type()) {
        case ir::AstNodeType::ARRAY_EXPRESSION:
            AdjustArrayElements(ctx, node->AsArrayExpression());
            break;
        case ir::AstNodeType::ASSIGNMENT_EXPRESSION: {
            auto *assignment = node->AsAssignmentExpression();
            assignment->SetRight(AdjustAssignedValue(ctx, assignment->Right(), assignment->Left()->TsType()));
            break;
        }
        case ir::AstNodeType::BINARY_EXPRESSION:
            AdjustBinaryOperands(ctx, node->AsBinaryExpression());
            break;
        case ir::AstNodeType::CALL_EXPRESSION:
            LowerEnumCallArguments(ctx, node->AsCallExpression());
            break;
        case ir::AstNodeType::CLASS_PROPERTY: {
            auto *property = node->AsClassProperty();
            property->SetValue(AdjustAssignedValue(ctx, property->Value(), property->TsType()));
            break;
        }
        case ir::AstNodeType::CONDITIONAL_EXPRESSION:
            AdjustConditional(ctx, node->AsConditionalExpression());
            break;
        case ir::AstNodeType::DO_WHILE_STATEMENT: {
            auto *loop = node->AsDoWhileStatement();
            loop->SetTest(AdjustCondition(ctx, loop->Test()));
            break;
        }
        case ir::AstNodeType::FOR_UPDATE_STATEMENT: {
            auto *loop = node->AsForUpdateStatement();
            loop->SetTest(AdjustCondition(ctx, loop->Test()));
            break;
        }
        case ir::AstNodeType::IF_STATEMENT: {
            auto *statement = node->AsIfStatement();
            statement->SetTest(AdjustCondition(ctx, statement->Test()));
            break;
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            auto *member = node->AsMemberExpression();
            if (!member->IsComputed() || member->ReceiverType() == nullptr) {
                break;
            }
            auto bindings = member->GetComponentTypeMemberAccessors();
            if (member->ReceiverType()->IsArrayType() && IsNumericEnumObject(member->Property()->TsType())) {
                member->SetProperty(ExtractValue(ctx, member->Property()));
            } else if (member->ReceiverType()->IsUnionType() && !bindings.empty()) {
                // Every receiver admits the same index conversion. Apply it
                // to the source operand before dispatch captures its value.
                for (auto const &[receiver, binding] : bindings) {
                    if (auto *method = std::get_if<checker::SignatureMatch const *>(&binding)) {
                        auto *target = checker::GetCallParameterType(ctx->GetChecker(), (*method)->applied, 0, false);
                        member->SetProperty(AdjustAssignedValue(ctx, member->Property(), target));
                        break;
                    }
                    if (receiver->IsArrayType() && IsNumericEnumObject(member->Property()->TsType())) {
                        member->SetProperty(ExtractValue(ctx, member->Property()));
                        break;
                    }
                }
            }
            break;
        }
        case ir::AstNodeType::NEW_CLASS_INSTANCE_EXPRESSION:
            AdjustConstructArguments(ctx, node->AsNewClassInstanceExpression());
            break;
        case ir::AstNodeType::NEW_ARRAY_INSTANCE_EXPRESSION: {
            auto *array = node->AsNewArrayInstanceExpression();
            if (array->Dimension() != nullptr) {
                array->SetDimension(AdjustDimension(ctx, array->Dimension()));
            }
            break;
        }
        case ir::AstNodeType::NEW_MULTI_DIM_ARRAY_INSTANCE_EXPRESSION:
            for (auto *&dimension : node->AsNewMultiDimArrayInstanceExpression()->Dimensions()) {
                dimension = AdjustDimension(ctx, dimension);
            }
            break;
        case ir::AstNodeType::PARAMETER_EXPRESSION: {
            auto *parameter = node->AsParameterExpression();
            parameter->SetInitializer(AdjustAssignedValue(ctx, parameter->Initializer(), parameter->Ident()->TsType()));
            break;
        }
        case ir::AstNodeType::PROPERTY: {
            auto *property = node->AsProperty();
            property->SetValue(AdjustAssignedValue(ctx, property->Value(), property->TsType()));
            break;
        }
        case ir::AstNodeType::RETURN_STATEMENT: {
            auto *statement = node->AsReturnStatement();
            statement->SetArgument(AdjustAssignedValue(ctx, statement->Argument(), statement->ReturnType()));
            break;
        }
        case ir::AstNodeType::UNARY_EXPRESSION: {
            auto *unary = node->AsUnaryExpression();
            if (auto *type = unary->Argument()->TsType(); type != nullptr && type->IsNumericEnumType()) {
                unary->SetArgument(ExtractValue(ctx, unary->Argument()));
            }
            break;
        }
        case ir::AstNodeType::VARIABLE_DECLARATOR: {
            auto *declarator = node->AsVariableDeclarator();
            auto *variable = declarator->Id()->Variable();
            if (variable != nullptr && declarator->Init() != nullptr) {
                declarator->SetInit(AdjustAssignedValue(ctx, declarator->Init(), variable->TsType()));
            }
            break;
        }
        case ir::AstNodeType::WHILE_STATEMENT: {
            auto *loop = node->AsWhileStatement();
            loop->SetTest(AdjustCondition(ctx, loop->Test()));
            break;
        }
        default:
            break;
    }
}

bool EnumPostCheckLoweringPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder([ctx = Context()](ir::AstNode *const node) {
        AdjustEnumUses(ctx, node);
        return node;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
