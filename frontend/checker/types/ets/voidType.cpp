/**
 * Copyright (c) 2021 - 2026 Huawei Device Co., Ltd.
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

#include "voidType.h"

namespace ark::es2panda::checker {
bool VoidType::Identical([[maybe_unused]] TypeRelation *relation, Type *other)
{
    return other->IsVoidType() || other->IsUndefinedType();
}

void VoidType::IsSupertypeOf(TypeRelation *const relation, Type *source)
{
    relation->Result(source->IsUndefinedType());
}

bool VoidType::AssignmentSource(TypeRelation *relation, Type *target)
{
    relation->Result(Identical(relation, target));
    return relation->IsTrue();
}

void VoidType::AssignmentTarget([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *source)
{
    relation->Result(Identical(relation, source));
}

Type *VoidType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                            [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return this;
}
}  // namespace ark::es2panda::checker
