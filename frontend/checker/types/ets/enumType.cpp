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

#include "enumType.h"

#include "checker/checker.h"
#include "checker/types/type.h"

namespace ark::es2panda::checker {

EnumType::EnumType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                   util::StringView internalName, ir::AstNode *declNode, ObjectFlags flag,
                   UtilityProjection const *projection, bool readonly, ObjectType *base, Type *annotatedType)
    : ObjectType(types, allocator, name, internalName, declNode, ObjectFlags::CLASS | flag, projection, readonly,
                 (flag & ObjectFlags::NUMERIC_ENUM_OBJECT) != 0 ? TypeFlag::NUMERIC_ENUM : TypeFlag::STRING_ENUM, base),
      enumType_(annotatedType)
{
    CheckDomain(annotatedType);
}

Type *EnumType::Underlying() const
{
    return SuperType()->TypeArguments()[0];
}

[[nodiscard]] bool StringEnumType::CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalBuiltinStringType() != nullptr;
}

[[nodiscard]] bool NumericEnumType::CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalIntBuiltinType() != nullptr;
}

[[nodiscard]] bool NumericEnumType::NonAnnotedHasDouble(Checker *checker) const
{
    ES2PANDA_ASSERT(EnumAnnotedType() == nullptr);
    auto underlyingUnboxed = checker->MaybeUnboxType(Underlying());
    return underlyingUnboxed->IsDoubleType() || underlyingUnboxed->IsFloatType();
}
}  // namespace ark::es2panda::checker
