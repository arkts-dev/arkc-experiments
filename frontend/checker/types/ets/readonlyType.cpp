/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

// Generic inference uses this wrapper for symbolic readonly operands.

#include "readonlyType.h"

#include "checker/checker.h"

namespace ark::es2panda::checker {

void ReadonlyType::ToString(std::stringstream &ss, bool precise) const
{
    ss << "Readonly<";
    GetUnderlying()->ToString(ss, precise);
    ss << ">";
}

bool ReadonlyType::Identical(TypeRelation *relation, Type *other)
{
    return other->IsReadonlyType() &&
           relation->IsIdenticalTo(GetUnderlying(), other->AsReadonlyType()->GetUnderlying());
}

Type *ReadonlyType::Substitute([[maybe_unused]] TypeRelation *relation, const Substitution *substitution)
{
    auto *substituted = GetUnderlying()->Substitute(relation, substitution);
    if (substituted == GetUnderlying()) {
        return this;
    }
    return relation->GetChecker()->GetReadonlyType(substituted);
}

void ReadonlyType::ToAssemblerType(std::stringstream &ss) const
{
    GetUnderlying()->ToAssemblerTypeWithRank(ss);
}

void ReadonlyType::ToDebugInfoType(std::stringstream &ss) const
{
    GetUnderlying()->ToDebugInfoType(ss);
}

Type *ReadonlyType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                                [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return allocator->New<ReadonlyType>(Domain(), GetUnderlying());
}

void ReadonlyType::Iterate(const TypeTraverser &func) const
{
    func(tparam_);
}

}  // namespace ark::es2panda::checker
