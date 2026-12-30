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
#include "checker/ets/typeRelationContext.h"
#include "checker/iteration.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/typeCheckRootContext.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "util/helpers.h"

#include <utility>
#include <variant>

namespace ark::es2panda::checker {

static bool ReleaseConstraints(Checker *checker, bool &isHeld)
{
    ES2PANDA_ASSERT(isHeld);
    isHeld = false;
    return --checker->ConstraintCheckScopesCount() == 0;
}

ConstraintCheckScope::ConstraintCheckScope(Checker *checker) : checker_(checker), isheld_(true)
{
    size_t &counter = checker_->ConstraintCheckScopesCount();
    ES2PANDA_ASSERT(counter != 0 || checker_->PendingConstraintCheckRecords().empty());
    counter++;
}

ConstraintCheckScope::~ConstraintCheckScope()
{
    if (isheld_) {
        ReleaseConstraints(checker_, isheld_);
    }
}

// A contextual conversion can be applied independently in conditional branches.
// A union-valued variable has no such control-flow conversion in the existing
// lowering. Keep that distinction in expression checking, outside type judgments.
AssignmentResult GetExpressionAssignmentResult(TypeRelation *relation, ir::Expression *node, Type const *source,
                                               Type const *target)
{
    auto result = relation->GetAssignmentResult(source, target);
    if (result == AssignmentResult::ACCEPTED && node != nullptr && source != target) {
        auto *checker = relation->GetChecker();
        auto *destination = checker->MaybeUnboxType(target);
        if (destination->IsFloatType() || destination->IsDoubleType()) {
            auto number = checker->ConstantNumber(node);
            if (number && number->IsInteger() &&
                !(destination->IsFloatType() ? number->IntegerFitsFloating<float>()
                                             : number->IntegerFitsFloating<double>())) {
                return AssignmentResult::REJECTED;
            }
        }
    }
    if (result != AssignmentResult::REJECTED || node == nullptr) {
        return result;
    }
    if (relation->GetChecker()->CanNarrowConstant(node, target)) {
        return AssignmentResult::ACCEPTED;
    }
    if (!node->IsConditionalExpression()) {
        return result;
    }
    auto accepted = AssignmentResult::ACCEPTED;
    for (auto *operand : GetConditionalValueOperands(relation->GetChecker(), node->AsConditionalExpression())) {
        if (operand == nullptr) {
            continue;
        }
        auto branch = GetExpressionAssignmentResult(relation, operand, operand->TsType(), target);
        if (branch == AssignmentResult::REJECTED) {
            return branch;
        }
        if (branch == AssignmentResult::AMBIGUOUS) {
            accepted = branch;
        }
    }
    return accepted;
}

static bool CheckArrayElementConversions(Checker *checker, ir::ArrayExpression *array, Type *target)
{
    if (target->IsTupleType()) {
        return true;
    }
    auto *elementType = checker->GetElementTypeOfArray(target);
    bool valid = true;
    for (uint32_t index = 0; index < array->Elements().size(); ++index) {
        auto *element = array->Elements()[index];
        auto *type = element->TsType();
        if (type == nullptr) {
            return false;
        }
        if (element->IsSpreadElement()) {
            type = type->IsTupleType() ? util::Helpers::CreateUnionOfTupleConstituentTypes(checker, type->AsTupleType())
                                       : checker->ResolveSpread(type, element).element;
        }
        AssignmentContext conversion(checker->Relation(), element, type, elementType, element->Start(), std::nullopt);
        if (!conversion.IsAssignable()) {
            checker->LogError(diagnostic::ARRAY_ELEMENT_TYPE_MISMATCH, {index, type, elementType}, element->Start());
            valid = false;
        }
    }
    return valid;
}

static std::optional<util::DiagnosticWithParams> CompleteConversionDiagnostic(
    std::optional<util::DiagnosticWithParams> const &diagnostic, Type const *source, Type const *target,
    Type const *from, Type const *to)
{
    if (!diagnostic.has_value()) {
        return std::nullopt;
    }
    util::DiagnosticMessageParams parameters;
    parameters.reserve(diagnostic->params.size());
    for (auto const &parameter : diagnostic->params) {
        auto *type = std::get_if<Type const *const>(&parameter);
        if (type != nullptr && *type == source) {
            parameters.emplace_back(from);
        } else if (type != nullptr && *type == target) {
            parameters.emplace_back(to);
        } else {
            parameters.push_back(parameter);
        }
    }
    return util::DiagnosticWithParams {diagnostic->kind, std::move(parameters)};
}

static bool CheckConversion(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                            lexer::SourcePosition const &pos, std::optional<util::DiagnosticWithParams> const &diag)
{
    auto result = GetExpressionAssignmentResult(relation, node, source, target);
    if (result == AssignmentResult::ACCEPTED) {
        return true;
    }
    // A recovered type can be nested in a callback, tuple or generic argument.
    // The failed conversion still rejects the candidate.
    if (diag && !ContainsTypeError(source) && !ContainsTypeError(target)) {
        if (result == AssignmentResult::AMBIGUOUS) {
            relation->GetChecker()->LogError(diagnostic::AMBIGUOUS_UNION_CONVERSION, {}, pos);
        } else {
            relation->GetChecker()->LogError(diag->kind, diag->params, pos);
        }
    }
    return false;
}

AssignmentContext::AssignmentContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos, std::optional<util::DiagnosticWithParams> diag)
{
    ES2PANDA_ASSERT(target != nullptr);
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(source != nullptr);
    auto *checker = relation->GetChecker();
    if (checker->Analyzer().DeferArgumentCheck(
            source, target, node, [=](Type *from, Type *to, ir::Expression *value) {
                return AssignmentContext {relation, value, from, to, pos,
                                          CompleteConversionDiagnostic(diag, source, target, from, to)}.IsAssignable();
            })) {
        assignable_ = true;
        return;
    }
    if (util::Helpers::IsArrayType(target) && node->IsArrayExpression()) {
        assignable_ = CheckArrayElementConversions(checker, node->AsArrayExpression(), target);
        return;
    }

    assignable_ = CheckConversion(relation, node, source, target, pos, diag);
}

InvocationContext::InvocationContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos,
                                     const std::optional<util::DiagnosticWithParams> &diag)
{
    if (relation->GetChecker()->Analyzer().DeferArgumentCheck(
            source, target, node, [=](Type *from, Type *to, ir::Expression *value) {
                return InvocationContext {relation, value, from, to, pos,
                                          CompleteConversionDiagnostic(diag, source, target, from, to)}.IsInvocable();
            })) {
        invocable_ = true;
        return;
    }
    invocable_ = CheckConversion(relation, node, source, target, pos, diag);
}

static bool CheckInstantiationArgument(Checker *checker, Type *argument, Type *constraint, lexer::SourcePosition pos)
{
    if (argument->IsTypeError() || constraint->IsTypeError()) {
        return true;
    }
    auto *relation = checker->Relation();
    if (relation->IsSubtypeOf(argument, constraint)) {
        return true;
    }
    if (checker->Analyzer().DeferArgumentCheck(
            argument, constraint, nullptr, [checker, pos](Type *from, Type *to, ir::Expression *) {
                return CheckInstantiationArgument(checker, from, to, pos);
            })) {
        return true;
    }
    if (!ContainsTypeError(argument) && !ContainsTypeError(constraint)) {
        checker->LogError(diagnostic::TYPE_ARGUMENT_CONSTRAINT_VIOLATION, {argument, constraint}, pos);
    }
    return false;
}

static void CheckInstantiationConstraints(Checker *checker, ConstraintCheckRecord const &record)
{
    auto *relation = checker->Relation();
    for (size_t index = 0; index < record.typeParams->size(); ++index) {
        auto *type = record.typeParams->at(index);
        if (!type->IsTypeParameter()) {
            continue;
        }
        auto *parameter = type->AsTypeParameter();
        auto *argument = parameter->Substitute(relation, &record.substitution);
        auto *bound = parameter->GetConstraintType();
        if (bound == nullptr) {
            // Invalid declarations can leave their bounds unpublished. The
            // declaration diagnostic remains authoritative; there is no bound
            // to validate and no provisional Any to publish or dereference.
            ES2PANDA_ASSERT(checker->IsAnyError());
            continue;
        }
        auto *constraint = bound->Substitute(relation, &record.substitution);
        auto const pos = record.parameterPositions.empty() ? record.position : record.parameterPositions.at(index);
        CheckInstantiationArgument(checker, argument, constraint, pos);
    }
}

void ConstraintCheckScope::TryCheckConstraints()
{
    if (ReleaseConstraints(checker_, isheld_)) {
        auto &records = checker_->PendingConstraintCheckRecords();
        if (records.empty()) {
            return;
        }
        // Substitution may schedule more checks. Keep the construction barrier
        // held while draining batches, without invalidating the current record.
        auto pending = std::move(records);
        records.clear();
        ConstraintCheckScope construction(checker_);
        while (!pending.empty()) {
            for (auto const &record : pending) {
                CheckInstantiationConstraints(checker_, record);
            }
            pending = std::move(records);
            records.clear();
        }
        construction.TryCheckConstraints();
    }
}

}  // namespace ark::es2panda::checker
