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

#include "checker/checker.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/type.h"

#include <algorithm>
#include <array>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::checker {

TypeFlag Type::Kind() const noexcept
{
    constexpr auto MODIFIERS = TypeFlag::NUMERIC_ENUM | TypeFlag::STRING_ENUM | TypeFlag::READONLY |
                               TypeFlag::TYPE_ALIAS | TypeFlag::TYPE_ERROR;
    auto kind = static_cast<TypeFlag>(TypeFlags() & ~MODIFIERS);
    ES2PANDA_ASSERT_POS(kind == TypeFlag::NONE || helpers::math::IsPowerOfTwo(kind & ~TypeFlag::NONE),
                        ark::es2panda::GetPositionForDiagnostic());
    return kind;
}

void Type::CheckDomain(const Type *type) const
{
    domain_.CheckType(type);
}

bool Type::IsResizableArrayType() const
{
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_ARRAY);
}

bool Type::IsReadonlyArrayType() const
{
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_READONLY_ARRAY);
}

bool Type::IsStringType() const
{
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_STRING);
}

bool Type::IsBoxedCharType() const
{
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_CHAR);
}

bool Type::IsBigIntType() const
{
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_BIGINT);
}

bool Type::IsBuiltinNumeric() const noexcept
{
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_NUMERIC);
}

Type *Type::AsSuper([[maybe_unused]] Checker *checker, [[maybe_unused]] varbinder::Variable *sourceVar)
{
    return nullptr;
}

Type *Type::Substitute([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] const Substitution *substitution)
{
    return this;
}

bool Type::TypeExpressionContains(TypePredicate const &pred) const
{
    // Bounds and object headers can still be filled in after this query.
    // Deduplicate within this search only. Small type graphs fit in the
    // worklist itself, including cycles through a generic constraint.
    struct Worklist {
        std::array<Type const *, 16> local;
        size_t count {1};
        std::vector<Type const *> overflow;
        std::unordered_set<Type const *> seen;
    } work;
    work.local[0] = this;
    TypeTraverser enqueue = [&work](Type const *child) {
        if (child == nullptr) {
            return;
        }
        if (work.count < work.local.size()) {
            auto end = work.local.begin() + work.count;
            if (std::find(work.local.begin(), end, child) == end) {
                work.local[work.count++] = child;
            }
            return;
        }
        if (work.seen.empty()) {
            work.seen.insert(work.local.begin(), work.local.end());
        }
        if (work.seen.insert(child).second) {
            work.overflow.push_back(child);
        }
    };
    for (size_t i = 0; i < work.count + work.overflow.size(); ++i) {
        auto *type = i < work.count ? work.local[i] : work.overflow[i - work.count];
        if (pred(type)) {
            return true;
        }
        type->Iterate(enqueue);
    }
    return false;
}

bool IsTypeError(Type const *tp)
{
    return tp != nullptr && tp->IsTypeError();
}

bool ContainsTypeError(Type const *type)
{
    return type != nullptr && type->TypeExpressionContains([](checker::Type const *tp) { return tp->IsTypeError(); });
}

}  // namespace ark::es2panda::checker
