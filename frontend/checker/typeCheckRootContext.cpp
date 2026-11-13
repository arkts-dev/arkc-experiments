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

#include "checker/typeCheckRootContext.h"
#include "checker/checker.h"

namespace ark::es2panda::checker {
TypeCheckRootContext::TypeCheckRootContext(Checker *checker, ArenaAllocator *allocator)
    : context_(checker, CheckerStatus::NO_OPTS),
      relation_(allocator->New<TypeRelation>(checker)),
      expansion_(allocator),
      identicalResults_(allocator),
      assignableResults_(allocator),
      comparableResults_(allocator),
      uncheckedCastableResults_(allocator),
      supertypeResults_(allocator)
{
}

void TypeCheckRootContext::ResetExecution(Checker *checker, ArenaAllocator *allocator)
{
    context_ = CheckerContext(checker, CheckerStatus::NO_OPTS);
    relation_ = allocator->New<TypeRelation>(checker);
    expansion_.Reset();
    identicalResults_.Clear();
    assignableResults_.Clear();
    comparableResults_.Clear();
    uncheckedCastableResults_.Clear();
    supertypeResults_.Clear();
    typeStack_.clear();
    for (auto &typeCache : cachedUtilityTypes_) {
        typeCache.clear();
    }
    pendingConstraintCheckRecords_.clear();
    constraintCheckScopesCount_ = 0;
    elementStack_.clear();
}
}  // namespace ark::es2panda::checker
