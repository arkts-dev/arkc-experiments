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
#include "checker/checker.h"
#include "ir/expression.h"

#include "checker/types/type.h"

namespace ark::es2panda::checker {

TypeRelationContext::TypeRelationContext(TypeRelation *relation, ir::Expression *node, TypeRelationFlag flags)
    : relation_(relation), flags_(relation->flags_), result_(relation->result_), node_(relation->node_)
{
    relation_->node_ = node;
    relation_->flags_ = flags;
    relation_->Result(false);
}

TypeRelationContext::~TypeRelationContext()
{
    relation_->node_ = node_;
    relation_->flags_ = flags_;
    relation_->result_ = result_;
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
static bool CheckConversion(TypeRelation *relation, Type *source, Type *target, bool isInvocation)
{
    auto *checker = relation->GetChecker();
    if (!relation->IsAssignableTo(source, target)) {
        if (relation->IsLegalBoxedPrimitiveConversion(target, source)) {
            relation->Result(true);
        }
        if (!relation->IsTrue() && source->IsObjectType() && !target->IsObjectType()) {
            if (isInvocation) {
                checker->CheckUnboxedSourceTypeWithWideningAssignable(relation, source, target);
            } else {
                checker->CheckUnboxedTypesAssignable(relation, source, target);
            }
        }
        if (target->IsObjectType() && !relation->IsTrue()) {
            checker->CheckBoxedSourceTypeAssignable(relation, source, target);
        }
    }
    return relation->IsTrue();
}

AssignmentContext::AssignmentContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos, std::optional<util::DiagnosticWithParams> diag,
                                     TypeRelationFlag flags)
{
    ES2PANDA_ASSERT(target != nullptr);
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(source != nullptr);
    TypeRelationContext const context(relation, node, TypeRelationFlag::IN_ASSIGNMENT_CONTEXT | flags);
    auto *checker = relation->GetChecker();
    if (util::Helpers::IsArrayType(target) && node->IsArrayExpression()) {
        assignable_ = checker->ValidateArrayTypeInitializerByElement(node->AsArrayExpression(), target);
        return;
    }

    assignable_ = CheckConversion(relation, source, target, false);
    if (!assignable_ && diag.has_value()) {
        relation->RaiseError(diag->kind, diag->params, pos);
    }
}

InvocationContext::InvocationContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos,
                                     const std::optional<util::DiagnosticWithParams> &diag,
                                     TypeRelationFlag initialFlags)
{
    TypeRelationContext const context(relation, node, initialFlags);
    invocable_ = CheckConversion(relation, source, target, true);
    if (!invocable_ && diag.has_value()) {
        relation->RaiseError(diag->kind, diag->params, pos);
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
