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

#ifndef ES2PANDA_CHECKER_TYPES_ARROW_TYPE_H
#define ES2PANDA_CHECKER_TYPES_ARROW_TYPE_H

#include "checker/types/type.h"
#include "checker/types/signature.h"

namespace ark::es2panda::checker {

class ArrowType final : public Type {
public:
    ArrowType(const GlobalTypeContext &types, Signature const *signature);

    Signature const *ArrowSignature() const noexcept
    {
        return &signature_;
    }

    void Iterate(const TypeTraverser &func) const override;

    ArrowType *Substitute(TypeRelation *relation, const Substitution *substitution) override;

private:
    const Signature signature_;
};

}  // namespace ark::es2panda::checker
#endif
