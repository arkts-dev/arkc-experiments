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

#ifndef ES2PANDA_COMPILER_CHECKER_TYPES__TYPE_ALIAS_TYPE_H
#define ES2PANDA_COMPILER_CHECKER_TYPES__TYPE_ALIAS_TYPE_H

#include "checker/types/type.h"
#include "ir/astNodeForwards.h"
#include "util/ustring.h"

#include <vector>

namespace ark::es2panda::checker {
class TypeAliasType final : public Type {
public:
    using InstantiationMap = ArenaUnorderedMap<util::StringView, TypeAliasType *>;

    explicit TypeAliasType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                           const ir::AstNode *declNode, bool isRecursive = false, TypeAliasType *base = nullptr);

    util::StringView TypeName() const
    {
        return name_;
    }

    Type *GetTargetType()
    {
        return targetType_;
    }

    const ir::AstNode *GetDeclNode() const
    {
        return declNode_;
    }

    const Type *GetTargetType() const
    {
        return targetType_;
    }

    void SetTargetType(Type *targetType)
    {
        ES2PANDA_ASSERT(targetType_ == nullptr && targetType != nullptr);
        CheckDomain(targetType);
        targetType_ = targetType;
    }

    void MarkRecursive()
    {
        if (base_ != nullptr) {
            base_->MarkRecursive();
        } else {
            isRecursive_ = true;
        }
    }

    bool IsRecursive() const
    {
        return base_ == nullptr ? isRecursive_ : base_->IsRecursive();
    }

    bool IsUnresolvedRecursive() const
    {
        return IsRecursive() && targetType_ == nullptr;
    }


    Type *Substitute(TypeRelation *relation, const Substitution *substitution) override;

    ArenaVector<Type *> const &TypeArguments() const
    {
        return typeArguments_;
    }

    void SetTypeArguments(ArenaVector<Type *> typeArguments);
    void Iterate(const TypeTraverser &func) const override;

private:
    friend class TypePrinter;
    friend class RuntimeTypeQuery;
    friend class TypeRelation;
    friend void CompleteAliasTargets(Checker *checker, TypeAliasType *alias);
    friend void CompleteAliasTarget(Checker *checker, TypeAliasType *instance);

    TypeAliasType *GetBaseType()
    {
        return base_ == nullptr ? this : base_;
    }

    TypeAliasType const *GetBaseType() const
    {
        return base_ == nullptr ? this : base_;
    }

    TypeAliasType *GetInstantiatedType(util::StringView hash);
    void EmplaceInstantiatedType(util::StringView hash, TypeAliasType *emplaceType);
    bool SubstituteTypeArgs(TypeRelation *const relation, std::vector<Type *> &newTypeArgs,
                            const Substitution *const substitution);

    util::StringView const name_;
    const ir::AstNode *const declNode_;
    bool isRecursive_;
    TypeAliasType *const base_;
    Type *targetType_ = nullptr;
    InstantiationMap instantiationMap_;
    ArenaVector<Type *> typeArguments_;
};
}  // namespace ark::es2panda::checker

#endif /* ES2PANDA_COMPILER_CHECKER_TYPES__RECURSIVE_TYPE_H */
