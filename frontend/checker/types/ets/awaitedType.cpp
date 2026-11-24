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

// LEGACY AWAITED CONTRACT -- NOT A GENERAL RUNTIME PAYLOAD COMPUTER.
// The inherited frontend treats a declared Promise<T> recursively as Awaited<T>
// and retains other declared values. Await lowering and the VM do more: an
// Object/interface input can contain Promise<null>, and Promise.resolve also
// assimilates PromiseLike implementations. A linked callback's resolveImpl only
// follows actual builtin Promises; a custom Outer<Inner> thenable can yield the
// Inner object even when Inner itself is a thenable for null. Recursively
// applying the same thenable rule therefore produces a FALSE null proof.
//
// There is also an existing Promise<T> constructor contract hole: a subclass of
// Array<T> implementing PromiseLike<null> enters resolve through its Array<T>
// arm, and can fulfill that nominal Promise<Array<T>> with null. Widening just
// Awaited's payload cover breaks valid producers/consumers (for example the
// never-fulfilling Promise.reject<Array<...>> path in Promise.all) without fixing
// the constructor or preserving producer evidence. Generated post-await casts
// may currently turn such fulfilled values into exceptions. Those casts do not
// prove that the raw runtime operation preserves the input's memberships.
//
// Preserve that pre-existing declared contract here until Promise construction,
// resolution/linked-payload stages, rejected producers and await result facts
// are migrated together. Do NOT reuse this helper for cast possibility, general
// intersection, nominal Object promotion or a claim about raw VM fulfillment.
// The subtraction/compound proof machinery is independent of this legacy policy.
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
