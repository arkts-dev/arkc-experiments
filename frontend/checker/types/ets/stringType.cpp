/*
 * Copyright (c) 2021 - 2025 Huawei Device Co., Ltd.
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

#include "stringType.h"

#include "checker/checker.h"
#include "varbinder/binder.h"

namespace ark::es2panda::checker {
bool AreStringTypesAssignable(Type *source, Type *target)
{
    if (target->IsConstantType()) {
        return source->IsConstantType() && source->AsStringType()->GetValue() == target->AsStringType()->GetValue();
    }
    return true;
}

void StringType::Identical(TypeRelation *relation, Type *other)
{
    if (!other->IsStringType() || (IsConstantType() != other->IsConstantType())) {
        return;
    }
    if (!IsConstantType() || (IsConstantType() && value_ == other->AsStringType()->value_)) {
        relation->Result(true);
    }
}

bool StringType::AssignmentSource(TypeRelation *relation, Type *target)
{
    relation->Result(target->IsStringType() && AreStringTypesAssignable(this, target));
    return relation->IsTrue();
}

void StringType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->Result(source->IsStringType() && AreStringTypesAssignable(source, this));
}

Type *StringType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                              [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return this;
}

void StringType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    if (IsConstantType()) {
        Identical(relation, source);
        return;
    }
    auto *const checker = relation->GetChecker();
    relation->IsSupertypeOf(checker->GlobalBuiltinStringType(), source);
}

void StringType::IsSubtypeOf(TypeRelation *relation, Type *source)
{
    if (source->IsConstantType()) {
        Identical(relation, source);
        return;
    }
    auto *const checker = relation->GetChecker();
    relation->IsSupertypeOf(source, checker->GlobalBuiltinStringType());
}
}  // namespace ark::es2panda::checker
