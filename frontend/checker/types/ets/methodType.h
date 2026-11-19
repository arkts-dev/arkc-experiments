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

#ifndef ES2PANDA_CHECKER_TYPES_METHOD_TYPE_H
#define ES2PANDA_CHECKER_TYPES_METHOD_TYPE_H

#include "checker/types/type.h"
#include "checker/types/signature.h"
#include "ir/base/scriptFunction.h"

namespace ark::es2panda::checker {

class MethodType final : public Type {
public:
    MethodType(const GlobalTypeContext &types, util::StringView name, ArenaVector<Signature const *> &&signatures);

    util::StringView Name() const noexcept
    {
        return name_;
    }

    const ArenaVector<Signature const *> &CallSignatures() const noexcept
    {
        return signatures_;
    }

    bool HasGetter() const;
    bool HasSetter() const;
    bool IsAccessor() const;

    void Iterate(const TypeTraverser &func) const override;

    MethodType *WithAddedSignature(Signature const *signature);
    MethodType *WithSignatures(ArenaVector<Signature const *> &&signatures);

    bool IsExtensionFunctionType() const;
    bool IsExtensionAccessorType() const;

    MethodType *Substitute(TypeRelation *relation, const Substitution *substitution) override;

private:
    const util::StringView name_;
    const ArenaVector<Signature const *> signatures_;
};

}  // namespace ark::es2panda::checker
#endif
