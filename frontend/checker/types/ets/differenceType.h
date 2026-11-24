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

#ifndef ES2PANDA_CHECKER_TYPES_DIFFERENCE_TYPE_H
#define ES2PANDA_CHECKER_TYPES_DIFFERENCE_TYPE_H

#include "checker/types/type.h"

namespace ark::es2panda::checker {
// Exact source-level subtraction A - B. Both operands remain symbolic: a bound
// provides a read obligation, never a replacement for its binder's membership.
class DifferenceType final : public Type {
public:
    DifferenceType(GlobalTypeContext const &types, Type *minuend, Type *subtrahend)
        : Type(types, TypeFlag::DIFFERENCE), minuend_(minuend), subtrahend_(subtrahend)
    {
        CheckDomain(minuend);
        CheckDomain(subtrahend);
    }

    Type *Minuend() const noexcept
    {
        return minuend_;
    }

    Type *Subtrahend() const noexcept
    {
        return subtrahend_;
    }

    Type *Substitute(TypeRelation *relation, Substitution const *substitution) override;
    void Iterate(TypeTraverser const &visitor) const override;

private:
    Type *const minuend_;
    Type *const subtrahend_;
};
}  // namespace ark::es2panda::checker
#endif
