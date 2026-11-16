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

#include "castingContext.h"
#include "checker/ets/typeRelationContext.h"
#include "compiler/lowering/util.h"
#include "checker/checker.h"

namespace ark::es2panda::checker {
static void ReportInvalidCast(TypeRelation *relation, const diagnostic::DiagnosticKind &kind,
                              const util::DiagnosticMessageParams &params,
                              const CastingContext::ConstructorData &data)
{
    auto *source = data.source;
    auto *target = data.target;
    if ((source->IsStringEnumType() && target->IsStringType()) ||
        (source->IsNumericEnumType() && (target->HasTypeFlag(TypeFlag::NUMERIC) || target->IsBuiltinNumeric()))) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_TO, {source, target, target}, data.pos);
    } else if ((target->IsStringEnumType() && source->IsStringType()) ||
               (target->IsNumericEnumType() && (source->IsIntType() || source->IsBuiltinNumeric()))) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_FROM, {source, target}, data.pos);
    } else {
        relation->RaiseError(kind, params, data.pos);
    }
}

CastingContext::CastingContext(TypeRelation *relation, const diagnostic::DiagnosticKind &diagKind,
                               const util::DiagnosticMessageParams &list, ConstructorData &&data)
{
    TypeRelationContext const context(
        relation, data.node, relation->GetTypeRelationFlags() | TypeRelationFlag::IN_CASTING_CONTEXT | data.extraFlags);

    castable_ = relation->IsSupertypeOf(data.target, data.source);
    if (!castable_) {
        auto result = relation->CheckCast(data.source, data.target, true);
        castable_ = TypeRelation::CastAccepted(result);
        uncheckedCast_ = result != TypeRelation::CastResult::CHECKED;
        if (result == TypeRelation::CastResult::AMBIGUOUS) {
            relation->RaiseError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, data.pos);
        } else if (!castable_) {
            ReportInvalidCast(relation, diagKind, list, data);
        }
    } else {
        trivialCast_ = true;
        if (!data.node->IsArrayExpression() && !data.node->IsObjectExpression() && !data.node->IsLiteral() &&
            relation->GetChecker()->IsCheckingSource() &&
            !compiler::IsSyntheticIdentifier(data.node)) {
            relation->RaiseError(diagnostic::TRIVIAL_CAST, {}, data.pos);
        }
    }

}

bool CastingContext::UncheckedCast() const noexcept
{
    return uncheckedCast_;
}

bool CastingContext::TrivialCast() const noexcept
{
    return trivialCast_;
}
}  // namespace ark::es2panda::checker
