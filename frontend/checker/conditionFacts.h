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

#ifndef ES2PANDA_CHECKER_CONDITION_FACTS_H
#define ES2PANDA_CHECKER_CONDITION_FACTS_H

#include "checker/flowState.h"
#include "libarkbase/utils/span.h"
#include "util/ustring.h"

#include <optional>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class BinaryExpression;
class SwitchStatement;
}

namespace ark::es2panda::checker {

struct TypeofComparison {
    ir::Expression const *operand;
    util::StringView tag;
};

std::optional<TypeofComparison> GetTypeofComparison(ir::BinaryExpression const *binary);

// Upper bounds on the values of local bindings after a checked predicate.
// Read the completed operand types. The caller's current checking position
// may have different local values from those at this predicate.
std::vector<std::pair<varbinder::Variable const *, Type *>> GetConditionTypeBounds(
    Checker *checker, ir::Expression const *expression, bool value);

bool HasOnlyLiteralCases(ir::SwitchStatement const *statement);
Type *GetCaseTypeBound(Checker *checker, ir::Expression const *discriminant, ir::Expression const *label, bool matched);
Type *GetLiteralSwitchMissBound(Checker *checker, ir::SwitchStatement const *statement);
varbinder::Variable const *GetRefinableVariable(Checker *checker, ir::Expression const *value);
void ApplyCaseMiss(Checker *checker, ir::Expression const *value, ir::Expression const *label);

void RefineConditions(Checker *checker, ir::ScriptFunction const *function, FlowFacts &facts,
                      Span<ConditionObservation const> observations);
// A source-type prediction for diagnostics only. It never removes an executable edge.
std::optional<bool> GetKnownComparisonResult(Checker *checker, ir::BinaryExpression *binary);
// Complete a checked predicate once in its execution context. Later graph and
// lowering consumers read the expression's evidence without consulting live flow.
void RecordConditionValue(Checker *checker, ir::Expression *expression);
// Counterfactual predicate covers for a disposable, unselected source arm only.
void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
// An initialized local outside a loop can share an immutable input's value.
varbinder::Variable const *GetRefinementOrigin(Checker *checker, varbinder::Variable const *variable);
ir::Expression const *StableInitializer(Checker *checker, varbinder::Variable const *variable);
}  // namespace ark::es2panda::checker

#endif
