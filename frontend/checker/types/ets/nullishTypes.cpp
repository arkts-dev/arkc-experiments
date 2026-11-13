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

#include "nullishTypes.h"
#include "typeParameter.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsTypeParameter.h"
#include "checker/checker.h"
#include "checker/ets/conversion.h"

namespace ark::es2panda::checker {

bool NullType::Identical([[maybe_unused]] TypeRelation *relation, Type *other)
{
    return other->IsNullType();
}

void NullType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->Result(Identical(relation, source));
}

bool NullType::AssignmentSource(TypeRelation *relation, Type *target)
{
    return relation->IsSupertypeOf(target, this);
}

void NullType::Compare([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *other)
{
    ES2PANDA_UNREACHABLE();
}

void NullType::Cast(TypeRelation *relation, Type *target)
{
    relation->Result(Identical(relation, target));
}

void NullType::CastTarget(TypeRelation *relation, Type *source)
{
    relation->IsSupertypeOf(source, this);
}

void NullType::ToString(std::stringstream &ss, [[maybe_unused]] bool precise) const
{
    ss << "null";
}

void NullType::ToAssemblerType(std::stringstream &ss) const
{
    ss << compiler::Signatures::NULL_ASSEMBLY_TYPE;
}

void NullType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << ObjectType::NameToDescriptor(compiler::Signatures::NULL_ASSEMBLY_TYPE);
}

Type *NullType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                            [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return allocator->New<NullType>();
}

bool UndefinedType::Identical([[maybe_unused]] TypeRelation *relation, Type *other)
{
    return other->IsUndefinedType() || other->IsVoidType();
}

void UndefinedType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->Result(Identical(relation, source));
}

bool UndefinedType::AssignmentSource(TypeRelation *relation, Type *target)
{
    return relation->IsSupertypeOf(target, this);
}

void UndefinedType::Compare([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *other)
{
    ES2PANDA_UNREACHABLE();
}

void UndefinedType::Cast(TypeRelation *relation, Type *target)
{
    relation->Result(Identical(relation, target));
}

void UndefinedType::CastTarget(TypeRelation *relation, Type *source)
{
    relation->IsSupertypeOf(source, this);
}

void UndefinedType::ToString(std::stringstream &ss, [[maybe_unused]] bool precise) const
{
    ss << "undefined";
}

void UndefinedType::ToAssemblerType(std::stringstream &ss) const
{
    ss << compiler::Signatures::NEVER_ASSEMBLY_TYPE;
}

void UndefinedType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << ObjectType::NameToDescriptor(compiler::Signatures::BUILTIN_OBJECT);
}

Type *UndefinedType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                                 [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return allocator->New<UndefinedType>();
}

}  // namespace ark::es2panda::checker
