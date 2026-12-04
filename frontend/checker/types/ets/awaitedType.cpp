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
#include "checker/queryCacheScope.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"

namespace ark::es2panda::checker {

// LEGACY: the declared payload of a builtin Promise determines its Awaited
// type. A custom PromiseLike can settle with a different value when passed
// through a base class. For example, an Array subclass can implement
// PromiseLike<null> and pass null to its callback. The Promise constructor
// accepts this value as Array but the resulting promise fulfills with null.
// Nested custom thenables and builtin promises also settle differently.
// This classifier does not model custom thenable resolution.
LegacyAwaitedInput ClassifyLegacyAwaitedInput(GlobalTypeContext const &types, Type const *type)
{
    if (type == nullptr) {
        QueryCacheScope::MarkIncomplete();
        return {LegacyAwaitedInput::Kind::UNKNOWN};
    }
    if (type->IsAnyType() || type->IsTypeParameter() || type->IsTypeAliasType() || type->IsWildcardType() ||
        type->IsDifferenceType() || type->IsReadonlyType() || type->IsUnionType() || type->IsIntersectionType() ||
        type->IsAwaitedType() || type->IsReturnTypeUtilityType() || type->IsTypeError())
        return {LegacyAwaitedInput::Kind::UNKNOWN};
    // Promise<Any> is an Object. By covariance, Awaited<Object> contains
    // Awaited<Promise<Any>>, which reduces to Any. Preserve the declared
    // operator for diagnostics while using its full range for type queries.
    if (type == types.GlobalTypes()->GlobalObjectType()) {
        return {LegacyAwaitedInput::Kind::ANY};
    }
    if (type->IsObjectType() &&
        type->AsObjectType()->GetConstOriginalBaseType() == types.GlobalTypes()->GlobalPromiseBuiltinType()) {
        auto const &arguments = type->AsObjectType()->TypeArguments();
        if (arguments.size() == 1)
            return {LegacyAwaitedInput::Kind::PROMISE, arguments[0]};
        QueryCacheScope::MarkIncomplete();
        return {LegacyAwaitedInput::Kind::UNKNOWN};
    }
    return {LegacyAwaitedInput::Kind::VALUE};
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

void AwaitedType::Iterate(const TypeTraverser &func) const
{
    func(underlying_);
}

}  // namespace ark::es2panda::checker
