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
// Read declared bound chains through completed unions and transparent aliases.
// Other type constructors remain unchanged; this performs no inference, erasure
// or flow refinement. Pending and cyclic construction return nullptr.
Type *GetTypeParameterBound(Type *type);
Type const *GetTypeParameterBound(Type const *type);

class TypeParameter final : public Type {
public:
    enum class Variance { INVARIANT, IN, OUT };

    explicit TypeParameter(const GlobalTypeContext &types, ir::TSTypeParameter *declaration = nullptr,
                           bool allowUnsafeVariance = false, Variance variance = Variance::INVARIANT)
        : Type(types, TypeFlag::TYPE_PARAMETER),
          declNode_(declaration),
          allowUnsafeVariance_(allowUnsafeVariance),
          variance_(variance)
    {
    }

    TypeParameter(const GlobalTypeContext &types, Type *defaultType, Type *constraintType)
        : Type(types, TypeFlag::TYPE_PARAMETER), default_(defaultType), constraint_(constraintType)
    {
        CheckDomain(defaultType);
        CheckDomain(constraintType);
    }

    // A variance annotation changes the use, never the declaration's bounds.
    TypeParameter(const GlobalTypeContext &types, TypeParameter *original, bool allowUnsafeVariance)
        : Type(types, TypeFlag::TYPE_PARAMETER),
          original_(original->GetOriginal()),
          allowUnsafeVariance_(allowUnsafeVariance)
    {
        CheckDomain(original);
        SetVariable(original->Variable());
    }

    [[nodiscard]] ir::TSTypeParameter *GetDeclNode() const noexcept
    {
        return GetOriginal()->declNode_;
    }

    [[nodiscard]] TypeParameter *GetOriginal() const noexcept
    {
        return original_ == nullptr ? const_cast<TypeParameter *>(this) : original_;
    }

    [[nodiscard]] util::StringView const &Name() const noexcept;

    // Only the declaration/fresh-binder construction owner can publish bounds.
    // Views always read that same authority; completed facts cannot be replaced.
    void SetDefaultType(Type *type) noexcept
    {
        ES2PANDA_ASSERT(original_ == nullptr && default_ == nullptr);
        CheckDomain(type);
        default_ = type;
    }

    [[nodiscard]] Type *GetDefaultType() const noexcept
    {
        return GetOriginal()->default_;
    }

    void SetConstraintType(Type *type) noexcept
    {
        ES2PANDA_ASSERT(original_ == nullptr && constraint_ == nullptr && type != nullptr);
        CheckDomain(type);
        constraint_ = type;
    }

    // nullptr means construction has not published a bound. It is not Any.
    [[nodiscard]] Type *GetConstraintType() const noexcept
    {
        return GetOriginal()->constraint_;
    }

    Variance GetVariance() const noexcept
    {
        return GetOriginal()->variance_;
    }

    [[nodiscard]] bool AllowsUnsafeVariance() const noexcept
    {
        return allowUnsafeVariance_;
    }

    void Iterate(const TypeTraverser &func) const override;
    Type *Substitute(TypeRelation *relation, const Substitution *substitution) override;

private:
    TypeParameter *const original_ {};
    ir::TSTypeParameter *const declNode_ {};
    Type *default_ {};
    Type *constraint_ {};
    bool const allowUnsafeVariance_ = false;
    Variance const variance_ = Variance::INVARIANT;
};
}  // namespace ark::es2panda::checker

#endif
