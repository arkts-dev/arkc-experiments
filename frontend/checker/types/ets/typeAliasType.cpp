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

#include "ir/astNode.h"
#include "typeAliasType.h"

#include <sstream>
#include <string>

#include "checker/checker.h"

namespace ark::es2panda::checker {

TypeAliasType::TypeAliasType(const GlobalTypeContext &types, ArenaAllocator *allocator, util::StringView name,
                             const ir::AstNode *declNode, bool isRecursive)
    : Type(types, TypeFlag::TYPE_ALIAS),
      name_(name),
      declNode_(declNode),
      isRecursive_(isRecursive),
      instantiationMap_(allocator->Adapter()),
      typeArguments_(allocator->Adapter())
{
}

void TypeAliasType::ToString(std::stringstream &ss, bool precise) const
{
    if (!isRecursive_) {
        targetType_->ToString(ss, precise);
        return;
    }

    if (precise) {
        ToAssemblerType(ss);
    } else {
        ss << name_;
    }

    if (!typeArguments_.empty()) {
        ss << compiler::Signatures::GENERIC_BEGIN;
        for (auto arg = typeArguments_.cbegin(); arg != typeArguments_.cend(); ++arg) {
            (*arg)->ToString(ss, precise);

            if (next(arg) != typeArguments_.cend()) {
                ss << lexer::TokenToString(lexer::TokenType::PUNCTUATOR_COMMA);
            }
        }
        ss << compiler::Signatures::GENERIC_END;
    }
}

void TypeAliasType::ToAssemblerType(std::stringstream &ss) const
{
    if (targetType_ == nullptr || recursionCount_) {
        ss << compiler::Signatures::ANY_ASSEMBLY_TYPE;
        return;
    }

    recursionCount_ = true;
    targetType_->ToAssemblerType(ss);
    recursionCount_ = false;
}

void TypeAliasType::ToAssemblerTypeWithRank(std::stringstream &ss) const
{
    if (targetType_ == nullptr || recursionCount_) {
        ss << compiler::Signatures::ANY_ASSEMBLY_TYPE;
        return;
    }

    recursionCount_ = true;
    targetType_->ToAssemblerTypeWithRank(ss);
    recursionCount_ = false;
}

void TypeAliasType::ToDebugInfoType(std::stringstream &ss) const
{
    if (isRecursive_) {
        ss << name_;
        return;
    }

    targetType_->ToDebugInfoType(ss);
}

uint32_t TypeAliasType::Rank() const
{
    if (isRecursive_) {
        return 0;
    }

    return targetType_->Rank();
}

Type *TypeAliasType::Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    return targetType_->Instantiate(allocator, relation, globalTypes);
}

TypeAliasType *TypeAliasType::GetInstantiatedType(util::StringView hash)
{
    auto &instantiationMap = base_ == nullptr ? instantiationMap_ : base_->instantiationMap_;

    auto found = instantiationMap.find(hash);
    if (found != instantiationMap.end()) {
        return found->second;
    }

    return nullptr;
}

void TypeAliasType::EmplaceInstantiatedType(util::StringView hash, TypeAliasType *emplaceType)
{
    auto &instantiationMap = base_ == nullptr ? instantiationMap_ : base_->instantiationMap_;

    instantiationMap.try_emplace(hash, emplaceType);
}

bool TypeAliasType::SubstituteTypeArgs(TypeRelation *const relation, std::vector<Type *> &newTypeArgs,
                                          const Substitution *const substitution)
{
    bool anyChange = false;
    newTypeArgs.reserve(typeArguments_.size());

    for (auto *const arg : typeArguments_) {
        auto *const newArg = arg->Substitute(relation, substitution);
        ES2PANDA_ASSERT(newArg->IsReferenceType());
        newTypeArgs.emplace_back(newArg);
        anyChange = anyChange || (newArg != arg);
    }

    return anyChange;
}

void TypeAliasType::SetTypeArguments(ArenaVector<Type *> typeArguments)
{
    for (auto *type : typeArguments) {
        CheckDomain(type);
    }
    typeArguments_ = std::move(typeArguments);
}

static std::string HashTypeArguments(const std::vector<Type *> &typeArgs)
{
    std::stringstream ss;
    for (auto *arg : typeArgs) {
        arg->ToString(ss, true);
        ss << compiler::Signatures::MANGLE_SEPARATOR;
        // Type-parameter names can collide, so retain the pointer component of the existing key.
        ss << arg << compiler::Signatures::MANGLE_SEPARATOR;
    }
    return ss.str();
}

Type *TypeAliasType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    auto *const checker = relation->GetChecker();

    std::vector<Type *> newTypeArgs;

    if (!SubstituteTypeArgs(relation, newTypeArgs, substitution)) {
        return this;
    }

    const std::string hash = HashTypeArguments(newTypeArgs);
    const util::StringView lookupKey {std::string_view {hash}};

    TypeAliasType *copiedType = GetInstantiatedType(lookupKey);
    if (copiedType == nullptr) {
        copiedType = checker->CreateTypeAliasType(name_, declNode_, isRecursive_);
        copiedType->base_ = GetBaseType();
        copiedType->typeArguments_.insert(copiedType->typeArguments_.end(), newTypeArgs.begin(), newTypeArgs.end());
        const util::StringView storedKey = util::UString(hash, checker->Allocator()).View();
        EmplaceInstantiatedType(storedKey, copiedType);
    }
    // A cached reference can have been created before the declaration target
    // existed. Complete it at the construction boundary when it is used again;
    // relation queries only read published targets.
    auto *base = GetBaseType();
    if (copiedType->targetType_ == nullptr && base->targetType_ != nullptr &&
        checker->ExpansionContext()->CanExpand(base)) {
        TypeExpansionContext::Scope expansion {*checker->ExpansionContext(), base};
        Substitution arguments;
        for (size_t index = 0; index < base->typeArguments_.size(); ++index) {
            arguments.emplace(base->typeArguments_[index]->AsTypeParameter(), copiedType->typeArguments_[index]);
        }
        copiedType->SetTargetType(base->targetType_->Substitute(relation, &arguments));
    }

    return copiedType;
}

void TypeAliasType::Iterate(const TypeTraverser &func) const
{
    func(targetType_);

    for (auto const *const type : typeArguments_) {
        func(type);
    }
}

}  // namespace ark::es2panda::checker
