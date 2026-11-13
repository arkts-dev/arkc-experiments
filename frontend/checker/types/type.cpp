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

#include "checker/types/ets/objectType.h"
#include "type.h"

#include "checker/checker.h"

namespace ark::es2panda::checker {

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
    return IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::STRING);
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

bool Type::IsLambdaObject(Checker *checker) const
{
    if (IsObjectType() && (AsObjectType()->HasObjectFlag(checker::ObjectFlags::FUNCTIONAL_INTERFACE) ||
                           AsObjectType()->HasObjectFlag(checker::ObjectFlags::CLASS))) {
        auto *invoke = AsObjectType()->GetOwnProperty<checker::PropertyType::INSTANCE_METHOD>(
            checker, compiler::Signatures::STATIC_INVOKE_METHOD);
        if (invoke != nullptr && invoke->TsType() != nullptr && invoke->TsType()->IsFunctionType()) {
            return true;
        }
    }
    return false;
}

void Type::ToString(std::stringstream &ss) const
{
    ToString(ss, false);
}

void Type::ToStringAsSrc(std::stringstream &ss) const
{
    ToString(ss);
}

std::string Type::ToString() const
{
    std::stringstream ss {};
    ToString(ss);
    return ss.str();
}

std::string Type::ToStringAsSrc() const
{
    std::stringstream ss;
    ToStringAsSrc(ss);
    return ss.str();
}

std::string Type::ToStringPrecise() const
{
    std::stringstream ss;
    ToString(ss, true);
    return ss.str();
}

bool Type::Identical([[maybe_unused]] TypeRelation *relation, Type *other)
{
    return typeFlags_ == other->TypeFlags();
}

bool Type::AssignmentSource([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *target)
{
    return false;
}

TypeFacts Type::GetTypeFacts() const
{
    return TypeFacts::NONE;
}

void Type::Compare([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] Type *other) {}

void Type::Cast(TypeRelation *const relation, [[maybe_unused]] Type *target)
{
    relation->Result(false);
}

void Type::CastTarget(TypeRelation *const relation, [[maybe_unused]] Type *source)
{
    relation->Result(false);
}

void Type::IsSupertypeOf(TypeRelation *const relation, [[maybe_unused]] Type *source)
{
    relation->Result(false);
}

void Type::IsSubtypeOf(TypeRelation *const relation, [[maybe_unused]] Type *target)
{
    relation->Result(false);
}

Type *Type::AsSuper([[maybe_unused]] Checker *checker, [[maybe_unused]] varbinder::Variable *sourceVar)
{
    return nullptr;
}

Type *Type::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                        [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    return nullptr;
}

Type *Type::Clone(Checker *const checker)
{
    return Instantiate(checker->Allocator(), checker->Relation(), checker->GetGlobalTypesHolder());
}

Type *Type::Substitute([[maybe_unused]] TypeRelation *relation, [[maybe_unused]] const Substitution *substitution)
{
    return this;
}

bool Type::TypeExpressionContains(TypePredicate const &pred) const
{
    bool found = false;
    IterateRecursively([&found, pred](Type const *tp) {
        if (!found && pred(tp)) {  // Avoid calling `pred` after result is already found.
            found = true;
        }
    });
    return found;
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
