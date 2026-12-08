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

#include <cstddef>
#include <optional>
#include <utility>
#include <vector>

namespace ark::es2panda::ir {
class SwitchCaseStatement;
class SwitchStatement;
}

namespace ark::es2panda::checker {

// Persistent, immutable initialization equations. The checking arena owns the
// nodes; snapshots retain a prefix, and joins retain their common ancestor.
struct ConditionAlias final {
    ConditionAlias(varbinder::Variable const *target, ir::Expression const *value,
                   varbinder::Variable const *valueOrigin, ConditionAlias const *parent,
                   ConditionAlias const *olderBinding);

    varbinder::Variable const *const variable;
    ir::Expression const *const initializer;
    varbinder::Variable const *const origin;
    ConditionAlias const *const previous;
    ConditionAlias const *const previousBinding;
    size_t const depth;
};

// Upper bounds on the values of local bindings after a checked predicate.
// Read the completed operand types. The caller's current checking position
// may have different local values from those at this predicate.
std::vector<std::pair<varbinder::Variable const *, Type *>> GetConditionTypeBounds(
    Checker *checker, ir::Expression const *expression, bool value);

bool HasOnlyLiteralCases(ir::SwitchStatement const *statement);
bool HasDistinctStringCases(Checker *checker, ir::SwitchStatement const *statement, Type const *type);
std::pair<varbinder::Variable const *, Type *> GetLiteralCaseMatch(Checker *checker,
                                                                   ir::Expression const *discriminant, Type *label);
varbinder::Variable const *SwitchSubject(ir::Expression const *value);
void ApplyCaseMiss(Checker *checker, ir::Expression const *value, Type *tested);

struct SwitchRefinements {
    struct Case {
        ir::SwitchCaseStatement const *clause;
        Type *matched;
        Type *missed;
    };

    varbinder::Variable const *binding {nullptr};
    bool distinctStrings {false};
    std::vector<Case> cases;
};

SwitchRefinements GetSwitchTypeBounds(Checker *checker, ir::SwitchStatement const *statement, bool includesUnmatched);

void ApplyConditionObservations(Checker *checker, Span<ConditionObservation const> observations);
// Complete a checked predicate once in its execution context. Later graph and
// lowering consumers read the expression's evidence without consulting live flow.
void RecordConditionValue(Checker *checker, ir::Expression *expression);
// Counterfactual predicate covers for a disposable, unselected source arm only.
void ApplyDiagnosticConditionRefinements(Checker *checker, ir::Expression *expression, bool value);
// Ordinary source initialization only; a lazy initializer type query is not an execution.
void RecordInitializedAlias(Checker *checker, varbinder::Variable const *variable, ir::Expression const *initializer);
varbinder::Variable const *GetRefinementOrigin(FlowState const &state, varbinder::Variable const *variable);
}  // namespace ark::es2panda::checker

#endif
