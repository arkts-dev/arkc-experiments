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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_PARAMETER_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES_TYPE_PARAMETER_TYPE_H

#include "checker/types/type.h"
#include "ir/astNode.h"

namespace ark::es2panda::checker {
class TypeParameter final : public Type {
public:
    explicit TypeParameter(const GlobalTypeContext &types) : Type(types, TypeFlag::TYPE_PARAMETER) {}
    explicit TypeParameter(const GlobalTypeContext &types, Type *defaultType, Type *constraintType)
        : Type(types, TypeFlag::TYPE_PARAMETER), default_(defaultType), constraint_(constraintType)
    {
        CheckDomain(defaultType);
        CheckDomain(constraintType);
    }

    void SetDeclNode(ir::TSTypeParameter *decl) noexcept
    {
        declNode_ = decl;
    }

    [[nodiscard]] ir::TSTypeParameter *GetDeclNode() const noexcept
    {
        return declNode_;
    }

    [[nodiscard]] TypeParameter *GetOriginal() const
    {
        return underInference_ || original_ == nullptr ? const_cast<TypeParameter *>(this) : original_;
    }

    [[nodiscard]] util::StringView const &Name() const noexcept;

    void SetDefaultType(Type *type) noexcept
    {
        CheckDomain(type);
        default_ = type;
    }

    [[nodiscard]] Type *GetDefaultType() const noexcept
    {
        return default_;
    }

    void SetConstraintType(Type *type) noexcept
    {
        CheckDomain(type);
        constraint_ = type;
    }

    [[nodiscard]] Type *GetConstraintType() const
    {
        ES2PANDA_ASSERT(constraint_ != nullptr);
        return constraint_;
    }

    void SetAllowUnsafeVariance(const bool value)
    {
        allowUnsafeVariance_ = value;
    }

    [[nodiscard]] bool DoAllowUnsafeVariance()
    {
        return allowUnsafeVariance_;
    }

    void SetUnderInference(bool val = true)
    {
        underInference_ = val;
    }

    [[nodiscard]] bool UnderInference() const
    {
        return underInference_;
    }

    void Iterate(const TypeTraverser &func) const override;
    void ToString(std::stringstream &ss, bool precise) const override;
    [[nodiscard]] bool Identical(TypeRelation *relation, Type *other) override;
    Type *Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes) override;
    Type *Substitute(TypeRelation *relation, const Substitution *substitution) override;

    void ToAssemblerType(std::stringstream &ss) const override;
    void ToDebugInfoType(std::stringstream &ss) const override;

private:
    TypeParameter *original_ {};
    ir::TSTypeParameter *declNode_ {};
    Type *default_ {};
    Type *constraint_ {};
    bool allowUnsafeVariance_ = false;
    bool underInference_ = false;
};
}  // namespace ark::es2panda::checker

#endif
