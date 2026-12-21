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
#include "checker/checker.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureMatch.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "compiler/lowering/ets/implicitConversionLowering.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/classProperty.h"
#include "ir/base/property.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/returnStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/variable.h"

#include <algorithm>

namespace ark::es2panda::compiler {

varbinder::LocalVariable *EnumValueMethod(checker::Checker *checker, checker::Type const *type)
{
    auto *bound = checker->Relation()->GetConversionBound(type);
    ES2PANDA_ASSERT(bound->IsEnumType());
    auto *owner = bound->AsEnumType();
    // The enum's own instance binding supplies the payload. Its same-named
    // static declaration is a lookup by name and cannot be invoked here.
    auto *method =
        owner->GetOwnProperty(checker, checker::PropertyType::INSTANCE_METHOD, checker::EnumType::VALUE_OF_METHOD_NAME);
    ES2PANDA_ASSERT(method != nullptr);
    return method;
}

static ir::Expression *ExtractValue(public_lib::Context *ctx, ir::Expression *expression)
{
    auto *method = EnumValueMethod(ctx->GetChecker(), expression->TsType());
    return CreateBoundInstanceCall(ctx, expression, expression, method,
                                   ArenaVector<ir::Expression *> {ctx->Allocator()->Adapter()});
}

static ir::Expression *AdjustAssignedValue(public_lib::Context *ctx, ir::Expression *expression, checker::Type *target);

static void AdjustConditionalBranches(public_lib::Context *ctx, ir::ConditionalExpression *conditional,
                                      checker::Type *target)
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
}

static ir::Expression *AdjustAssignedValue(public_lib::Context *ctx, ir::Expression *expression, checker::Type *target)
{
    if (expression == nullptr || target == nullptr || expression->TsType() == nullptr ||
        expression->TsType()->IsTypeError() || target->IsTypeError()) {
        return expression;
    }
    auto *checker = ctx->GetChecker();
    auto *relation = checker->Relation();
    auto *source = expression->TsType();
    if (expression->IsConditionalExpression() && !relation->IsAssignableTo(source, target)) {
        // Only a branch-wise assignment can convert an Int | Double expression to
        // Double | undefined. Give the conditional its destination type so unboxing
        // lowering widens the Int before boxing it and merging the branches.
        auto result = checker::GetExpressionAssignmentResult(relation, expression, source, target);
        if (result == checker::AssignmentResult::ACCEPTED) {
            AdjustConditionalBranches(ctx, expression->AsConditionalExpression(), target);
            expression->SetTsType(target);
        }
        return expression;
    }

    auto *bound = relation->GetConversionBound(source);
    if (bound != nullptr && bound->IsEnumType() && !relation->IsSubtypeOf(bound, target) &&
        relation->IsAssignableTo(bound, target)) {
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

static void AdjustArrayElements(public_lib::Context *ctx, ir::ArrayExpression *array)
{
    auto *type = array->TsType();
    if (type == nullptr || type->IsTypeError()) {
        return;
    }
    auto &elements = array->Elements();
    if (type->IsTupleType()) {
        // Typed tuple construction expands the spread and converts each
        // value at its final position. The syntax has fewer operands.
        if (std::any_of(elements.begin(), elements.end(), [](auto *element) { return element->IsSpreadElement(); })) {
            return;
        }
        auto const *tuple = type->AsTupleType();
        ES2PANDA_ASSERT(elements.size() == tuple->GetTupleSize());
        for (size_t i = 0; i < elements.size(); ++i) {
            elements[i] = AdjustAssignedValue(ctx, elements[i], tuple->GetTypeAtIndex(i));
        }
    } else if (util::Helpers::IsArrayType(type)) {
        auto *expected = ctx->GetChecker()->GetElementTypeOfArray(type);
        for (auto *&element : elements) {
            element = AdjustAssignedValue(ctx, element, expected);
        }
    }
}

static bool IsShift(lexer::TokenType operation)
{
    using lexer::TokenType;
    return operation == TokenType::PUNCTUATOR_LEFT_SHIFT || operation == TokenType::PUNCTUATOR_RIGHT_SHIFT ||
           operation == TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT;
}

static void AdjustBinaryOperands(public_lib::Context *ctx, ir::BinaryExpression *expression)
{
    if (!expression->IsArithmetic() && !IsShift(expression->OperatorType())) {
        return;
    }
    auto *left = expression->Left();
    auto *right = expression->Right();
    // String concatenation accepts arbitrary objects. Only string enums
    // use their payload in that operation.
    bool concatenate = expression->OperationType()->IsStringType();
    auto usesPayload = [concatenate](checker::Type const *type) {
        return concatenate ? type->IsStringEnumType() : type->IsNumericEnumType();
    };
    if (usesPayload(left->TsType())) {
        expression->SetLeft(ExtractValue(ctx, left));
    }
    if (usesPayload(right->TsType())) {
        expression->SetRight(ExtractValue(ctx, right));
    }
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
        if (args.size() == 2U) {
            args[1] = AdjustAssignedValue(ctx, args[1], type->AsArrayType()->ElementType());
        }
        return;
    }
    if (type->IsResizableArrayType() && args.size() == 2U && args[1]->IsArrowFunctionExpression()) {
        args.front() = AdjustDimension(ctx, args.front());
    }
    AdjustArguments(ctx, args, construction->Signature());
}

static void LowerImplicitConversions(public_lib::Context *ctx, ir::AstNode *node)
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
        case ir::AstNodeType::CALL_EXPRESSION: {
            auto *call = node->AsCallExpression();
            AdjustArguments(ctx, call->Arguments(), call->Signature());
            break;
        }
        case ir::AstNodeType::CLASS_PROPERTY: {
            auto *property = node->AsClassProperty();
            property->SetValue(AdjustAssignedValue(ctx, property->Value(), property->TsType()));
            break;
        }
        case ir::AstNodeType::CONDITIONAL_EXPRESSION:
            AdjustConditionalBranches(ctx, node->AsConditionalExpression(), node->AsConditionalExpression()->TsType());
            break;
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            auto *member = node->AsMemberExpression();
            auto *receiverType = member->ReceiverType();
            if (receiverType == nullptr) {
                break;
            }
            if (auto *accessors = member->Accessors(); accessors != nullptr && !receiverType->IsUnionType()) {
                bool writes = member->Parent()->IsAssignmentExpression() &&
                              member->Parent()->AsAssignmentExpression()->Left() == member;
                auto *signature = writes ? accessors->Setter() : accessors->Getter();
                if (signature != nullptr && member->IsComputed()) {
                    auto *target = signature->Params().front()->TsType();
                    member->SetProperty(AdjustAssignedValue(ctx, member->Property(), target));
                } else if (signature != nullptr && signature->IsExtensionAccessor()) {
                    auto *target = signature->Params().front()->TsType();
                    member->SetObject(AdjustAssignedValue(ctx, member->Object(), target));
                }
                break;
            }
            if (!member->IsComputed()) {
                break;
            }
            auto bindings = member->GetComponentTypeMemberAccessors();
            if (receiverType->IsArrayType() && IsNumericEnumObject(member->Property()->TsType())) {
                member->SetProperty(ExtractValue(ctx, member->Property()));
            } else if (receiverType->IsUnionType() && !bindings.empty()) {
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
        case ir::AstNodeType::PARAMETER_EXPRESSION: {
            auto *parameter = node->AsParameterExpression();
            parameter->SetInitializer(AdjustAssignedValue(ctx, parameter->Initializer(), parameter->Ident()->TsType()));
            break;
        }
        case ir::AstNodeType::PROPERTY: {
            auto *property = node->AsProperty();
            auto *parent = property->Parent();
            auto *map = parent != nullptr && parent->IsObjectExpression() ? parent->AsObjectExpression()->MapEntries()
                                                                          : nullptr;
            if (map != nullptr) {
                auto const &params = map->setter->Params();
                property->SetKey(AdjustAssignedValue(ctx, property->Key(), params[0]->TsType()));
                property->SetValue(AdjustAssignedValue(ctx, property->Value(), params[1]->TsType()));
            } else {
                property->SetValue(AdjustAssignedValue(ctx, property->Value(), property->TsType()));
            }
            break;
        }
        case ir::AstNodeType::RETURN_STATEMENT: {
            auto *statement = node->AsReturnStatement();
            statement->SetArgument(AdjustAssignedValue(ctx, statement->Argument(), statement->ReturnType()));
            break;
        }
        case ir::AstNodeType::UNARY_EXPRESSION: {
            auto *unary = node->AsUnaryExpression();
            auto *type = unary->Argument()->TsType();
            if (unary->OperatorType() != lexer::TokenType::PUNCTUATOR_EXCLAMATION_MARK && type != nullptr &&
                type->IsNumericEnumType()) {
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
        default:
            break;
    }
}

bool ImplicitConversionLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder([ctx = Context()](ir::AstNode *const node) {
        LowerImplicitConversions(ctx, node);
        return node;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
