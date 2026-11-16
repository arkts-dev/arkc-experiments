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

#include "awaitedType.h"

#include "checker/checker.h"

namespace ark::es2panda::checker {
void AwaitedType::ToString(std::stringstream &ss, bool precise) const
{
    ss << "Awaited<";
    GetUnderlying()->ToString(ss, precise);
    ss << ">";
}

bool AwaitedType::Identical(TypeRelation *relation, Type *other)
{
    return other->IsAwaitedType() && relation->IsIdenticalTo(GetUnderlying(), other->AsAwaitedType()->GetUnderlying());
}

AwaitedType *AwaitedType::Instantiate([[maybe_unused]] ArenaAllocator *allocator,
                                      [[maybe_unused]] TypeRelation *relation,
                                      [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return allocator->New<AwaitedType>(
        Domain(), GetUnderlying()->Instantiate(allocator, relation, globalTypes)->AsTypeParameter());
}

Type *AwaitedType::Substitute([[maybe_unused]] TypeRelation *relation, const Substitution *substitution)
{
    auto *substituted = GetUnderlying()->Substitute(relation, substitution);
    auto *checker = relation->GetChecker();
    if (substituted == GetUnderlying()) {
        return this;
    }

    return checker->HandleAwaitedUtilityType(substituted);
}

void AwaitedType::ToAssemblerType(std::stringstream &ss) const
{
    GetUnderlying()->ToAssemblerTypeWithRank(ss);
}

void AwaitedType::ToDebugInfoType(std::stringstream &ss) const
{
    GetUnderlying()->ToDebugInfoType(ss);
}

void AwaitedType::Iterate(const TypeTraverser &func) const
{
    func(tparam_);
}

}  // namespace ark::es2panda::checker
