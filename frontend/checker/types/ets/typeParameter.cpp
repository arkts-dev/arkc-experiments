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

#include "typeParameter.h"
#include "checker/typeContext.h"

#include "ir/ts/tsTypeParameter.h"
#include "ir/expressions/identifier.h"

namespace ark::es2panda::checker {

Type *TypeParameter::Substitute([[maybe_unused]] TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    if (auto repl = substitution->find(GetOriginal()); repl != substitution->end()) {
        ES2PANDA_ASSERT(repl->second->IsReferenceType());
        auto *replacement = repl->second;
        // This annotation belongs to a use of the logical parameter. Even an
        // identity substitution must retain that use; returning its declaration
        // here silently loses the variance exemption in FunctionR rest inputs.
        if (replacement == GetOriginal()) {
            return this;
        }
        if (AllowsUnsafeVariance() && replacement->IsTypeParameter() &&
            !replacement->AsTypeParameter()->AllowsUnsafeVariance()) {
            return Domain().Allocator()->New<TypeParameter>(Domain(), replacement->AsTypeParameter(), true);
        }
        return replacement;
    }
    return this;
}

util::StringView const &TypeParameter::Name() const noexcept
{
    return GetDeclNode()->Name()->Name();
}

void TypeParameter::Iterate(const TypeTraverser &func) const
{
    func(GetConstraintType());
    func(GetDefaultType());
}
}  // namespace ark::es2panda::checker
