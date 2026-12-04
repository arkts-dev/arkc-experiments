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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_AWAITED_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_AWAITED_TYPE_H

#include "checker/types/type.h"

namespace ark::es2panda::checker {
class ObjectType;
// LEGACY declared-Promise projection; see the detailed contract warning in
// awaitedType.cpp. This is not a source-set law for the runtime await operation.
struct LegacyAwaitedInput final {
    enum class Kind { VALUE, PROMISE, ANY, UNKNOWN };
    Kind kind;
    Type *payload {nullptr};
};
LegacyAwaitedInput ClassifyLegacyAwaitedInput(GlobalTypeContext const &types, Type const *type);

class AwaitedType final : public Type {
public:
    AwaitedType() = delete;
    ~AwaitedType() override = default;

    NO_COPY_SEMANTIC(AwaitedType);
    NO_MOVE_SEMANTIC(AwaitedType);

    explicit AwaitedType(const GlobalTypeContext &types, Type *underlying)
        : Type(types, TypeFlag::AWAITED), underlying_(underlying)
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
