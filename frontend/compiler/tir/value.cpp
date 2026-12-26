/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "compiler/tir/value.h"
#include "generated/signatures.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/classStaticBlock.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "lexer/token/number.h"
#include "public/public.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <type_traits>
#include <unordered_map>
#include <unordered_set>
#include <utility>

namespace ark::es2panda::tir {

std::optional<Constant> Constant::ReflectedType(checker::Checker const *checker, ir::CallExpression const *call)
{
    auto *arguments = call->TypeParams();
    if (arguments == nullptr || arguments->Params().size() != 1 || !call->Arguments().empty()) {
        return std::nullopt;
    }
    auto *target = call->Signature();
    if (target == nullptr || !target->HasFunction() || !target->HasSignatureFlag(checker::SignatureFlags::STATIC) ||
        target->Owner() != checker->GlobalBuiltinClassType() || target->Function()->Id() == nullptr ||
        !target->Function()->Id()->Name().Is(compiler::Signatures::FROM)) {
        return std::nullopt;
    }
    // Type.from<T>() observes the checked argument, including any erasure
    // inside it. The standard library entry throws if invoked directly.
    return Constant {checker->GlobalBuiltinClassType(), arguments->Params()[0]->TsType()};
}

Constant Constant::Number(checker::Type const *type, lexer::Number const &number)
{
    if (number.IsNegativeZero()) {
        return {type, -0.0};
    }
    if (number.IsInteger()) {
        return {type, number.GetLong()};
    }
    return {type, number.GetDouble()};
}

ir::ClassProperty const *FieldStorage(varbinder::Variable const *field)
{
    auto *decl = field->Declaration();
    auto *node = decl != nullptr ? decl->Node() : nullptr;
    if (node == nullptr || !node->IsClassProperty()) {
        return nullptr;
    }
    auto *property = node->AsClassProperty();
    while (property->HasAnyModifier(ir::ModifierFlags::OVERRIDE)) {
        property = property->BasePropertyVar()->Declaration()->Node()->AsClassProperty();
    }
    return property;
}

checker::Type const *ArrayElementType(checker::Checker const *checker, checker::Type const *array)
{
    auto *element = checker->GetElementTypeOfArray(array);
    return array->IsArrayType() && array->AsArrayType()->IsValueArray() ? checker->MaybeUnboxType(element) : element;
}

bool ArrayAccess::IsIndexType(checker::Type const *type)
{
    return type->IsByteType() || type->IsShortType() || type->IsIntType();
}

lexer::TokenType Arithmetic::UpdateOperator(lexer::TokenType op)
{
    using lexer::TokenType;
    switch (op) {
        case TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT_EQUAL:
            return TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT;
        case TokenType::PUNCTUATOR_RIGHT_SHIFT_EQUAL:
            return TokenType::PUNCTUATOR_RIGHT_SHIFT;
        case TokenType::PUNCTUATOR_LEFT_SHIFT_EQUAL:
            return TokenType::PUNCTUATOR_LEFT_SHIFT;
        case TokenType::PUNCTUATOR_PLUS_EQUAL:
        case TokenType::PUNCTUATOR_PLUS_PLUS:
            return TokenType::PUNCTUATOR_PLUS;
        case TokenType::PUNCTUATOR_MINUS_EQUAL:
        case TokenType::PUNCTUATOR_MINUS_MINUS:
            return TokenType::PUNCTUATOR_MINUS;
        case TokenType::PUNCTUATOR_MULTIPLY_EQUAL:
            return TokenType::PUNCTUATOR_MULTIPLY;
        case TokenType::PUNCTUATOR_DIVIDE_EQUAL:
            return TokenType::PUNCTUATOR_DIVIDE;
        case TokenType::PUNCTUATOR_MOD_EQUAL:
            return TokenType::PUNCTUATOR_MOD;
        case TokenType::PUNCTUATOR_BITWISE_AND_EQUAL:
            return TokenType::PUNCTUATOR_BITWISE_AND;
        case TokenType::PUNCTUATOR_BITWISE_OR_EQUAL:
            return TokenType::PUNCTUATOR_BITWISE_OR;
        case TokenType::PUNCTUATOR_BITWISE_XOR_EQUAL:
            return TokenType::PUNCTUATOR_BITWISE_XOR;
        case TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL:
            return TokenType::PUNCTUATOR_EXPONENTIATION;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

std::string_view BigIntOperator(lexer::TokenType op)
{
    using lexer::TokenType;
    switch (op) {
        case TokenType::PUNCTUATOR_PLUS:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_ADD;
        case TokenType::PUNCTUATOR_MINUS:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_SUBTRACT;
        case TokenType::PUNCTUATOR_MULTIPLY:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_MULTIPLY;
        case TokenType::PUNCTUATOR_DIVIDE:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_DIVIDE;
        case TokenType::PUNCTUATOR_MOD:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_MODULE;
        case TokenType::PUNCTUATOR_BITWISE_OR:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_OR;
        case TokenType::PUNCTUATOR_BITWISE_AND:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_AND;
        case TokenType::PUNCTUATOR_BITWISE_XOR:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_BITWISE_XOR;
        case TokenType::PUNCTUATOR_LEFT_SHIFT:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_LEFT_SHIFT;
        case TokenType::PUNCTUATOR_RIGHT_SHIFT:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_RIGHT_SHIFT;
        case TokenType::PUNCTUATOR_GREATER_THAN:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_GREATER_THAN;
        case TokenType::PUNCTUATOR_LESS_THAN:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_LESS_THAN;
        case TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_GREATER_THAN_EQUAL;
        case TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_LESS_THAN_EQUAL;
        case TokenType::PUNCTUATOR_EXPONENTIATION:
        case TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL:
            return compiler::Signatures::BUILTIN_BIGINT_OPERATOR_EXPONENTIATION;
        default:
            return {};
    }
}

bool Arithmetic::Supports(lexer::TokenType op, checker::Type const *type)
{
    if (type->IsBigIntType()) {
        return op != lexer::TokenType::PUNCTUATOR_EXPONENTIATION_EQUAL && !BigIntOperator(op).empty() &&
               !Comparison::IsOrdered(op);
    }
    using lexer::TokenType;
    switch (op) {
        case TokenType::PUNCTUATOR_PLUS:
        case TokenType::PUNCTUATOR_MINUS:
        case TokenType::PUNCTUATOR_MULTIPLY:
        case TokenType::PUNCTUATOR_DIVIDE:
        case TokenType::PUNCTUATOR_MOD:
            return type->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR);
        case TokenType::PUNCTUATOR_EXPONENTIATION:
            return type->IsDoubleType();
        case TokenType::PUNCTUATOR_BITWISE_AND:
        case TokenType::PUNCTUATOR_BITWISE_OR:
        case TokenType::PUNCTUATOR_BITWISE_XOR:
            return type->IsBooleanType() || type->IsIntType() || type->IsLongType();
        case TokenType::PUNCTUATOR_LEFT_SHIFT:
        case TokenType::PUNCTUATOR_RIGHT_SHIFT:
        case TokenType::PUNCTUATOR_UNSIGNED_RIGHT_SHIFT:
            return type->IsIntType() || type->IsLongType();
        default:
            return false;
    }
}

bool Unary::Supports(lexer::TokenType op, checker::Type const *type)
{
    using lexer::TokenType;
    if (op == TokenType::PUNCTUATOR_TILDE) {
        return type->IsIntType() || type->IsLongType() || type->IsBigIntType();
    }
    return (op == TokenType::PUNCTUATOR_MINUS || op == TokenType::PUNCTUATOR_PLUS) &&
           (type->HasTypeFlag(checker::TypeFlag::NUMERIC) || type->IsBigIntType());
}

checker::Type const *Value::ResultType(Operation const &operation)
{
    auto storage = [](varbinder::LocalVariable const *slot) { return slot == nullptr ? nullptr : slot->TsType(); };
    return std::visit(
        [storage](auto const &op) -> checker::Type const * {
            using Op = std::decay_t<decltype(op)>;
            if constexpr (std::is_same_v<Op, LocalRead>) {
                return op.refinement != nullptr ? op.refinement : storage(op.variable);
            } else if constexpr (std::is_same_v<Op, Field>) {
                return op.type != nullptr ? op.type : storage(op.variable);
            } else if constexpr (std::is_same_v<Op, LocalWrite>) {
                return storage(op.variable);
            } else if constexpr (std::is_same_v<Op, Sequence>) {
                return op.result == nullptr ? nullptr : op.result->Type();
            } else if constexpr (std::is_same_v<Op, Call>) {
                return op.site.assignmentType != nullptr ? op.site.assignmentType : op.site.result;
            } else {
                return op.type;
            }
        },
        operation);
}

// Verify physical operands after representation lowering. Source-level
// applicability and overload selection have already been decided.
static bool Fits(checker::TypeRelation *relation, checker::Type const *value, checker::Type const *slot)
{
    return value->IsNeverType() || (value->IsVoidType() == slot->IsVoidType() &&
                                    relation->IsRuntimeSubtypeOf(value, slot));
}

static bool VerifyCall(checker::TypeRelation *relation, Call const &call)
{
    auto const &site = call.site;
    auto *target = site.target;
    auto const offset = static_cast<size_t>(site.HasReceiver());
    if (site.origin == nullptr || site.result == nullptr || target == nullptr || !target->HasFunction() ||
        call.inputs.size() < offset) {
        return false;
    }
    auto *declaration = target->Function()->Signature();
    if (declaration == nullptr || target->ArgCount() != declaration->ArgCount()) {
        return false;
    }
    auto const supplied = call.inputs.size() - offset;
    auto const count = site.ParameterCount();
    bool const abrupt = !call.inputs.empty() && call.inputs.back()->Type()->IsNeverType();
    if (supplied > count ||
        (!abrupt && (supplied < target->MinArgCount() || (target->HasRestParameter() && supplied != count)))) {
        return false;
    }
    if (target->HasSignatureFlag(checker::SignatureFlags::STATIC) != (site.kind == CallSite::Kind::STATIC)) {
        return false;
    }
    if (site.kind == CallSite::Kind::CONSTRUCT) {
        auto *owner = target->Owner();
        if (!target->Function()->IsConstructor() || owner == nullptr || !site.result->IsObjectType() ||
            owner->GetConstOriginalBaseType() != site.result->AsObjectType()->GetConstOriginalBaseType() ||
            site.unchecked != nullptr) {
            return false;
        }
    } else if (site.result != target->ReturnType()) {
        auto *checker = relation->GetChecker();
        auto *declared = declaration->ReturnType();
        bool const needsGuard =
            !relation->IsRuntimeSubtypeOf(declared, site.result) ||
            (!relation->IsDisjointFromUndefined(declared) && relation->IsDisjointFromUndefined(site.result));
        auto *result = checker->MaybeBoxType(site.result);
        auto *applied = checker->MaybeBoxType(target->ReturnType());
        // A projected call can expose the upper bound of a captured result.
        // Narrower views still require a guard where the declaration erases.
        if ((!relation->IsSubtypeOf(result, applied) && !relation->IsSubtypeOf(applied, result)) ||
            (needsGuard && (site.unchecked == nullptr || !relation->IsIdenticalTo(site.unchecked, declared)))) {
            return false;
        }
    }
    if (site.assignmentType != nullptr &&
        (supplied == 0 || supplied != count || site.kind == CallSite::Kind::CONSTRUCT ||
         !relation->IsIdenticalTo(site.assignmentType, call.inputs.back()->Type()))) {
        return false;
    }
    if (site.HasReceiver() && !Fits(relation, call.inputs.front()->Type(), target->Owner())) {
        return false;
    }
    for (size_t i = 0; i < supplied; ++i) {
        if (!Fits(relation, call.inputs[i + offset]->Type(), checker::RuntimeParameterType(declaration, i))) {
            return false;
        }
    }
    for (size_t i = supplied; !abrupt && i < count; ++i) {
        // The VM receives an undefined reference without an argument conversion.
        if (!checker::RuntimeParameterType(declaration, i)->IsReferenceType()) {
            return false;
        }
    }
    return true;
}

static bool VerifyConstant(checker::Checker const *checker, Constant const &constant)
{
    auto *type = constant.type;
    if (type == nullptr) {
        return false;
    }
    if (std::holds_alternative<std::monostate>(constant.data)) {
        return type->IsNullType() || type->IsUndefinedType();
    }
    if (std::holds_alternative<bool>(constant.data)) {
        return type->IsBooleanType();
    }
    if (std::holds_alternative<char16_t>(constant.data)) {
        return type->IsCharType();
    }
    if (auto *reflected = std::get_if<checker::Type const *>(&constant.data)) {
        return type == checker->GlobalBuiltinClassType() && *reflected != nullptr &&
               &(*reflected)->Domain() == &type->Domain();
    }
    if (auto *token = std::get_if<Constant::ClassToken>(&constant.data)) {
        return type == checker->GlobalBuiltinClassType() && !token->name.Empty();
    }
    if (std::holds_alternative<util::StringView>(constant.data)) {
        return type->IsStringType();
    }
    return type->IsPrimitiveType() && type->HasTypeFlag(checker::TypeFlag::NUMERIC);
}

static bool IsLocal(ir::ScriptFunction const *function, std::unordered_set<varbinder::Variable const *> const &locals,
                    varbinder::LocalVariable const *variable)
{
    auto const &params = function->Scope()->ParamScope()->Params();
    return variable != nullptr && variable->TsType() != nullptr &&
           (locals.count(variable) != 0 || std::find(params.begin(), params.end(), variable) != params.end());
}

using Locals = std::unordered_set<varbinder::Variable const *>;
struct JumpTarget {
    bool hasBreak;
    bool canContinue;
};

struct ControlTargets {
    checker::Type const *const returnType;
    std::unordered_map<ir::AstNode const *, JumpTarget> jumps;
};

static bool VerifyStatements(checker::TypeRelation *relation, ir::ScriptFunction const *function, Block const &block,
                             Locals &locals, ControlTargets &targets);

static bool VerifyValue(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                        std::unordered_set<varbinder::Variable const *> const &locals, Value const &value);

static bool VerifyField(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                        std::unordered_set<varbinder::Variable const *> const &locals, Field const &field)
{
    if (field.variable == nullptr || field.type == nullptr) {
        return false;
    }
    auto *slot = FieldStorage(field.variable);
    if (slot == nullptr || slot->TsType() == nullptr) {
        return false;
    }
    auto *owner = util::Helpers::GetContainingObjectType(slot);
    if (owner == nullptr) {
        return false;
    }
    auto *type = slot->TsType();
    if (field.readCheck != Field::ReadCheck::NONE && !type->IsReferenceType()) {
        return false;
    }
    if (field.readCheck == Field::ReadCheck::STATIC_INITIALIZATION &&
        (field.receiver != nullptr || !relation->IsDisjointFromUndefined(type))) {
        return false;
    }
    if (field.readCheck == Field::ReadCheck::DEFINITE_ASSIGNMENT &&
        !slot->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
        return false;
    }
    if (slot->HasAnyModifier(ir::ModifierFlags::STATIC)) {
        return field.receiver == nullptr && relation->IsIdenticalTo(type, field.type);
    }
    return field.receiver != nullptr && VerifyValue(relation, function, locals, *field.receiver) &&
           Fits(relation, field.receiver->Type(), owner) &&
           (type->IsReferenceType() ? field.type->IsReferenceType() : relation->IsIdenticalTo(type, field.type));
}

static bool VerifyArrayAccess(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                              std::unordered_set<varbinder::Variable const *> const &locals, ArrayAccess const &array)
{
    if (array.receiver == nullptr || array.arrayType == nullptr || !array.arrayType->IsArrayType() ||
        array.type == nullptr || !VerifyValue(relation, function, locals, *array.receiver) ||
        !Fits(relation, array.receiver->Type(), array.arrayType)) {
        return false;
    }
    bool const receiverStops = array.receiver->Type()->IsNeverType();
    if (std::holds_alternative<ArrayAccess::Length>(array.operation)) {
        return receiverStops ? array.type->IsNeverType() : array.type->IsIntType();
    }
    auto *read = std::get_if<ArrayAccess::Element>(&array.operation);
    auto *store = std::get_if<ArrayAccess::Store>(&array.operation);
    auto *index = read != nullptr ? read->index : store->index;
    if (index == nullptr || !VerifyValue(relation, function, locals, *index)) {
        return false;
    }
    auto *indexType = index->Type();
    if (!indexType->IsNeverType() && !ArrayAccess::IsIndexType(indexType)) {
        return false;
    }
    bool const stops = receiverStops || indexType->IsNeverType();
    auto *element = ArrayElementType(relation->GetChecker(), array.arrayType);
    if (store != nullptr) {
        return !array.arrayType->HasTypeFlag(checker::TypeFlag::READONLY) && store->value != nullptr &&
               VerifyValue(relation, function, locals, *store->value) &&
               Fits(relation, store->value->Type(), element) &&
               (stops ? array.type->IsNeverType() : relation->IsIdenticalTo(array.type, store->value->Type()));
    }
    return (read->unchecked == nullptr || (element->IsReferenceType() && read->unchecked->IsReferenceType())) &&
           (stops ? array.type->IsNeverType() : relation->IsIdenticalTo(array.type, element));
}

static bool VerifyArrayCopy(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                            std::unordered_set<varbinder::Variable const *> const &locals, ArrayCopy const &copy)
{
    if (copy.input == nullptr || copy.type == nullptr || copy.element == nullptr || copy.converted == nullptr ||
        !VerifyValue(relation, function, locals, *copy.input)) {
        return false;
    }
    auto *input = copy.input->Type();
    if (copy.calls ? !input->IsObjectType() : !input->IsArrayType()) {
        return false;
    }
    auto *checker = relation->GetChecker();
    if (!copy.type->IsArrayType() && !copy.type->IsResizableArrayType()) {
        return false;
    }
    if (copy.calls) {
        auto check = [&](CallSite const &site, size_t count) {
            return site.kind == CallSite::Kind::VIRTUAL && site.target != nullptr && site.target->HasFunction() &&
                   !site.target->HasRestParameter() && site.ParameterCount() == count &&
                   site.target->Owner() != nullptr && site.result == site.target->ReturnType() &&
                   Fits(relation, input, site.target->Owner());
        };
        auto const &[length, element] = *copy.calls;
        if (!check(length, 0) || !check(element, 1) || !length.result->IsIntType() ||
            !checker::RuntimeParameterType(element.target->Function()->Signature(), 0)->IsIntType()) {
            return false;
        }
    }
    auto *source = copy.calls ? copy.calls->element.result : ArrayElementType(checker, copy.input->Type());
    if (!relation->IsIdenticalTo(copy.element->TsType(), source)) {
        return false;
    }
    auto inner = locals;
    return inner.insert(copy.element).second && VerifyValue(relation, function, inner, *copy.converted) &&
           Fits(relation, copy.converted->Type(), ArrayElementType(checker, copy.type));
}

bool Comparison::IsOrdered(lexer::TokenType op)
{
    using lexer::TokenType;
    return op == TokenType::PUNCTUATOR_LESS_THAN || op == TokenType::PUNCTUATOR_LESS_THAN_EQUAL ||
           op == TokenType::PUNCTUATOR_GREATER_THAN || op == TokenType::PUNCTUATOR_GREATER_THAN_EQUAL;
}

bool Comparison::Supports(lexer::TokenType op, checker::Type const *type)
{
    if (type == nullptr) {
        return false;
    }
    using lexer::TokenType;
    switch (op) {
        case TokenType::PUNCTUATOR_EQUAL:
        case TokenType::PUNCTUATOR_NOT_EQUAL:
        case TokenType::PUNCTUATOR_STRICT_EQUAL:
        case TokenType::PUNCTUATOR_NOT_STRICT_EQUAL:
            return type->IsBooleanType() || type->IsReferenceType() ||
                   type->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR);
        case TokenType::PUNCTUATOR_LESS_THAN:
        case TokenType::PUNCTUATOR_LESS_THAN_EQUAL:
        case TokenType::PUNCTUATOR_GREATER_THAN:
        case TokenType::PUNCTUATOR_GREATER_THAN_EQUAL:
            return type->IsBigIntType() || type->IsStringType() || type->IsBooleanType() ||
                   type->HasTypeFlag(checker::TypeFlag::NUMERIC | checker::TypeFlag::CHAR);
        default:
            return false;
    }
}

bool Condition::NeverCompletes() const
{
    if (auto *logical = std::get_if<Logical>(&operation)) {
        // The right operand can be skipped even if it always throws.
        return logical->left->NeverCompletes();
    }
    if (auto *predicate = std::get_if<Predicate>(&operation)) {
        return predicate->operand->Type()->IsNeverType();
    }
    auto const &comparison = std::get<Comparison>(operation);
    return comparison.left->Type()->IsNeverType() || comparison.right->Type()->IsNeverType();
}

static bool VerifyCondition(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                            std::unordered_set<varbinder::Variable const *> const &locals, Condition const &condition)
{
    if (condition.origin == nullptr) {
        return false;
    }
    auto valid = [&](Value const *operand) {
        return operand != nullptr && VerifyValue(relation, function, locals, *operand);
    };
    if (auto *logical = std::get_if<Condition::Logical>(&condition.operation)) {
        return logical->left != nullptr && logical->right != nullptr &&
               VerifyCondition(relation, function, locals, *logical->left) &&
               VerifyCondition(relation, function, locals, *logical->right);
    }
    if (auto *comparison = std::get_if<Comparison>(&condition.operation)) {
        if (!Comparison::Supports(comparison->op, comparison->type) || !valid(comparison->left) ||
            !valid(comparison->right)) {
            return false;
        }
        if (comparison->type->IsReferenceType() || comparison->type->IsBooleanType()) {
            return Fits(relation, comparison->left->Type(), comparison->type) &&
                   Fits(relation, comparison->right->Type(), comparison->type);
        }
        // A nonreturning operand has no physical width. Use the checked
        // comparison width in its place to validate the other operand.
        auto width = [&](Value const *operand) {
            auto *type = operand->Type();
            return type->IsNeverType() ? comparison->type : type;
        };
        return checker::PrimitiveComparisonType(relation->GetChecker(), width(comparison->left),
                                                width(comparison->right)) == comparison->type;
    }
    auto const &predicate = std::get<Condition::Predicate>(condition.operation);
    if (!valid(predicate.operand)) {
        return false;
    }
    auto *test = predicate.operand->Type();
    switch (predicate.kind) {
        case Condition::Kind::TRUTHY:
            return test->IsReferenceType() || test->IsPrimitiveType() || test->IsNeverType();
        case Condition::Kind::IS_NOT_NULLISH:
            return test->IsReferenceType();
    }
    return false;
}

static bool VerifyConditional(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                              std::unordered_set<varbinder::Variable const *> const &locals,
                              Conditional const &conditional)
{
    if (conditional.consequent == nullptr || conditional.alternate == nullptr || conditional.type == nullptr ||
        !VerifyCondition(relation, function, locals, conditional.condition) ||
        !VerifyValue(relation, function, locals, *conditional.consequent) ||
        !VerifyValue(relation, function, locals, *conditional.alternate)) {
        return false;
    }
    if (conditional.condition.NeverCompletes()) {
        return conditional.type->IsNeverType();
    }
    auto *consequent = conditional.consequent->Type();
    auto *alternate = conditional.alternate->Type();
    const bool never = consequent->IsNeverType() && alternate->IsNeverType();
    return never == conditional.type->IsNeverType() && Fits(relation, consequent, conditional.type) &&
           Fits(relation, alternate, conditional.type);
}

static bool VerifyEvaluation(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                             std::unordered_set<varbinder::Variable const *> &locals, Evaluate const &statement,
                             varbinder::Scope const *scope)
{
    if (statement.value == nullptr || !VerifyValue(relation, function, locals, *statement.value)) {
        return false;
    }
    if (auto *field = std::get_if<Field>(&statement.destination)) {
        if (field->readCheck != Field::ReadCheck::NONE || !VerifyField(relation, function, locals, *field)) {
            return false;
        }
        auto *slot = FieldStorage(field->variable);
        // An explicit write to a readonly static slot is permitted during
        // initialization of its declaring class, including module storage.
        bool const readonlyStatic = field->receiver == nullptr && slot->HasAnyModifier(ir::ModifierFlags::READONLY);
        bool const ownsInitialization =
            function->IsStaticBlock() && slot->Parent() == function->Signature()->Owner()->GetDeclNode();
        if ((readonlyStatic && !ownsInitialization) || !Fits(relation, statement.value->Type(), slot->TsType())) {
            return false;
        }
    } else if (auto *local = std::get_if<varbinder::LocalVariable *>(&statement.destination)) {
        auto *slot = *local;
        if (slot == nullptr || slot->TsType() == nullptr ||
            (scope != nullptr ? slot->GetScope() != scope : slot->Declaration() != nullptr) ||
            !locals.insert(slot).second || !Fits(relation, statement.value->Type(), slot->TsType())) {
            return false;
        }
    }
    return true;
}

static bool VerifyValue(checker::TypeRelation *relation, ir::ScriptFunction const *function,
                        std::unordered_set<varbinder::Variable const *> const &locals, Value const &value)
{
    if (value.origin == nullptr || value.Type() == nullptr) {
        return false;
    }
    if (auto *sequence = std::get_if<Sequence>(&value.operation)) {
        auto inner = locals;
        ControlTargets targets {nullptr, {}};
        return sequence->result != nullptr && VerifyStatements(relation, function, sequence->code, inner, targets) &&
               VerifyValue(relation, function, inner, *sequence->result);
    }
    if (auto *constant = std::get_if<Constant>(&value.operation)) {
        return VerifyConstant(relation->GetChecker(), *constant);
    }
    if (auto *trap = std::get_if<Trap>(&value.operation)) {
        return trap->type != nullptr && trap->type->IsNeverType();
    }
    if (auto *initial = std::get_if<UninitializedReference>(&value.operation)) {
        return initial->type != nullptr && initial->type->IsReferenceType();
    }
    if (auto *read = std::get_if<LocalRead>(&value.operation)) {
        if (!IsLocal(function, locals, read->variable)) {
            return false;
        }
        auto *slot = read->variable->TsType();
        auto *type = value.Type();
        return slot->IsReferenceType() ? type->IsReferenceType() && relation->IsRuntimeSubtypeOf(type, slot)
                                       : relation->IsIdenticalTo(slot, type);
    }
    if (auto *write = std::get_if<LocalWrite>(&value.operation)) {
        return IsLocal(function, locals, write->variable) && write->value != nullptr &&
               VerifyValue(relation, function, locals, *write->value) &&
               Fits(relation, write->value->Type(), write->variable->TsType());
    }
    if (auto *field = std::get_if<Field>(&value.operation)) {
        return VerifyField(relation, function, locals, *field);
    }
    if (auto *array = std::get_if<ArrayAllocation>(&value.operation)) {
        if (array->type == nullptr || array->length == nullptr ||
            !VerifyValue(relation, function, locals, *array->length) ||
            !ArrayAccess::IsIndexType(array->length->Type())) {
            return false;
        }
        auto *checker = relation->GetChecker();
        bool const raw = array->kind == ArrayAllocation::Kind::RAW;
        if (raw && array->type->IsResizableArrayType()) {
            return array->fill != nullptr && VerifyValue(relation, function, locals, *array->fill) &&
                   Fits(relation, array->fill->Type(), checker->GlobalAnyType());
        }
        if (!array->type->IsArrayType()) {
            return false;
        }
        auto *storage = array->type->AsArrayType();
        if (!checker::RuntimeTypeQuery(checker->Types()).HasKnownArrayClass(storage)) {
            return false;
        }
        auto *element = ArrayElementType(checker, storage);
        if (array->fill == nullptr) {
            return raw || storage->IsValueArray() ||
                   relation->IsIdenticalTo(element, checker::EffectiveTypeQuery(checker).GetErasedType(element));
        }
        return VerifyValue(relation, function, locals, *array->fill) && Fits(relation, array->fill->Type(), element);
    }
    if (auto *literal = std::get_if<ArrayLiteral>(&value.operation)) {
        if (literal->type == nullptr || (!literal->type->IsArrayType() && !literal->type->IsResizableArrayType())) {
            return false;
        }
        auto *element = ArrayElementType(relation->GetChecker(), literal->type);
        return std::all_of(literal->elements.begin(), literal->elements.end(), [&](auto *input) {
            return input != nullptr && VerifyValue(relation, function, locals, *input) &&
                   Fits(relation, input->Type(), element);
        });
    }
    if (auto *array = std::get_if<ArrayAccess>(&value.operation)) {
        return VerifyArrayAccess(relation, function, locals, *array);
    }
    if (auto *copy = std::get_if<ArrayCopy>(&value.operation)) {
        return VerifyArrayCopy(relation, function, locals, *copy);
    }
    if (auto *binary = std::get_if<Arithmetic>(&value.operation)) {
        auto valid = [&](Value const *input) {
            return input != nullptr && VerifyValue(relation, function, locals, *input) &&
                   (input->Type()->IsNeverType() || relation->IsIdenticalTo(input->Type(), binary->type));
        };
        return binary->type != nullptr && Arithmetic::Supports(binary->op, binary->type) && valid(binary->left) &&
               valid(binary->right);
    }
    auto validOperand = [&](Value const *input) {
        return input != nullptr && !input->Type()->IsNeverType() && VerifyValue(relation, function, locals, *input);
    };
    if (auto *unary = std::get_if<Unary>(&value.operation)) {
        return unary->type != nullptr && Unary::Supports(unary->op, unary->type) && validOperand(unary->operand) &&
               relation->IsIdenticalTo(unary->operand->Type(), unary->type);
    }
    if (auto *test = std::get_if<InstanceOf>(&value.operation)) {
        return test->type != nullptr && test->type->IsBooleanType() && test->target != nullptr &&
               (test->target->IsReferenceType() || test->target->IsVoidType()) && validOperand(test->operand) &&
               test->operand->Type()->IsReferenceType();
    }
    if (auto *tag = std::get_if<TypeOf>(&value.operation)) {
        return tag->type != nullptr && tag->type->IsStringType() && validOperand(tag->operand) &&
               (tag->operand->Type()->IsPrimitiveType() || tag->operand->Type()->IsReferenceType());
    }
    if (auto *conversion = std::get_if<BigIntToDouble>(&value.operation)) {
        return conversion->type != nullptr && conversion->type->IsDoubleType() && validOperand(conversion->operand) &&
               conversion->operand->Type()->IsBigIntType();
    }
    if (auto *await = std::get_if<Await>(&value.operation)) {
        return function->IsDeclaredAsync() && await->type != nullptr && validOperand(await->operand) &&
               await->operand->Type()->IsReferenceType();
    }
    if (auto *conversion = std::get_if<StringConversion>(&value.operation)) {
        auto *parameter = conversion->parameter;
        return conversion->type != nullptr && conversion->type->IsStringType() && parameter != nullptr &&
               validOperand(conversion->operand) &&
               (parameter->IsAnyType() || (parameter->IsArrayType() && !parameter->AsArrayType()->IsValueArray() &&
                                           Fits(relation, conversion->operand->Type(), parameter)));
    }
    if (auto *text = std::get_if<StringConcat>(&value.operation)) {
        if (text->operation == StringOperation::ADDITION && text->parts.size() < 2U) {
            return false;
        }
        bool abrupt = false;
        for (auto *part : text->parts) {
            if (part == nullptr || !VerifyValue(relation, function, locals, *part)) {
                return false;
            }
            abrupt |= part->Type()->IsNeverType();
        }
        return text->type != nullptr && (abrupt ? text->type->IsNeverType() : text->type->IsStringType());
    }
    if (auto *conditional = std::get_if<Conditional>(&value.operation)) {
        return VerifyConditional(relation, function, locals, *conditional);
    }
    if (auto *check = std::get_if<NonNull>(&value.operation)) {
        if (check->operand == nullptr || check->type == nullptr ||
            !VerifyValue(relation, function, locals, *check->operand)) {
            return false;
        }
        auto *input = check->operand->Type();
        return (input->IsReferenceType() || input->IsVoidType()) &&
               (relation->IsNullishOnly(input)
                    ? check->type->IsNeverType()
                    : relation->IsDisjointFromNullish(check->type) && relation->IsRuntimeSubtypeOf(check->type, input));
    }
    if (auto *cast = std::get_if<Cast>(&value.operation)) {
        return cast->type != nullptr && cast->type->IsReferenceType() && cast->operand != nullptr &&
               VerifyValue(relation, function, locals, *cast->operand) &&
               (cast->operand->Type()->IsReferenceType() || cast->operand->Type()->IsVoidType());
    }
    if (!std::holds_alternative<Call>(value.operation)) {
        return false;
    }
    auto const &call = std::get<Call>(value.operation);
    for (auto *input : call.inputs) {
        if (input == nullptr || !VerifyValue(relation, function, locals, *input)) {
            return false;
        }
    }
    return VerifyCall(relation, call);
}

StaticInitializerPlan PlanStaticInitializer(ir::ScriptFunction const *function)
{
    auto *owner = function->Signature()->Owner()->GetDeclNode()->AsClassDefinition();
    StaticInitializerPlan plan {};
    bool const fieldsInBody = owner->IsGlobal() && owner->IsInitInCctor();
    std::optional<size_t> blockIndex;
    for (auto *member : owner->Body()) {
        if (!owner->IsGlobal() && member->IsClassStaticBlock() &&
            member->AsClassStaticBlock()->Function() == function) {
            blockIndex = plan.fields.size();
        }
        if (!fieldsInBody && member->IsClassProperty() && member->HasAnyModifier(ir::ModifierFlags::STATIC) &&
            member->AsClassProperty()->Value() != nullptr) {
            plan.fields.push_back(member->AsClassProperty());
        }
    }
    plan.blockIndex = blockIndex.value_or(plan.fields.size());
    return plan;
}

ConstructorPlan PlanConstructor(checker::Checker const *checker, ir::ScriptFunction const *function,
                                ir::BlockStatement const *body)
{
    // An implicit super call precedes even parameter defaults. An explicit
    // call executes at its written position, after any preceding effects.
    auto *base = checker->ImplicitSuperConstructor(function);
    if (base != nullptr || function->Signature()->Owner()->SuperType() == nullptr) {
        return {base, 0U};
    }
    auto const &statements = body->Statements();
    for (size_t i = 0; i < statements.size(); ++i) {
        if (statements[i]->IsExpressionStatement()) {
            auto *expr = statements[i]->AsExpressionStatement()->GetExpression();
            if (expr->IsCallExpression() && expr->AsCallExpression()->IsConstructorCall()) {
                return {nullptr, expr->AsCallExpression()->Callee()->IsSuperExpression() ? std::optional {i + 1U}
                                                                                         : std::nullopt};
            }
        }
    }
    ES2PANDA_UNREACHABLE();
}

bool Switch::FallsThrough() const
{
    // Earlier bodies either exit or continue into the next body. The
    // unmatched edge of an exhaustive switch terminates with NeverError.
    return !exhaustive || hasBreak || (!cases.empty() && cases.back().body.FallsThrough());
}

bool Try::FallsThrough() const
{
    if (finalizer && !finalizer->FallsThrough()) {
        return false;
    }
    return body.FallsThrough() || std::any_of(handlers.begin(), handlers.end(),
                                              [](auto const &handler) { return handler.body.FallsThrough(); });
}

bool FallsThrough(Statement const &last)
{
    if (auto *block = std::get_if<Block const *>(&last)) {
        return (*block)->FallsThrough();
    }
    if (auto *label = std::get_if<Labelled const *>(&last)) {
        return (*label)->hasBreak || (*label)->body.FallsThrough();
    }
    if (auto *loop = std::get_if<Loop const *>(&last)) {
        return (*loop)->FallsThrough();
    }
    if (auto *selection = std::get_if<Switch const *>(&last)) {
        return (*selection)->FallsThrough();
    }
    if (auto *region = std::get_if<Try const *>(&last)) {
        return (*region)->FallsThrough();
    }
    if (auto *branch = std::get_if<If const *>(&last)) {
        return !(*branch)->condition.NeverCompletes() &&
               ((*branch)->consequent.FallsThrough() || (*branch)->alternate.FallsThrough());
    }
    if (auto *step = std::get_if<Evaluate>(&last)) {
        return !step->value->Type()->IsNeverType();
    }
    return !std::holds_alternative<Return>(last) && !std::holds_alternative<Throw>(last) &&
           !std::holds_alternative<Jump>(last);
}

bool Block::FallsThrough() const
{
    return std::all_of(statements.begin(), statements.end(), tir::FallsThrough);
}

bool HasUninhabitedParameter(checker::TypeRelation *relation, checker::Signature const *signature)
{
    auto *never = relation->GetChecker()->GlobalNeverType();
    auto const &parameters = signature->Params();
    return std::any_of(parameters.begin(), parameters.end(),
                       [&](auto *parameter) { return relation->IsSubtypeOf(parameter->TsType(), never); });
}

void ResolveAllocation(public_lib::Context *context, Value const &allocation, Value const *implementation)
{
    ES2PANDA_ASSERT(std::holds_alternative<ClosureAllocation>(allocation.operation) ||
                    std::holds_alternative<ObjectLiteral>(allocation.operation));
    ES2PANDA_ASSERT(implementation != nullptr && implementation->origin == allocation.origin);
    [[maybe_unused]] auto const inserted = context->loweredAllocations.emplace(&allocation, implementation);
    ES2PANDA_ASSERT(inserted.second);
}

void InstallBody(public_lib::Context *context, ir::ScriptFunction *function, Block &&code)
{
    auto *source = function->Body() == nullptr ? nullptr : function->Body()->AsBlockStatement();
    auto *body = context->Allocator()->New<Body>(source, std::move(code));
    [[maybe_unused]] auto const inserted = context->bodies.emplace(function, body);
    ES2PANDA_ASSERT(inserted.second);
    if (source == nullptr) {
        context->GetChecker()->Binder()->RegisterFunction(function);
    } else {
        function->SetBody(nullptr);
    }
}

static bool VerifySwitch(checker::TypeRelation *relation, ir::ScriptFunction const *function, Switch const &selection,
                         Locals locals, ControlTargets &targets)
{
    if (selection.origin == nullptr || selection.scope == nullptr ||
        !std::holds_alternative<varbinder::LocalVariable *>(selection.discriminant.destination) ||
        !VerifyEvaluation(relation, function, locals, selection.discriminant, selection.scope) ||
        !targets.jumps.emplace(selection.origin, JumpTarget {selection.hasBreak, false}).second) {
        return false;
    }
    bool hasDefault = false;
    for (auto const &clause : selection.cases) {
        if (clause.miss) {
            if (!VerifyCondition(relation, function, locals, *clause.miss)) {
                return false;
            }
        } else if (std::exchange(hasDefault, true)) {
            return false;
        }
    }
    // Case tests cannot see declarations from the bodies. The bodies
    // themselves share one lexical scope across fallthrough edges.
    for (auto const &clause : selection.cases) {
        if (clause.origin == nullptr || clause.body.scope != selection.scope ||
            !VerifyStatements(relation, function, clause.body, locals, targets)) {
            return false;
        }
    }
    targets.jumps.erase(selection.origin);
    return !hasDefault || selection.exhaustive;
}

static bool VerifyBlock(checker::TypeRelation *relation, ir::ScriptFunction const *function, Block const &block,
                        Locals &locals, ControlTargets &targets)
{
    auto const outerCount = locals.size();
    if (!VerifyStatements(relation, function, block, locals, targets)) {
        return false;
    }
    if (locals.size() != outerCount) {
        for (auto const &operation : block.statements) {
            if (auto *eval = std::get_if<Evaluate>(&operation)) {
                if (auto *local = std::get_if<varbinder::LocalVariable *>(&eval->destination)) {
                    locals.erase(*local);
                }
            }
        }
    }
    return true;
}

static bool VerifyTry(checker::TypeRelation *relation, ir::ScriptFunction const *function, Try const &region,
                      Locals &locals, ControlTargets &targets)
{
    if (region.origin == nullptr || (region.handlers.empty() && !region.finalizer) ||
        !VerifyBlock(relation, function, region.body, locals, targets)) {
        return false;
    }
    auto *error = relation->GetChecker()->GlobalBuiltinThrowableType();
    for (auto const &handler : region.handlers) {
        if (handler.origin == nullptr || handler.binding == nullptr || handler.type == nullptr ||
            !handler.type->IsObjectType() || !Fits(relation, handler.type, error) ||
            !Fits(relation, handler.type, handler.binding->TsType()) || !locals.insert(handler.binding).second ||
            !VerifyBlock(relation, function, handler.body, locals, targets)) {
            return false;
        }
        locals.erase(handler.binding);
    }
    return !region.finalizer || VerifyBlock(relation, function, *region.finalizer, locals, targets);
}

static bool VerifyStatements(checker::TypeRelation *relation, ir::ScriptFunction const *function, Block const &block,
                             Locals &locals, ControlTargets &targets)
{
    for (auto const &operation : block.statements) {
        if (auto *nested = std::get_if<Block const *>(&operation)) {
            if (*nested == nullptr || !VerifyBlock(relation, function, **nested, locals, targets)) {
                return false;
            }
            continue;
        }
        if (auto *label = std::get_if<Labelled const *>(&operation)) {
            if (*label == nullptr || (*label)->origin == nullptr || !(*label)->origin->IsLabelledStatement() ||
                !targets.jumps.emplace((*label)->origin, JumpTarget {(*label)->hasBreak, false}).second ||
                !VerifyBlock(relation, function, (*label)->body, locals, targets)) {
                return false;
            }
            targets.jumps.erase((*label)->origin);
            continue;
        }
        if (auto *loop = std::get_if<Loop const *>(&operation)) {
            if (*loop == nullptr || (*loop)->origin == nullptr ||
                !targets.jumps.emplace((*loop)->origin, JumpTarget {(*loop)->hasBreak, true}).second ||
                ((*loop)->test == Loop::Test::AFTER_BODY && (*loop)->update != nullptr) ||
                ((*loop)->condition && !VerifyCondition(relation, function, locals, *(*loop)->condition)) ||
                ((*loop)->update != nullptr && !VerifyValue(relation, function, locals, *(*loop)->update)) ||
                !VerifyBlock(relation, function, (*loop)->body, locals, targets)) {
                return false;
            }
            targets.jumps.erase((*loop)->origin);
            continue;
        }
        if (auto *selection = std::get_if<Switch const *>(&operation)) {
            if (*selection == nullptr || !VerifySwitch(relation, function, **selection, locals, targets)) {
                return false;
            }
            continue;
        }
        if (auto *region = std::get_if<Try const *>(&operation)) {
            if (*region == nullptr || !VerifyTry(relation, function, **region, locals, targets)) {
                return false;
            }
            continue;
        }
        if (auto *jump = std::get_if<Jump>(&operation)) {
            auto target = targets.jumps.find(jump->target);
            if (jump->origin == nullptr || target == targets.jumps.end() ||
                !(jump->kind == Jump::Kind::BREAK ? target->second.hasBreak : target->second.canContinue)) {
                return false;
            }
            continue;
        }
        if (auto *branch = std::get_if<If const *>(&operation)) {
            // Neither arm can publish its declarations to its sibling or to the join.
            if (*branch == nullptr || !VerifyCondition(relation, function, locals, (*branch)->condition) ||
                !VerifyBlock(relation, function, (*branch)->consequent, locals, targets) ||
                !VerifyBlock(relation, function, (*branch)->alternate, locals, targets)) {
                return false;
            }
            continue;
        }
        if (auto *ret = std::get_if<Return>(&operation)) {
            auto *type = targets.returnType;
            if (type == nullptr || ret->origin == nullptr ||
                (ret->resultEscapes && ret->value == nullptr && !function->IsDeclaredAsync() && !type->IsVoidType()) ||
                (ret->value != nullptr &&
                 (!VerifyValue(relation, function, locals, *ret->value) ||
                  (ret->resultEscapes && !type->IsVoidType() && !Fits(relation, ret->value->Type(), type))))) {
                return false;
            }
            continue;
        }
        if (auto *thrown = std::get_if<Throw>(&operation)) {
            auto *type = relation->GetChecker()->GlobalBuiltinThrowableType();
            if (thrown->origin == nullptr || thrown->value == nullptr ||
                !VerifyValue(relation, function, locals, *thrown->value) ||
                !Fits(relation, thrown->value->Type(), type)) {
                return false;
            }
            continue;
        }
        if (auto *init = std::get_if<InitializeField>(&operation)) {
            bool const isStatic = function->IsStaticBlock();
            if (targets.returnType == nullptr || (!isStatic && !function->IsConstructor()) || init->field == nullptr ||
                init->field->HasAnyModifier(ir::ModifierFlags::STATIC) != isStatic ||
                init->field->Parent() != function->Signature()->Owner()->GetDeclNode()) {
                return false;
            }
            auto *slot = init->field->TsType();
            if (slot == nullptr) {
                return false;
            }
            bool const needsStore =
                isStatic || init->field->Value() != nullptr ||
                (slot->IsReferenceType() && !init->field->HasAnyModifier(ir::ModifierFlags::OVERRIDE));
            if ((init->value != nullptr) != needsStore ||
                (needsStore && (!VerifyValue(relation, function, locals, *init->value) ||
                                !Fits(relation, init->value->Type(), slot)))) {
                return false;
            }
            continue;
        }
        if (!VerifyEvaluation(relation, function, locals, std::get<Evaluate>(operation), block.scope)) {
            return false;
        }
    }
    return true;
}

static bool VerifyConstructor(ir::ScriptFunction const *function, Block const &code)
{
    auto *owner = function->Signature()->Owner();
    auto const &members = owner->GetDeclNode()->AsClassDefinition()->Body();
    auto next = members.begin();
    auto skipOtherMembers = [&] {
        while (next != members.end() &&
               (!(*next)->IsClassProperty() || (*next)->HasAnyModifier(ir::ModifierFlags::STATIC))) {
            ++next;
        }
    };
    skipOtherMembers();
    bool initialized = owner->SuperType() == nullptr;
    for (auto const &statement : code.statements) {
        if (auto *init = std::get_if<InitializeField>(&statement)) {
            if (!initialized || next == members.end() || *next != init->field) {
                return false;
            }
            ++next;
            skipOtherMembers();
            continue;
        }
        if (initialized && next != members.end()) {
            return false;
        }
        auto *eval = std::get_if<Evaluate>(&statement);
        auto *call = eval == nullptr ? nullptr : std::get_if<Call>(&eval->value->operation);
        if (call == nullptr || call->site.kind != CallSite::Kind::DIRECT ||
            !call->site.target->Function()->IsConstructor()) {
            continue;
        }
        if (initialized) {
            return false;
        }
        auto *target = call->site.target->Owner()->GetConstOriginalBaseType();
        if (target == owner->GetConstOriginalBaseType()) {
            next = members.end();  // this() initializes the same instance.
        } else if (target != owner->SuperType()->GetConstOriginalBaseType()) {
            return false;
        }
        initialized = true;
    }
    return initialized && next == members.end();
}

bool VerifyBody(checker::TypeRelation *relation, ir::ScriptFunction const *function, Block const &code)
{
    Locals locals;
    auto *result =
        function->IsDeclaredAsync() ? relation->GetChecker()->GlobalAnyType() : function->Signature()->ReturnType();
    ControlTargets targets {result, {}};
    if (code.scope != function->Scope() || !VerifyBlock(relation, function, code, locals, targets)) {
        return false;
    }
    if (HasUninhabitedParameter(relation, function->Signature())) {
        // An impossible entry traps before executing any initializer or handler.
        auto const &statements = code.statements;
        auto *entry = statements.size() == 1U ? std::get_if<Evaluate>(&statements.front()) : nullptr;
        return entry != nullptr && std::holds_alternative<Trap>(entry->value->operation);
    }
    return (!function->IsConstructor() || VerifyConstructor(function, code)) &&
           (function->IsDeclaredAsync() || function->Signature()->ReturnType()->IsVoidType() || !code.FallsThrough());
}

}  // namespace ark::es2panda::tir
