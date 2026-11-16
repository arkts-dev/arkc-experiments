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

#include "ir/base/scriptFunction.h"
#include "functionType.h"

#include "checker/checker.h"
#include "checker/typeCreation.h"
#include "checker/signatureRelations.h"
#include "util/es2pandaMacros.h"

namespace ark::es2panda::checker {

FunctionType::FunctionType(const GlobalTypeContext &types, util::StringView name, ArenaVector<Signature *> &&signatures)
    : Type(types, TypeFlag::FUNCTION | TypeFlag::METHOD), callSignatures_(std::move(signatures)), nameOrAsmName_(name)
{
    auto flag = TypeFlag::NONE;
    for (auto *sig : callSignatures_) {
        sig->CheckDomain(types);
        flag |= sig->HasSignatureFlag(SignatureFlags::GETTER) ? TypeFlag::GETTER : TypeFlag::NONE;
        flag |= sig->HasSignatureFlag(SignatureFlags::SETTER) ? TypeFlag::SETTER : TypeFlag::NONE;

        // NOTE(vpukhov): extension methods implementation greatly interferes with erroneous
        // AddCallSignature() method, so it's necessary to compute these predicates in constructor
        hasExtensionSignatures_ |= sig->IsExtensionFunction() || sig->IsExtensionAccessor();
        hasExtensionAccessorSignatures_ |= sig->IsExtensionAccessor();
    }
    AddTypeFlag(flag);
}

FunctionType::FunctionType(const GlobalTypeContext &types, ArenaAllocator *allocator, Signature *arrowSignature,
                           util::StringView assemblerName)
    : Type(types, TypeFlag::FUNCTION),
      callSignatures_({{arrowSignature}, allocator->Adapter()}),
      nameOrAsmName_(assemblerName)
{
    arrowSignature->CheckDomain(types);
}

void FunctionType::AddCallSignature(Signature *signature)
{
    signature->CheckDomain(Domain());
    ES2PANDA_ASSERT(!IsArrowType());

    if (signature->Function()->IsGetter()) {
        AddTypeFlag(TypeFlag::GETTER);
    } else if (signature->Function()->IsSetter()) {
        AddTypeFlag(TypeFlag::SETTER);
    }

    hasExtensionSignatures_ |= signature->IsExtensionFunction() || signature->IsExtensionAccessor();
    hasExtensionAccessorSignatures_ |= signature->IsExtensionAccessor();
    callSignatures_.push_back(signature);
}

void FunctionType::ToString(std::stringstream &ss, bool precise) const
{
    ss << "(";
    callSignatures_[0]->ToString(ss, nullptr, false, precise);
    ss << ")";
}

// Method types do not participate in most type relations
static inline void AssertNoMethodsInFunctionRelation([[maybe_unused]] Type *left, [[maybe_unused]] Type *right)
{
    ES2PANDA_ASSERT(!left->IsMethodType());
    ES2PANDA_ASSERT(!right->IsMethodType());
}

static FunctionType *CoerceToArrowType(TypeRelation *relation, Type *type)
{
    if (type->IsFunctionType()) {
        return type->AsFunctionType();
    }
    if (type->IsObjectType() && type->AsObjectType()->HasObjectFlag(ObjectFlags::FUNCTIONAL)) {
        auto checker = relation->GetChecker();
        return MethodToArrow(checker, type->AsObjectType()->GetFunctionalInterfaceInvokeType(checker));
    }
    return nullptr;
}

bool FunctionType::Identical(TypeRelation *relation, Type *other)
{
    AssertNoMethodsInFunctionRelation(this, other);

    FunctionType *const otherFnType = CoerceToArrowType(relation, other);
    if (otherFnType == nullptr) {
        return false;
    }

    return ArrowSignatureIsSupertypeOf(relation, this->ArrowSignature(), otherFnType->ArrowSignature()) &&
           ArrowSignatureIsSupertypeOf(relation, otherFnType->ArrowSignature(), this->ArrowSignature());
}

Type *FunctionType::Instantiate(ArenaAllocator *allocator, TypeRelation *relation, GlobalTypesHolder *globalTypes)
{
    auto checker = relation->GetChecker();
    if (IsArrowType()) {
        return checker->CreateArrowType(ArrowSignature());
    }

    auto signatures = ArenaVector<Signature *>(allocator->Adapter());
    for (auto *const signature : callSignatures_) {
        signatures.emplace_back(signature->Copy(allocator, relation, globalTypes));
    }
    auto *copy = allocator->New<FunctionType>(Domain(), nameOrAsmName_, std::move(signatures));
    copy->SetVariable(Variable());
    return copy;
}

FunctionType *FunctionType::Substitute(TypeRelation *relation, const Substitution *substitution)
{
    if (substitution != nullptr && !substitution->empty()) {
        auto *const checker = relation->GetChecker();
        auto *const allocator = checker->Allocator();

        auto signatures = std::vector<Signature *> {};
        bool anyChange = false;

        for (auto *const signature : callSignatures_) {
            auto *newSignature = signature->Substitute(relation, substitution);  // NOTE(vpukhov): memory waste
            anyChange |= newSignature != signature;
            signatures.emplace_back(newSignature);
        }

        if (anyChange) {
            if (IsArrowType()) {
                return checker->CreateArrowType(signatures[0]);
            }
            auto arenaSigs = ArenaVector<Signature *>(signatures.begin(), signatures.end(), allocator->Adapter());
            auto *copy = allocator->New<FunctionType>(Domain(), Name(), std::move(arenaSigs));
            copy->SetVariable(Variable());
            return copy;
        }
    }

    return this;
}

void FunctionType::ToAssemblerType([[maybe_unused]] std::stringstream &ss) const
{
    ss << nameOrAsmName_;
}

// #22952: some function types are still in AST
static std::string FunctionAssemblyTypeFromArity(uint32_t arity)
{
    return "std.core.Function" + std::to_string(arity);
}

void FunctionType::ToDebugInfoType([[maybe_unused]] std::stringstream &ss) const
{
    ES2PANDA_ASSERT(IsArrowType());
    ss << FunctionAssemblyTypeFromArity(ArrowSignature()->MinArgCount());
}

void FunctionType::Iterate(const TypeTraverser &func) const
{
    if (!callSignatures_.empty()) {
        auto const *const signature = callSignatures_[0U];
        for (auto const *const var : signature->Params()) {
            func(var->TsType());
        }
        func(signature->ReturnType());
    }
}

}  // namespace ark::es2panda::checker
