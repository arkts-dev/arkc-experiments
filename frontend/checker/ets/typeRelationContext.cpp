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

#include "typeRelationContext.h"

#include <algorithm>
#include "checker/checker.h"
#include "ir/expression.h"
#include "ir/expressions/conditionalExpression.h"

#include "checker/types/type.h"

namespace ark::es2panda::checker {

TypeRelationContext::TypeRelationContext(TypeRelation *relation, TypeRelationFlag flags)
    : relation_(relation), flags_(relation->flags_)
{
    relation_->flags_ = flags;
}

TypeRelationContext::~TypeRelationContext()
{
    relation_->flags_ = flags_;
}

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

// Both contexts share the conversion sequence; invocation additionally permits widening
// after unboxing a reference source. These are conversions, not subtype facts.
static AssignmentResult CheckConversion(TypeRelation *relation, Type *source, Type *target, bool isInvocation)
{
    auto result = relation->Assign(source, target);
    if (result.kind != AssignmentKind::REJECTED) {
        return result;
    }
    result = relation->CheckBoxedPrimitiveConversion(target, source);
    if (result.kind != AssignmentKind::REJECTED) {
        return result;
    }
    auto *checker = relation->GetChecker();
    if (source->IsObjectType() && !target->IsObjectType()) {
        return isInvocation ? checker->CheckUnboxedSourceTypeWithWideningAssignable(relation, source, target)
                            : checker->CheckUnboxedTypesAssignable(relation, source, target);
    }
    return target->IsObjectType() ? checker->CheckBoxedSourceTypeAssignable(relation, source, target)
                                  : AssignmentKind::REJECTED;
}

static void ApplyEnumConversions(TypeRelation *relation, ir::Expression *node, const AssignmentResult &result)
{
    if (node == nullptr || result.enumValues.empty()) {
        return;
    }
    if (std::any_of(result.enumValues.begin(), result.enumValues.end(),
                    [&](auto *type) { return relation->IsIdenticalTo(type, node->TsType()); })) {
        node->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        return;
    }
    if (node->IsConditionalExpression()) {
        ApplyEnumConversions(relation, node->AsConditionalExpression()->Consequent(), result);
        ApplyEnumConversions(relation, node->AsConditionalExpression()->Alternate(), result);
    }
}

AssignmentContext::AssignmentContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos, std::optional<util::DiagnosticWithParams> diag,
                                     TypeRelationFlag flags)
{
    ES2PANDA_ASSERT(target != nullptr);
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(source != nullptr);
    TypeRelationContext const context(relation, TypeRelationFlag::IN_ASSIGNMENT_CONTEXT | flags);
    auto *checker = relation->GetChecker();
    if (util::Helpers::IsArrayType(target) && node->IsArrayExpression()) {
        assignable_ = checker->ValidateArrayTypeInitializerByElement(node->AsArrayExpression(), target);
        return;
    }

    auto result = CheckConversion(relation, source, target, false);
    assignable_ = result.kind == AssignmentKind::ACCEPTED;
    if (assignable_) {
        ApplyEnumConversions(relation, node, result);
    } else if (diag.has_value()) {
        if (result.kind == AssignmentKind::AMBIGUOUS) {
            relation->RaiseError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, pos);
        } else {
            relation->RaiseError(diag->kind, diag->params, pos);
        }
    }
}

InvocationContext::InvocationContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos,
                                     const std::optional<util::DiagnosticWithParams> &diag,
                                     TypeRelationFlag initialFlags)
{
    TypeRelationContext const context(relation, initialFlags);
    auto result = CheckConversion(relation, source, target, true);
    invocable_ = result.kind == AssignmentKind::ACCEPTED;
    if (invocable_) {
        ApplyEnumConversions(relation, node, result);
    } else if (diag.has_value()) {
        if (result.kind == AssignmentKind::AMBIGUOUS) {
            relation->RaiseError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, pos);
        } else {
            relation->RaiseError(diag->kind, diag->params, pos);
        }
    }
}

static void CheckInstantiationConstraints(Checker *checker, ArenaVector<Type *> const &typeParams,
                                          const Substitution *substitution, lexer::SourcePosition pos)
{
    auto relation = checker->Relation();

    for (auto const type : typeParams) {
        if (!type->IsTypeParameter()) {
            continue;
        }
        auto typeParam = type->AsTypeParameter();
        auto typeArg = typeParam->Substitute(relation, substitution);
        if (typeArg->IsTypeError()) {
            continue;
        }
        ES2PANDA_ASSERT(typeArg->IsReferenceType());
        auto constraint = typeParam->GetConstraintType()->Substitute(relation, substitution);
        if (!relation->IsSupertypeOf(constraint, typeArg)) {
            checker->LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING, {typeArg, constraint}, pos);
        }
    }
}

void ConstraintCheckScope::TryCheckConstraints()
{
    if (ReleaseConstraints(checker_, isheld_)) {
        auto &records = checker_->PendingConstraintCheckRecords();
        for (auto const &[typeParams, substitution, pos] : records) {
            CheckInstantiationConstraints(checker_, *typeParams, &substitution, pos);
        }
        records.clear();
    }
}

}  // namespace ark::es2panda::checker
