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

TypeAliasType::TypeAliasType(ArenaAllocator *allocator, util::StringView name, const ir::AstNode *declNode,
                             bool isRecursive)
    : Type(TypeFlag::TYPE_ALIAS),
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

bool TypeAliasType::IsArgumentsIdentical(TypeRelation *relation, Type *other)
{
    auto const &otherTypeArguments = other->AsTypeAliasType()->typeArguments_;

    auto const argsNumber = typeArguments_.size();
    if (argsNumber != otherTypeArguments.size()) {
        return false;
    }

    for (size_t idx = 0U; idx < argsNumber; ++idx) {
        if (!relation->IsIdenticalTo(typeArguments_[idx], otherTypeArguments[idx])) {
            return false;
        }
    }

    return true;
}

bool TypeAliasType::CanExpandRelation(TypeRelation *relation)
{
    if (targetType_ == nullptr) {
        PreventRelationCaching(relation);
        return false;
    }
    if (!relation->GetChecker()->ExpansionContext()->CanExpand(GetBaseType())) {
        PreventRelationCaching(relation);
        return false;
    }
    return true;
}

Type *TypeAliasType::GetIdenticalTarget(TypeRelation *relation)
{
    if (targetType_ != nullptr) {
        return targetType_;
    }

    PreventRelationCaching(relation);
    if ((relation->GetTypeRelationFlags() &
         (TypeRelationFlag::IN_ASSIGNMENT_CONTEXT | TypeRelationFlag::IN_CASTING_CONTEXT)) == 0) {
        return nullptr;
    }

    if (base_ == nullptr) {
        return nullptr;
    }

    TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
    Substitution substitution;
    // Rebuild the substitution from the base parameters and this instance's arguments.
    auto const &baseTypeArguments = GetBaseType()->typeArguments_;
    ES2PANDA_ASSERT(baseTypeArguments.size() == typeArguments_.size());
    for (size_t index = 0; index < baseTypeArguments.size(); index++) {
        ES2PANDA_ASSERT(baseTypeArguments[index]->IsTypeParameter());
        substitution.emplace(baseTypeArguments[index]->AsTypeParameter(), typeArguments_[index]);
    }
    auto *target = base_->targetType_ != nullptr ? base_->targetType_->Substitute(relation, &substitution) : nullptr;
    return target;
}

bool TypeAliasType::Identical(TypeRelation *relation, Type *other)
{
    if (other->IsTypeAliasType() && other->AsTypeAliasType()->IsRecursive() && isRecursive_) {
        if (other->AsTypeAliasType()->GetDeclNode() == this->declNode_) {
            return IsArgumentsIdentical(relation, other);
        }
    }

    if (auto *targetType = GetIdenticalTarget(relation); targetType != nullptr) {
        return relation->IsIdenticalTo(other, targetType);
    }
    // Preserve legacy alias-expansion effects while substitution still uses relation state.
    return relation->IsTrue();
}

void TypeAliasType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    if (source->IsTypeAliasType()) {
        relation->IsIdenticalTo(this, source);
    }

    if (!relation->IsTrue() && CanExpandRelation(relation)) {
        TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
        relation->IsAssignableTo(source, targetType_);
    }
}

bool TypeAliasType::AssignmentSource(TypeRelation *relation, Type *target)
{
    if (target->IsTypeAliasType()) {
        relation->IsIdenticalTo(target, this);
    }

    if (!relation->IsTrue() && CanExpandRelation(relation)) {
        TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
        relation->IsAssignableTo(targetType_, target);
    }

    return relation->IsTrue();
}

void TypeAliasType::Cast(TypeRelation *const relation, Type *const target)
{
    if (target->IsTypeAliasType()) {
        relation->IsIdenticalTo(this, target);
    }

    if (!relation->IsTrue() && CanExpandRelation(relation)) {
        TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
        targetType_->Cast(relation, target);
    }
}

void TypeAliasType::CastTarget(TypeRelation *relation, Type *source)
{
    if (source->IsTypeAliasType()) {
        relation->IsIdenticalTo(this, source);
    }

    if (!relation->IsTrue() && CanExpandRelation(relation)) {
        TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
        targetType_->CastTarget(relation, source);
    }
}

void TypeAliasType::IsSupertypeOf(TypeRelation *relation, Type *source)
{
    if (source->IsTypeAliasType()) {
        relation->IsIdenticalTo(this, source);
    }

    if (!relation->IsTrue() && CanExpandRelation(relation)) {
        TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
        relation->IsSupertypeOf(targetType_, source);
    }
}

void TypeAliasType::IsSubtypeOf(TypeRelation *relation, Type *target)
{
    if (target->IsTypeAliasType()) {
        relation->IsIdenticalTo(this, target);
    }

    if (!relation->IsTrue() && CanExpandRelation(relation)) {
        TypeExpansionContext::Scope expansion {*relation->GetChecker()->ExpansionContext(), GetBaseType()};
        relation->IsSupertypeOf(target, targetType_);
    }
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
    if (copiedType != nullptr) {
        return copiedType;
    }

    copiedType = checker->CreateTypeAliasType(name_, declNode_, isRecursive_);
    copiedType->base_ = base_ == nullptr ? this : base_;
    copiedType->typeArguments_.insert(copiedType->typeArguments_.end(), newTypeArgs.begin(), newTypeArgs.end());

    const util::StringView storedKey = util::UString(hash, checker->Allocator()).View();
    EmplaceInstantiatedType(storedKey, copiedType);

    if (targetType_ != nullptr) {
        copiedType->SetTargetType(targetType_->Substitute(relation, substitution));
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
