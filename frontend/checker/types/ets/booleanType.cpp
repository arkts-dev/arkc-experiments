/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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

#include "booleanType.h"

#include "checker/checker.h"
#include "checker/ets/conversion.h"

namespace ark::es2panda::checker {
void BooleanType::Identical(TypeRelation *relation, Type *other)
{
    if (other->IsBooleanType()) {
        relation->Result(true);
    }
}

void BooleanType::AssignmentTarget([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *source) {}

bool BooleanType::AssignmentSource(TypeRelation *relation, Type *target)
{
    if (target->IsObjectType()) {
        relation->GetChecker()->CheckBoxedSourceTypeAssignable(relation, this, target);
    }

    return relation->IsTrue();
}

void BooleanType::Cast(TypeRelation *const relation, Type *const target)
{
    if (target->HasTypeFlag(TypeFlag::BOOLEAN)) {
        conversion::Identity(relation, this, target);
        return;
    }

    if (target->HasTypeFlag(TypeFlag::OBJECT)) {
        if (target->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_BOOLEAN)) {
            conversion::Boxing(relation, this);
            return;
        }

        if (target->AsObjectType()->HasObjectFlag(ObjectFlags::BUILTIN_TYPE)) {
            conversion::Forbidden(relation);
            return;
        }

        conversion::BoxingWideningReference(relation, this, target->AsObjectType());
        return;
    }

    conversion::Forbidden(relation);
}

Type *BooleanType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                               [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return this;
}
}  // namespace ark::es2panda::checker
