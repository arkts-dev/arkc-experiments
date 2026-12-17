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
#include "libarkbase/utils/small_vector.h"

#include <algorithm>
#include <unordered_set>

namespace ark::es2panda::checker {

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
    constexpr size_t INLINE_TYPES = 16;
    SmallVector<Type const *, INLINE_TYPES> types {this};
    std::unordered_set<Type const *> seen;
    TypeTraverser enqueue = [&](Type const *child) {
        if (child == nullptr) {
            return;
        }
        bool fresh = seen.empty() ? std::find(types.begin(), types.end(), child) == types.end()
                                  : seen.insert(child).second;
        if (fresh) {
            types.push_back(child);
            if (types.size() == INLINE_TYPES) {
                seen.insert(types.begin(), types.end());
            }
        }
    };
    for (size_t i = 0; i < types.size(); ++i) {
        if (pred(types[i])) {
            return true;
        }
        types[i]->Iterate(enqueue);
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
