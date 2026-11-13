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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_ARRAY_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_ARRAY_TYPE_H

#include "checker/types/type.h"

namespace ark::es2panda::checker {
class ArrayType final : public Type {
public:
    explicit ArrayType(Type *elementType, bool isValueArray, Type *assemblyElement)
        : Type(TypeFlag::ARRAY), element_(elementType), assemblyElement_(assemblyElement), isValueArray_(isValueArray)
    {
    }

    Type *ElementType()
    {
        return element_;
    }

    const Type *ElementType() const
    {
        return element_;
    }

    bool IsValueArray() const
    {
        return isValueArray_;
    }

    void Iterate(const TypeTraverser &func) const override;
    void ToString(std::stringstream &ss, bool precise) const override;

    void ToAssemblerType(std::stringstream &ss) const override;
    void ToAssemblerTypeWithRank(std::stringstream &ss) const override;
    void ToDebugInfoType(std::stringstream &ss) const override;

    uint32_t Rank() const override;
    [[nodiscard]] bool Identical(TypeRelation *relation, Type *other) override;
    void AssignmentTarget(TypeRelation *relation, Type *source) override;
    void Cast(TypeRelation *relation, Type *target) override;
    void IsSupertypeOf(TypeRelation *relation, Type *source) override;
    void IsSubtypeOf(TypeRelation *relation, Type *target) override;
    void CheckVarianceRecursively(TypeRelation *relation, VarianceFlag varianceFlag) override;
    Type *Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes) override;
    Type *Substitute(TypeRelation *relation, const Substitution *substitution) override;

private:
    friend class Checker;

    ArrayType *RebindElement(Type *element, TypeRelation *relation);

    Type *AssemblyElementType() const
    {
        return assemblyElement_;
    }

    Type *const element_;
    Type *const assemblyElement_;
    // NOTE(vpukhov): temporary state to distinguish broken FixedArrays and normal ValueArrays
    bool isValueArray_;
};
}  // namespace ark::es2panda::checker

#endif /* TYPESCRIPT_TYPES_ARRAY_TYPE_H */
