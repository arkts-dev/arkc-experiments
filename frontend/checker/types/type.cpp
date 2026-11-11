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

#include "checker/types/ets/etsObjectType.h"
#include "type.h"

#include "checker/checker.h"

namespace ark::es2panda::checker {

bool Type::IsETSResizableArrayType() const
{
    return IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_ARRAY);
}

bool Type::IsETSReadonlyArrayType() const
{
    return IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_READONLY_ARRAY);
}

bool Type::IsETSStringType() const
{
    return IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::STRING);
}

bool Type::IsETSCharType() const
{
    return IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_CHAR);
}

bool Type::IsETSBigIntType() const
{
    return IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_BIGINT);
}

bool Type::IsBuiltinNumeric() const noexcept
{
    return IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::BUILTIN_NUMERIC);
}

bool Type::IsLambdaObject() const
{
    if (IsETSObjectType() && (AsETSObjectType()->HasObjectFlag(checker::ETSObjectFlags::FUNCTIONAL_INTERFACE) ||
                              AsETSObjectType()->HasObjectFlag(checker::ETSObjectFlags::CLASS))) {
        auto *invoke = AsETSObjectType()->GetOwnProperty<checker::PropertyType::INSTANCE_METHOD>(
            compiler::Signatures::STATIC_INVOKE_METHOD);
        if (invoke != nullptr && invoke->TsType() != nullptr && invoke->TsType()->IsETSFunctionType()) {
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

void Type::Identical(TypeRelation *relation, Type *other)
{
    relation->Result(typeFlags_ == other->TypeFlags());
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
    return Instantiate(checker->ProgramAllocator(), checker->Relation(), checker->GetGlobalTypesHolder());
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
