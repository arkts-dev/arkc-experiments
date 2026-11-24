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
#include "checker/typeCheckRootContext.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "ir/expression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "typeRelationContext.h"
#include "util/helpers.h"
#include "varbinder/variable.h"

#include <utility>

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
static AssignmentResult GetExpressionAssignmentResult(TypeRelation *relation, ir::Expression *node, Type *source,
                                                      Type *target)
{
    auto result = relation->GetAssignmentResult(source, target);
    if (result != AssignmentResult::REJECTED || node == nullptr) {
        return result;
    }
    // LEGACY FLOW LIMITATION: the one-type smart-cast slot selects a view for
    // member access. This fallback recovers a separate declaration fact; it is
    // not a general intersection computer or a replacement for a flow overhaul.
    // Flow checking selects a representable view for member access. That view
    // does not revoke membership in the binding's declared type: after testing
    // an unconstrained T against a class, the value still belongs to T. Either
    // established fact can prove assignment, without an intersection type or
    // an implicit conversion inferred from the discarded fact.
    if (node->IsIdentifier()) {
        auto *variable = node->AsIdentifier()->Variable();
        // Declaration bindings for methods have MethodType, while a method
        // reference expression has ArrowType. Only value bindings with an
        // active flow fact can have lost the declaration membership considered here.
        if (variable != nullptr && !variable->TsType()->IsMethodType() && !target->IsMethodType() &&
            relation->GetChecker()->Analyzer().State().GetSmartCast(variable) != nullptr &&
            relation->IsIdenticalTo(source, node->TsType()) && relation->IsSubtypeOf(variable->TsType(), target)) {
            return AssignmentResult::ACCEPTED;
        }
    }
    if (!node->IsConditionalExpression()) {
        return result;
    }
    auto *conditional = node->AsConditionalExpression();
    auto *consequent = conditional->Consequent();
    auto *alternate = conditional->Alternate();
    auto first = GetExpressionAssignmentResult(relation, consequent, consequent->TsType(), target);
    auto second = GetExpressionAssignmentResult(relation, alternate, alternate->TsType(), target);
    if (first == AssignmentResult::REJECTED || second == AssignmentResult::REJECTED)
        return AssignmentResult::REJECTED;
    return first == AssignmentResult::AMBIGUOUS || second == AssignmentResult::AMBIGUOUS ? AssignmentResult::AMBIGUOUS
                                                                                         : AssignmentResult::ACCEPTED;
}

// Expression checking owns the existing lowering annotation. Type judgments
// carry no enum member information or conversion effects.
static void MarkEnumValueExtraction(TypeRelation *relation, ir::Expression *node, Type *target)
{
    if (node == nullptr || node->TsType() == nullptr)
        return;
    if (node->IsConditionalExpression() &&
        relation->GetAssignmentResult(node->TsType(), target) != AssignmentResult::ACCEPTED) {
        auto *conditional = node->AsConditionalExpression();
        MarkEnumValueExtraction(relation, conditional->Consequent(), target);
        MarkEnumValueExtraction(relation, conditional->Alternate(), target);
        return;
    }
    auto *source = relation->GetConversionBound(node->TsType());
    if (source != nullptr && source->IsEnumType() && !relation->IsSubtypeOf(source, target) &&
        relation->GetAssignmentResult(source, target) == AssignmentResult::ACCEPTED) {
        node->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
}

AssignmentContext::AssignmentContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos, std::optional<util::DiagnosticWithParams> diag)
{
    ES2PANDA_ASSERT(target != nullptr);
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(source != nullptr);
    auto *checker = relation->GetChecker();
    // Contextual argument checking gathers requirements while call-local
    // parameters are unresolved. Replay these checks after inference rather
    // than reporting optimistic identity/subtyping facts or caching them.
    auto *conditional = node != nullptr && node->IsConditionalExpression() && source->IsUnionType()
                            ? node->AsConditionalExpression()
                            : nullptr;
    auto *firstType = conditional == nullptr ? nullptr : conditional->Consequent()->TsType();
    auto *secondType = conditional == nullptr ? nullptr : conditional->Alternate()->TsType();
    if (checker->Analyzer().DeferArgumentCheck(source, target, [=](Substitution const &substitution) {
            if (conditional != nullptr) {
                AssignmentContext first {relation,
                                         conditional->Consequent(),
                                         firstType->Substitute(relation, &substitution),
                                         target->Substitute(relation, &substitution),
                                         pos,
                                         diag};
                AssignmentContext second {relation,
                                          conditional->Alternate(),
                                          secondType->Substitute(relation, &substitution),
                                          target->Substitute(relation, &substitution),
                                          pos,
                                          diag};
                return first.IsAssignable() && second.IsAssignable();
            }

            AssignmentContext completed {relation,
                                         node,
                                         source->Substitute(relation, &substitution),
                                         target->Substitute(relation, &substitution),
                                         pos,
                                         diag};
            return completed.IsAssignable();
        })) {
        assignable_ = true;
        return;
    }
    if (util::Helpers::IsArrayType(target) && node->IsArrayExpression()) {
        assignable_ = checker->ValidateArrayTypeInitializerByElement(node->AsArrayExpression(), target);
        return;
    }

    auto result = GetExpressionAssignmentResult(relation, node, source, target);
    assignable_ = result == AssignmentResult::ACCEPTED;
    if (assignable_) {
        MarkEnumValueExtraction(relation, node, target);
    } else if (diag.has_value()) {
        if (result == AssignmentResult::AMBIGUOUS) {
            relation->GetChecker()->LogError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, pos);
        } else {
            relation->GetChecker()->LogError(diag->kind, diag->params, pos);
        }
    }
}

InvocationContext::InvocationContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos,
                                     const std::optional<util::DiagnosticWithParams> &diag)
{
    auto *conditional = node != nullptr && node->IsConditionalExpression() && source->IsUnionType()
                            ? node->AsConditionalExpression()
                            : nullptr;
    auto *firstType = conditional == nullptr ? nullptr : conditional->Consequent()->TsType();
    auto *secondType = conditional == nullptr ? nullptr : conditional->Alternate()->TsType();
    if (relation->GetChecker()->Analyzer().DeferArgumentCheck(source, target, [=](Substitution const &substitution) {
            if (conditional != nullptr) {
                InvocationContext first {relation,
                                         conditional->Consequent(),
                                         firstType->Substitute(relation, &substitution),
                                         target->Substitute(relation, &substitution),
                                         pos,
                                         diag};
                InvocationContext second {relation,
                                          conditional->Alternate(),
                                          secondType->Substitute(relation, &substitution),
                                          target->Substitute(relation, &substitution),
                                          pos,
                                          diag};
                return first.IsInvocable() && second.IsInvocable();
            }

            InvocationContext completed {relation,
                                         node,
                                         source->Substitute(relation, &substitution),
                                         target->Substitute(relation, &substitution),
                                         pos,
                                         diag};
            return completed.IsInvocable();
        })) {
        invocable_ = true;
        return;
    }
    auto result = GetExpressionAssignmentResult(relation, node, source, target);
    invocable_ = result == AssignmentResult::ACCEPTED;
    if (invocable_) {
        MarkEnumValueExtraction(relation, node, target);
    } else if (diag.has_value()) {
        if (result == AssignmentResult::AMBIGUOUS) {
            relation->GetChecker()->LogError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, pos);
        } else {
            relation->GetChecker()->LogError(diag->kind, diag->params, pos);
        }
    }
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
            argument, constraint, [checker, argument, constraint, pos](Substitution const &substitution) {
                auto *relation = checker->Relation();
                return CheckInstantiationArgument(checker, argument->Substitute(relation, &substitution),
                                                  constraint->Substitute(relation, &substitution), pos);
            })) {
        return true;
    }
    checker->LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING, {argument, constraint}, pos);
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
