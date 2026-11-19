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
                              const util::DiagnosticMessageParams &params, const CastingContext::ConstructorData &data)
{
    auto *source = data.source;
    auto *target = data.target;
    if ((source->IsStringEnumType() && target->IsStringType()) ||
        (source->IsNumericEnumType() && (target->HasTypeFlag(TypeFlag::NUMERIC) || target->IsBuiltinNumeric()))) {
        relation->GetChecker()->LogError(diagnostic::ENUM_CONVERSION_ERROR_TO, {source, target, target}, data.pos);
    } else if ((target->IsStringEnumType() && source->IsStringType()) ||
               (target->IsNumericEnumType() && (source->IsIntType() || source->IsBuiltinNumeric()))) {
        relation->GetChecker()->LogError(diagnostic::ENUM_CONVERSION_ERROR_FROM, {source, target}, data.pos);
    } else {
        relation->GetChecker()->LogError(kind, params, data.pos);
    }
}

CastingContext::CastingContext(TypeRelation *relation, const diagnostic::DiagnosticKind &diagKind,
                               const util::DiagnosticMessageParams &list, ConstructorData &&data)
{
    auto result = relation->GetCastResult(data.source, data.target);
    castable_ = result != TypeRelation::CastResult::INVALID && result != TypeRelation::CastResult::AMBIGUOUS;
    uncheckedCast_ = result == TypeRelation::CastResult::TRIVIAL || result == TypeRelation::CastResult::UNCHECKED;
    trivialCast_ = result == TypeRelation::CastResult::TRIVIAL;
    if (result == TypeRelation::CastResult::AMBIGUOUS) {
        relation->GetChecker()->LogError(diagnostic::AMBIGUOUS_UNION_TYPE_OP, {}, data.pos);
    } else if (!castable_) {
        ReportInvalidCast(relation, diagKind, list, data);
    } else if (trivialCast_) {
        auto *assertion = data.node->Parent();
        // Generated representation adapters still undergo the ordinary cast
        // check; their explicit origin distinguishes them from written source
        // assertions for this optional diagnostic.
        bool generated = assertion != nullptr && assertion->IsTSAsExpression() && assertion->OriginalNode() != nullptr;
        if (!generated && !data.node->IsArrayExpression() && !data.node->IsObjectExpression() &&
            !data.node->IsLiteral() && relation->GetChecker()->IsCheckingSource() &&
            !compiler::IsSyntheticIdentifier(data.node)) {
            relation->GetChecker()->LogError(diagnostic::TRIVIAL_CAST, {}, data.pos);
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
