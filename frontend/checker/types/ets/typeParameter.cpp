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
        ss << std::to_string(id_) << ".";
    }
    ss << declNode_->Name()->Name();
}

void TypeParameter::Identical(TypeRelation *relation, Type *other)
{
    PreventRelationCaching(relation);
    if (UnderInference() && !(other->IsTypeParameter() && other->AsTypeParameter()->UnderInference())) {
        // We are optimistically assuming the needed relation
        relation->Result(true);
        return;
    }
    relation->Result(false);
    if (other->IsTypeParameter() && other->AsTypeParameter()->GetOriginal() == GetOriginal()) {
        relation->Result(true);
    }
}

bool TypeParameter::AssignmentSource(TypeRelation *relation, [[maybe_unused]] Type *target)
{
    PreventRelationCaching(relation);
    return relation->IsSupertypeOf(target, this->GetConstraintType());
}

void TypeParameter::AssignmentTarget(TypeRelation *relation, Type *source)
{
    PreventRelationCaching(relation);
    if (source->IsTypeParameter() && source->AsTypeParameter()->GetOriginal() == GetOriginal()) {
        relation->Result(true);
        return;
    }

    relation->IsSupertypeOf(this, source);
}

void TypeParameter::Cast(TypeRelation *relation, Type *target)
{
    if (relation->IsSupertypeOf(target, this)) {
        relation->RemoveFlags(TypeRelationFlag::UNCHECKED_CAST);
        return;
    }

    // NOTE(vpukhov): adjust UNCHECKED_CAST flags
    if (target->IsReferenceType()) {
        relation->Result(relation->InCastingContext());
    }
}

void TypeParameter::CastTarget(TypeRelation *relation, Type *source)
{
    if (relation->IsSupertypeOf(this, source)) {
        relation->RemoveFlags(TypeRelationFlag::UNCHECKED_CAST);
        return;
    }

    relation->Result(relation->InCastingContext());
}

void TypeParameter::IsSupertypeOf(TypeRelation *relation, [[maybe_unused]] Type *source)
{
    PreventRelationCaching(relation);
    if (UnderInference() && !(source->IsTypeParameter() && source->AsTypeParameter()->UnderInference())) {
        // We are optimistically assuming the needed relation
        relation->Result(true);
        return;
    }

    relation->Result(false);
}

void TypeParameter::IsSubtypeOf(TypeRelation *relation, Type *target)
{
    PreventRelationCaching(relation);
    if (UnderInference() && !(target->IsTypeParameter() && target->AsTypeParameter()->UnderInference())) {
        // We are optimistically assuming the needed relation
        relation->Result(true);
        return;
    }

    if (relation->IsSupertypeOf(target, GetConstraintType())) {
        return;
    }

    relation->Result(false);
}

void TypeParameter::CheckVarianceRecursively([[maybe_unused]] TypeRelation *relation, VarianceFlag varianceFlag)
{
    if (!declNode_->HasAnyModifier(ir::ModifierFlags::IN) && !declNode_->HasAnyModifier(ir::ModifierFlags::OUT)) {
        return;
    }

    if (DoAllowUnsafeVariance()) {
        return;
    }

    auto const &classTypeParameters = relation->GetChecker()->Analyzer().State().ContainingClass()->TypeArguments();
    if (std::all_of(classTypeParameters.begin(), classTypeParameters.end(), [this](Type *param) {
            return this->GetDeclNode()->Name()->Name() != param->AsTypeParameter()->Name();
        })) {
        return;
    }

    if (varianceFlag == VarianceFlag::INVARIANT) {
        relation->GetChecker()->LogError(diagnostic::VARIANT_PARAM_INVARIAN_USE,
                                         {declNode_->Name()->Name(), declNode_->HasAnyModifier(ir::ModifierFlags::OUT) ? " 'out'" : " 'in'"},
                                         relation->GetNode()->Start());
        relation->Result(false);
        return;
    }

    if (varianceFlag == VarianceFlag::COVARIANT && !declNode_->HasAnyModifier(ir::ModifierFlags::OUT)) {
        relation->GetChecker()->LogError(diagnostic::VARIANCE_TPARAM_IN_OUT, {declNode_->Name()->Name()},
                                         relation->GetNode()->Start());
        relation->Result(false);
    }

    if (varianceFlag == VarianceFlag::CONTRAVARIANT && !declNode_->HasAnyModifier(ir::ModifierFlags::IN)) {
        relation->GetChecker()->LogError(diagnostic::VARIANCE_TPARAM_OUT_IN, {declNode_->Name()->Name()},
                                         relation->GetNode()->Start());
        relation->Result(false);
    }
}

Type *TypeParameter::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                                 [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    auto *const checker = relation->GetChecker();

    auto *const copiedType = checker->CreateTypeParameter();
    ES2PANDA_ASSERT(copiedType != nullptr);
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

    auto *type = GetDeclNode()->Name()->Variable()->TsType();
    if (type->IsTypeError()) {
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

[[nodiscard]] TypeParameter *TypeParameter::GetOriginal() const
{
    if (underInference_) {
        return const_cast<TypeParameter *>(this);
    }

    // This is needed in order to identify re-created trype parameters with original ones during rechack.
    return GetDeclNode()->Name()->Variable()->TsType()->AsTypeParameter();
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
