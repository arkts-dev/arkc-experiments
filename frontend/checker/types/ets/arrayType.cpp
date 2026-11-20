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

#include "arrayType.h"
#include "checker/checker.h"
#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker {

Type *ArrayType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    auto *resultElt = element_->Substitute(relation, substitution);

    if (resultElt == element_) {
        return this;
    }

    // NOTE(vpukhov): ValueArrays should not be generic
    return relation->GetChecker()->CreateArrayType(resultElt, IsValueArray(), HasTypeFlag(TypeFlag::READONLY));
}

void ArrayType::Iterate(const TypeTraverser &func) const
{
    func(element_);
}

}  // namespace ark::es2panda::checker
