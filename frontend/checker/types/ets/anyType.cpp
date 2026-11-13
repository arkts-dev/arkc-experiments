/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "anyType.h"
#include "checker/types/typeRelation.h"
#include "checker/types/ets/objectType.h"
#include "generated/signatures.h"

namespace ark::es2panda::checker {
bool AnyType::Identical([[maybe_unused]] TypeRelation *relation, Type *other)
{
    return other->IsAnyType();
}

void AnyType::AssignmentTarget(TypeRelation *relation, [[maybe_unused]] Type *source)
{
    relation->Result(true);
}

bool AnyType::AssignmentSource(TypeRelation *relation, Type *target)
{
    relation->Result(Identical(relation, target));
    return relation->IsTrue();
}

void AnyType::Compare([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *other)
{
    ES2PANDA_UNREACHABLE();
}

void AnyType::Cast(TypeRelation *relation, Type *target)
{
    if (!relation->InCastingContext()) {
        relation->Result(Identical(relation, target));
        return;
    }

    relation->Result(true);
}

void AnyType::CastTarget(TypeRelation *relation, [[maybe_unused]] Type *source)
{
    AssignmentTarget(relation, source);
}

void AnyType::IsSubtypeOf(TypeRelation *relation, Type *target)
{
    relation->Result(Identical(relation, target));
}

void AnyType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    relation->Result(!source->IsPrimitiveType());
}

void AnyType::ToString(std::stringstream &ss, [[maybe_unused]] bool precise) const
{
    ss << compiler::Signatures::ANY_TYPE_NAME;
}

void AnyType::ToAssemblerType(std::stringstream &ss) const
{
    ss << compiler::Signatures::ANY_ASSEMBLY_TYPE;
}

TypeFacts AnyType::GetTypeFacts() const
{
    return TypeFacts::NONE;
}

void AnyType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << ObjectType::NameToDescriptor(compiler::Signatures::TYPE_DESCRIPTOR_ANY);
}

Type *AnyType::Instantiate(ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                           [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return allocator->New<AnyType>();
}
}  // namespace ark::es2panda::checker
