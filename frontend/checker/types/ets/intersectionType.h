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

#ifndef ES2PANDA_CHECKER_TYPES_INTERSECTION_TYPE_H
#define ES2PANDA_CHECKER_TYPES_INTERSECTION_TYPE_H

#include "checker/types/type.h"

namespace ark::es2panda::checker {

// Simultaneous source value facts. No constituent is a guessed overlap or a
// preferred nominal view. Access restrictions remain part of the source facts.
class IntersectionType final : public Type {
public:
    explicit IntersectionType(GlobalTypeContext const &types, ArenaVector<Type *> &&constituents);

    ArenaVector<Type *> const &ConstituentTypes() const noexcept
    {
        return constituents_;
    }

    void Iterate(TypeTraverser const &visitor) const override;
    Type *Substitute(TypeRelation *relation, Substitution const *substitution) override;

private:
    ArenaVector<Type *> const constituents_;
};

}  // namespace ark::es2panda::checker

#endif
