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

#include "typeParameter.h"

#include "checker/checker.h"

namespace ark::es2panda::checker {

void TypeParameter::ToString(std::stringstream &ss, bool precise) const
{
    if (precise) {
        ss << static_cast<const void *>(this) << ".";
    }
    ss << declNode_->Name()->Name();
}

bool TypeParameter::Identical(TypeRelation *relation, Type *other)
{
    PreventRelationCaching(relation);
    if (UnderInference() && !(other->IsTypeParameter() && other->AsTypeParameter()->UnderInference())) {
        // Preserve the existing optimistic inference compatibility rule.
        return true;
    }
    return other->IsTypeParameter() && other->AsTypeParameter()->GetOriginal() == GetOriginal();
}

Type *TypeParameter::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                                 [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    auto *const checker = relation->GetChecker();

    auto *const copiedType = checker->CreateTypeParameter();
    ES2PANDA_ASSERT(copiedType != nullptr);
    copiedType->original_ = GetOriginal();
    copiedType->AddTypeFlag(TypeFlag::GENERIC);
    copiedType->SetDeclNode(GetDeclNode());
    copiedType->SetDefaultType(GetDefaultType());
    copiedType->SetConstraintType(GetConstraintType());
    copiedType->SetVariable(Variable());
    copiedType->SetAllowUnsafeVariance(DoAllowUnsafeVariance());
    return copiedType;
}

Type *TypeParameter::Substitute([[maybe_unused]] TypeRelation *relation, const Substitution *substitution)
{
    if (substitution == nullptr || substitution->empty()) {
        return this;
    }

    if (auto repl = substitution->find(GetOriginal()); repl != substitution->end()) {
        ES2PANDA_ASSERT(repl->second->IsReferenceType());
        return repl->second;
    }
    return this;
}

void TypeParameter::ToAssemblerType(std::stringstream &ss) const
{
    GetConstraintType()->ToAssemblerTypeWithRank(ss);
}

void TypeParameter::ToDebugInfoType(std::stringstream &ss) const
{
    GetConstraintType()->ToDebugInfoType(ss);
}

util::StringView const &TypeParameter::Name() const noexcept
{
    return GetDeclNode()->Name()->Name();
}

void TypeParameter::Iterate(const TypeTraverser &func) const
{
    func(constraint_);
    func(default_);
}
}  // namespace ark::es2panda::checker
