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
#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker {
TypeCheckRootContext::TypeCheckRootContext(Checker *checker, ArenaAllocator *allocator)
    : analyzer_(checker),
      relation_(std::make_unique<TypeRelation>(checker)),
      expansion_(allocator)
{
}

TypeCheckRootContext::~TypeCheckRootContext() = default;

void TypeCheckRootContext::ResetExecution(Checker *checker)
{
    ES2PANDA_ASSERT(aliasTargetConstruction_ == nullptr && apparentTypesInProgress_.empty());
    builtinsInitialized_ = false;
    analyzer_.Reset();
    relation_ = std::make_unique<TypeRelation>(checker);
    expansion_.Reset();
    typeStack_.clear();
    pendingObjectHeaders_.clear();
    bodyCheck_ = nullptr;
    for (auto &typeCache : cachedUtilityTypes_) {
        typeCache.clear();
    }
    pendingConstraintCheckRecords_.clear();
    constraintCheckScopesCount_ = 0;
}
}  // namespace ark::es2panda::checker
