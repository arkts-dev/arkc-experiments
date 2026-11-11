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

#include "arrayType.h"

#include "checker/checker.h"
#include "checker/ets/conversion.h"
#include "compiler/lowering/phase.h"
#include "public/public.h"

namespace ark::es2panda::checker {
void ArrayType::ToString(std::stringstream &ss, bool precise) const
{
    if (HasTypeFlag(TypeFlag::READONLY)) {
        ss << "readonly ";
    }
    ss << (IsValueArray() ? "ValueArray<" : "FixedArray<");
    bool needParens = (element_->IsUnionType() || element_->IsFunctionType());
    if (needParens) {
        ss << "(";
    }
    element_->ToString(ss, precise);
    if (needParens) {
        ss << ")";
    }
    ss << ">";
}

static Type const *AssemblyElementType(ArrayType const *type)
{
    auto checker = compiler::GetPhaseManager()->Context()->GetChecker();
    return type->IsValueArray() ? checker->MaybeUnboxType(type->ElementType()) : type->ElementType();
}

void ArrayType::ToAssemblerType(std::stringstream &ss) const
{
    AssemblyElementType(this)->ToAssemblerType(ss);
}

void ArrayType::ToAssemblerTypeWithRank(std::stringstream &ss) const
{
    AssemblyElementType(this)->ToAssemblerType(ss);

    for (uint32_t i = Rank(); i > 0; --i) {
        ss << "[]";
    }
}

void ArrayType::ToDebugInfoType(std::stringstream &ss) const
{
    ss << "[";
    AssemblyElementType(this)->ToDebugInfoType(ss);
}

uint32_t ArrayType::Rank() const
{
    uint32_t rank = 1;
    const auto *iter = element_;
    while (iter->IsArrayType() && iter->AsArrayType()->ElementType() != iter) {
        iter = iter->AsArrayType()->ElementType();
        rank++;
    }

    return rank;
}

void ArrayType::Identical(TypeRelation *relation, Type *other)
{
    if (other->IsArrayType()) {
        if (IsValueArray() != other->AsArrayType()->IsValueArray()) {
            relation->Result(false);
            return;
        }
        relation->IsIdenticalTo(element_, other->AsArrayType()->ElementType());
    }
}

void ArrayType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    if (source->HasTypeFlag(TypeFlag::READONLY)) {
        relation->Result(false);
        return;
    }
    if (source->IsArrayType()) {
        auto *sourceArray = source->AsArrayType();
        if (IsValueArray() != sourceArray->IsValueArray()) {
            relation->Result(false);
            return;
        }
        if (IsValueArray()) {
            relation->IsIdenticalTo(element_, sourceArray->ElementType());
        } else {
            relation->IsSupertypeOf(element_, sourceArray->ElementType());
        }
    }
}

void ArrayType::Cast(TypeRelation *const relation, Type *const target)
{
    if (relation->IsSupertypeOf(this, target)) {
        relation->RemoveFlags(TypeRelationFlag::UNCHECKED_CAST);
        return;
    }

    if (target->HasTypeFlag(TypeFlag::ARRAY)) {
        conversion::NarrowingReference(relation, this, target->AsArrayType());
        if (relation->IsTrue()) {
            return;
        }

        if (ElementType()->IsTypeParameter()) {
            // unchecked cast!
            relation->Result(true);
            return;
        }
        relation->Result(relation->InCastingContext());
        return;
    }

    relation->Result(relation->InCastingContext());
}

void ArrayType::IsSupertypeOf(TypeRelation *const relation, Type *source)
{
    if (source->IsArrayType()) {
        auto *sourceArray = source->AsArrayType();
        if (IsValueArray() != sourceArray->IsValueArray()) {
            relation->Result(false);
            return;
        }
        if (IsValueArray()) {
            relation->IsIdenticalTo(this->AsArrayType()->ElementType(), sourceArray->ElementType());
        } else {
            relation->IsSupertypeOf(this->AsArrayType()->ElementType(), sourceArray->ElementType());
        }
    }
}

void ArrayType::IsSubtypeOf(TypeRelation *const relation, Type *target)
{
    if (target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType()) {
        relation->Result(true);
        return;
    }
}

Type *ArrayType::Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    auto *elementType = element_->Instantiate(allocator, relation, globalTypes);

    ArrayType *arrayType = relation->GetChecker()->CreateArrayType(elementType, IsValueArray());
    arrayType->typeFlags_ = typeFlags_;
    return arrayType;
}

Type *ArrayType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    auto *resultElt = element_->Substitute(relation, substitution);

    if (resultElt == element_) {
        return this;
    }

    // NOTE(vpukhov): ValueArrays should not be generic
    ArrayType *result = relation->GetChecker()->CreateArrayType(resultElt, IsValueArray());
    result->typeFlags_ = typeFlags_;
    return result;
}

void ArrayType::CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag)
{
    // The type of array should be Invariant
    relation->CheckVarianceRecursively(element_, relation->TransferVariant(varianceFlag, VarianceFlag::INVARIANT));
}

void ArrayType::Iterate(const TypeTraverser &func) const
{
    func(element_);
}

}  // namespace ark::es2panda::checker
