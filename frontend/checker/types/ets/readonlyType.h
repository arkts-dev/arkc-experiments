/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_READONLY_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_READONLY_TYPE_H

#include "checker/types/type.h"

namespace ark::es2panda::checker {

// Deferred readonly access for a symbolic source operand.
class ReadonlyType final : public Type {
public:
    explicit ReadonlyType(const GlobalTypeContext &types, Type *underlying)
        : Type(types, TypeFlag::READONLY_TYPE), underlying_(underlying)
    {
        CheckDomain(underlying);
    }

    Type *GetUnderlying() const
    {
        return underlying_;
    }

    Type *Substitute(TypeRelation *relation, const Substitution *substitution) override;

    void Iterate(const TypeTraverser &func) const override;


private:
    Type *const underlying_;
};

}  // namespace ark::es2panda::checker

#endif
