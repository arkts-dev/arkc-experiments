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

    void Iterate(const TypeTraverser &func) const override;

    MethodType *WithAddedSignature(Signature const *signature);
    MethodType *WithSignatures(ArenaVector<Signature const *> &&signatures);

    template <class UnaryPredicate>
    Signature const *FindSpecificSignature(UnaryPredicate predicate) const noexcept
    {
        auto const it = std::find_if(CallSignatures().cbegin(), CallSignatures().cend(), predicate);
        return it != CallSignatures().cend() ? *it : nullptr;
    }

    [[nodiscard]] Signature const *FindGetter() const noexcept
    {
        return FindSpecificSignature([](auto const *const sig) -> bool { return sig->Function()->IsGetter(); });
    }

    [[nodiscard]] Signature const *FindSetter() const noexcept
    {
        return FindSpecificSignature([](auto const *const sig) -> bool { return sig->Function()->IsSetter(); });
    }

    [[nodiscard]] ArenaVector<Signature const *> CollectExtensionAccessorSigs(ArenaAllocator *allocator)
    {
        ES2PANDA_ASSERT(IsExtensionAccessorType());
        ArenaVector<Signature const *> accessorSigs {allocator->Adapter()};
        for (auto s : CallSignatures()) {
            if (s->IsExtensionAccessor()) {
                accessorSigs.push_back(s);
            }
        }
        return accessorSigs;
    }

    bool IsExtensionFunctionType() const;
    bool IsExtensionAccessorType() const;

    MethodType *Substitute(TypeRelation *relation, const Substitution *substitution) override;

private:
    const util::StringView name_;
    const ArenaVector<Signature const *> signatures_;
};

}  // namespace ark::es2panda::checker
#endif
