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

#include "nonNullishType.h"

#include "checker/checker.h"

namespace ark::es2panda::checker {

void NonNullishType::ToString(std::stringstream &ss, bool precise) const
{
    ss << "NonNullable<";
    GetUnderlying()->ToString(ss, precise);
    ss << ">";
}

Type *NonNullishType::GetConstraintOrUnderlying() const
{
    if (underlying_->IsTypeParameter()) {
        return underlying_->AsTypeParameter()->GetConstraintType();
    }
    return underlying_;
}

bool NonNullishType::Identical(TypeRelation *relation, Type *other)
{
    return other->IsNonNullishType() &&
           relation->IsIdenticalTo(GetUnderlying(), other->AsNonNullishType()->GetUnderlying());
}

Type *NonNullishType::Substitute([[maybe_unused]] TypeRelation *relation, const Substitution *substitution)
{
    auto *substituted = GetUnderlying()->Substitute(relation, substitution);
    if (substituted == GetUnderlying()) {
        return this;
    }
    return relation->GetChecker()->GetNonNullishType(substituted);
}

void NonNullishType::ToAssemblerType(std::stringstream &ss) const
{
    GetUnderlying()->ToAssemblerTypeWithRank(ss);
}

void NonNullishType::ToDebugInfoType(std::stringstream &ss) const
{
    GetUnderlying()->ToDebugInfoType(ss);
}

Type *NonNullishType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                                  [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return allocator->New<NonNullishType>(Domain(), GetUnderlying());
}

void NonNullishType::Iterate(const TypeTraverser &func) const
{
    func(underlying_);
}

}  // namespace ark::es2panda::checker
