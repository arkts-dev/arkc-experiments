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

#include "checker/declarationTypeContext.h"
#include "checker/checker.h"
#include "checker/types/ets/objectType.h"

namespace ark::es2panda::checker {
static Type *SubstituteVariableType(TypeRelation *relation, const Substitution *substitution, Type *const varType)
{
    auto *substitutedType = varType->Substitute(relation, substitution);

    if (varType->HasTypeFlag(TypeFlag::REQUIRED_TYPE_PARAMETER)) {
        substitutedType = relation->GetChecker()->HandleRequiredType(substitutedType);
    }

    return substitutedType;
}

static varbinder::LocalVariable *CopyPropertyWithTypeArguments(varbinder::LocalVariable *prop, TypeRelation *relation,
                                                               const Substitution *substitution)
{
    auto *const checker = relation->GetChecker();
    auto *const varType = Checker::IsVariableGetterSetter(prop) ? prop->TsType() : checker->GetTypeOfVariable(prop);
    auto *const copiedPropType = SubstituteVariableType(relation, substitution, varType);
    auto *const copiedProp = prop->Copy(checker->Allocator(), prop->Declaration());
    // NOTE: some situation copiedPropType we get here are types cached in Checker,
    // uncontrolled SetVariable will pollute the cache.
    if (copiedPropType->Variable() == prop || copiedPropType->Variable() == nullptr) {
        copiedPropType->SetVariable(copiedProp);
    }
    ES2PANDA_ASSERT(copiedProp != nullptr);
    copiedProp->SetTsType(copiedPropType);
    return copiedProp;
}

DeclarationTypeContext::DeclarationTypeContext(TypeRelation *relation, ObjectType const *object)
    : relation_(relation), checker_(relation->GetChecker()), object_(object)
{
}

void DeclarationTypeContext::ResolveMembers()
{
    if (object_->propertiesInstantiated_) {
        return;
    }
    ResolveMembersImpl();
    object_->propertiesInstantiated_ = true;
}

void DeclarationTypeContext::ResolveMembersImpl()
{
    auto *checker = checker_;
    auto *declNode = object_->GetDeclNode();
    if (object_->HasObjectFlag(ObjectFlags::BUILTIN_TYPE) && declNode == nullptr) {
        declNode = object_->SuperType()->GetDeclNode();
    }
    if (declNode == nullptr) {
        ES2PANDA_ASSERT(checker->IsAnyError());
        return;
    }

    TypeStackElement tse {checker, object_, {{diagnostic::CIRCULAR_DEPENDENCY, {object_->Name()}}}, declNode->Start()};
    if (tse.HasTypeError()) {
        return;
    }
    InstantiateMembers();
}

template <typename MapFn>
void DeclarationTypeContext::CopyPropertyGroup(PropertyType type, MapFn &&mapFn, const Substitution &subst)
{
    auto &srcMap = (object_->baseType_->*mapFn)(checker_);
    for (auto const &[_, prop] : srcMap) {
        (void)_;
        auto *copied = CopyPropertyWithTypeArguments(prop, relation_, &subst);
        object_->EnsurePropertyMapInitialized(type);
        object_->properties_[static_cast<size_t>(type)]->emplace(prop->Name(), copied);
    }
}

void DeclarationTypeContext::InstantiateMembers()
{
    ES2PANDA_ASSERT(checker_ != nullptr && relation_ != nullptr);
    auto *checker = checker_;

    if (object_->baseType_ == nullptr || object_->baseType_ == object_) {
        checker->ResolveDeclaredMembersOfObject(object_);
        return;
    }

    ES2PANDA_ASSERT(!object_->propertiesInstantiated_);
    checker->Analyzer().CheckNode(object_->declNode_);

    auto subst = object_->effectiveSubstitution_ == nullptr
                     ? Substitution {}
                     : Checker::ArenaSubstitutionToSubstitution(object_->effectiveSubstitution_);

    for (auto *const it : object_->baseType_->ConstructSignatures(checker_)) {
        auto *newSig = it->Substitute(relation_, &subst);
        object_->constructSignatures_.push_back(newSig);
    }

    CopyPropertyGroup(PropertyType::INSTANCE_FIELD, &ObjectType::InstanceFields, subst);
    CopyPropertyGroup(PropertyType::STATIC_FIELD, &ObjectType::StaticFields, subst);
    CopyPropertyGroup(PropertyType::INSTANCE_METHOD, &ObjectType::InstanceMethods, subst);
    CopyPropertyGroup(PropertyType::STATIC_METHOD, &ObjectType::StaticMethods, subst);
    CopyPropertyGroup(PropertyType::INSTANCE_DECL, &ObjectType::InstanceDecls, subst);
    CopyPropertyGroup(PropertyType::STATIC_DECL, &ObjectType::StaticDecls, subst);
}

}  // namespace ark::es2panda::checker
