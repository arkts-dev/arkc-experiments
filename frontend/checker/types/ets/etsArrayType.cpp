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

#include "etsArrayType.h"

#include "checker/ETSchecker.h"
#include "checker/ets/conversion.h"
#include "compiler/lowering/phase.h"
#include "public/public.h"

namespace ark::es2panda::checker {
void ETSArrayType::ToString(std::stringstream &ss, bool precise) const
{
    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << "readonly ";
    }
    ss << (IsValueArray() ? "ValueArray<" : "FixedArray<");
    bool needParens = (element_->IsETSUnionType() || element_->IsETSFunctionType());
    if (needParens) {
        ss << "(";
    }
    element_->ToString(ss, precise);
    if (needParens) {
        ss << ")";
    }
    ss << ">";
}

static Type const *AssemblyElementType(ETSArrayType const *type)
{
    auto checker = compiler::GetPhaseManager()->Context()->GetChecker()->AsETSChecker();
    return type->IsValueArray() ? checker->MaybeUnboxType(type->ElementType()) : type->ElementType();
}

void ETSArrayType::ToAssemblerType(std::stringstream &ss) const
{
    AssemblyElementType(this)->ToAssemblerType(ss);
}

void ETSArrayType::ToAssemblerTypeWithRank(std::stringstream &ss) const
{
    AssemblyElementType(this)->ToAssemblerType(ss);

    for (uint32_t i = Rank(); i > 0; --i) {
        ss << "[]";
    }
}

void ETSArrayType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << "[";
    AssemblyElementType(this)->ToDebugInfoType(ss);
}

uint32_t ETSArrayType::Rank() const
{
    uint32_t rank = 1;
    const auto *iter = element_;
    while (iter->IsETSArrayType() && iter->AsETSArrayType()->ElementType() != iter) {
        iter = iter->AsETSArrayType()->ElementType();
        rank++;
    }

    return rank;
}

void ETSArrayType::Identical(TypeRelation *relation, Type *other)
{
    relation->Result(false);
    if (other->IsETSArrayType()) {
        if (IsValueArray() != other->AsETSArrayType()->IsValueArray() ||
            HasTypeFlag(TypeFlag::READONLY) != other->HasTypeFlag(TypeFlag::READONLY)) {
            relation->Result(false);
            return;
        }
        relation->IsIdenticalTo(element_, other->AsETSArrayType()->ElementType());
    }
}

void ETSArrayType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    IsSupertypeOf(relation, source);
}

void ETSArrayType::Cast(TypeRelation *const relation, Type *const target)
{
    if (relation->IsSupertypeOf(this, target)) {
        relation->RemoveFlags(TypeRelationFlag::UNCHECKED_CAST);
        return;
    }

    if (target->HasTypeFlag(TypeFlag::ETS_ARRAY)) {
        conversion::NarrowingReference(relation, this, target->AsETSArrayType());
        if (relation->IsTrue()) {
            return;
        }

        if (ElementType()->IsETSTypeParameter()) {
            // unchecked cast!
            relation->Result(true);
            return;
        }
        relation->Result(relation->InCastingContext());
        return;
    }

    relation->Result(relation->InCastingContext());
}

void ETSArrayType::IsSupertypeOf(TypeRelation *const relation, Type *source)
{
    relation->Result(false);
    if (source->HasTypeFlag(TypeFlag::READONLY) && !HasTypeFlag(TypeFlag::READONLY)) {
        return;
    }
    if (source->IsETSArrayType()) {
        auto *sourceArray = source->AsETSArrayType();
        if (IsValueArray() != sourceArray->IsValueArray()) {
            relation->Result(false);
            return;
        }
        if (IsValueArray()) {
            relation->IsIdenticalTo(this->AsETSArrayType()->ElementType(), sourceArray->ElementType());
        } else {
            relation->IsSupertypeOf(this->AsETSArrayType()->ElementType(), sourceArray->ElementType());
        }
    }
}

void ETSArrayType::IsSubtypeOf(TypeRelation *const relation, Type *target)
{
    relation->Result(false);
    if (target->IsETSObjectType() && target->AsETSObjectType()->IsGlobalETSObjectType()) {
        relation->Result(true);
        return;
    }
}

static ETSArrayType *RebindArrayElement(ETSArrayType *source, Type *element, TypeRelation *relation)
{
    auto *checker = relation->GetChecker()->AsETSChecker();
    auto *canonical = checker->CreateETSArrayType(element, source->IsValueArray());
    if (canonical->TypeFlags() == source->TypeFlags()) {
        return canonical;
    }

    // The factory interns by element and representation. Qualifying a copy must not mutate that entry.
    auto *copy = checker->ProgramAllocator()->New<ETSArrayType>(element, source->IsValueArray());
    copy->AddTypeFlag(source->TypeFlags());
    return copy;
}

Type *ETSArrayType::Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    auto *elementType = element_->Instantiate(allocator, relation, globalTypes);

    return RebindArrayElement(this, elementType, relation);
}

Type *ETSArrayType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    auto *resultElt = element_->Substitute(relation, substitution);

    if (resultElt == element_) {
        return this;
    }

    // NOTE(vpukhov): ValueArrays should not be generic
    return RebindArrayElement(this, resultElt, relation);
}

void ETSArrayType::CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag)
{
    // The type of array should be Invariant
    relation->CheckVarianceRecursively(element_, relation->TransferVariant(varianceFlag, VarianceFlag::INVARIANT));
}

void ETSArrayType::Iterate(const TypeTraverser &func) const
{
    func(element_);
}

}  // namespace ark::es2panda::checker
