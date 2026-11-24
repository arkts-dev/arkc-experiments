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

#include "checker/checkerContext.h"

#include <optional>

namespace ark::es2panda::checker {
// Conservative binding refinements for the legacy structured flow traversal.
// These do not retain aliases, value versions or cross-binding correlations.
SmartCastTypes GetConditionRefinements(Checker *checker, ir::Expression *expression);
std::optional<SmartCastTuple> GetEqualityRefinement(Checker *checker, ir::Expression *value, Type *tested, bool strict,
                                                    AssignedVariables const &changed);
}  // namespace ark::es2panda::checker

#endif
