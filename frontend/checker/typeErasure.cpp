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

#include "typeErasure.h"
#include "checker/checker.h"
#include "checker/typeCreation.h"
#include "checker/types/ets/types.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include <algorithm>

namespace ark::es2panda::checker {
bool RuntimeType::operator==(RuntimeType const &other) const
{
    if (kind == Kind::INVALID || other.kind == Kind::INVALID) return false;
    if (kind != other.kind || primitive != other.primitive || rank != other.rank ||
        members.size() != other.members.size()) return false;
    if (kind == Kind::NOMINAL && nominal->GetDeclNode() != other.nominal->GetDeclNode()) return false;
    if (kind != Kind::UNION) return members == other.members;
    return std::all_of(members.begin(), members.end(), [&](auto const &member) {
        return std::find(other.members.begin(), other.members.end(), member) != other.members.end();
    });
}

// Keep rank handling identical to Type::ToAssemblerType/ToAssemblerTypeWithRank:
// arrays supply their own rank, while bounds and projections emit theirs.
class RuntimeTypeQuery final {
public:
    explicit RuntimeTypeQuery(Checker *checker) : checker_(checker) {}
    RuntimeType Read(Type *type, bool withRank = true)
    {
        using Kind = RuntimeType::Kind;
        checker_->Types().CheckType(type);
        if (type->IsTypeError()) return {Kind::INVALID};
        if (type->IsTypeAliasType()) {
            auto *alias = type->AsTypeAliasType();
            if (alias->GetTargetType() == nullptr || std::find(aliases_.begin(), aliases_.end(), alias) != aliases_.end()) {
                return {Kind::ANY};
            }
            aliases_.push_back(alias);
            auto result = Read(alias->GetTargetType(), withRank);
            aliases_.pop_back();
            return result;
        }
        if (type->IsTypeParameter()) return Read(type->AsTypeParameter()->GetConstraintType());
        if (type->IsWildcardType()) return Read(type->AsWildcardType()->GetUnderlying());
        if (type->IsReadonlyType()) return Read(type->AsReadonlyType()->GetUnderlying());
        if (type->IsNonNullishType()) return Read(type->AsNonNullishType()->GetUnderlying());
        if (type->IsAwaitedType()) return Read(type->AsAwaitedType()->GetUnderlying());
        if (type->IsReturnTypeUtilityType() || type->IsAnyType()) return {Kind::ANY};
        if (type->IsNeverType() || type->IsUndefinedType()) return {Kind::NEVER};
        if (type->IsNullType()) return {Kind::NULL_TYPE};
        if (type->IsPrimitiveType()) return {Kind::PRIMITIVE, Checker::TypeKind(type)};
        if (type->IsArrayType()) {
            auto *array = type->AsArrayType();
            auto element = Read(array->AssemblyElementType(), false);
            auto rank = withRank ? array->Rank() : 0U;
            if (rank == 0) return element;
            if (element.kind == Kind::ARRAY) {
                element.rank += rank;
                return element;
            }
            RuntimeType result {Kind::ARRAY};
            result.rank = rank;
            result.members.push_back(std::move(element));
            return result;
        }
        if (type->IsUnionType()) {
            auto *unionType = type->AsUnionType();
            auto const &snapshots = checker_->Queries().runtimeUnionTypes_;
            if (auto it = snapshots.find(unionType); it != snapshots.end()) return it->second;
            auto const &types = unionType->assemblerConstituentTypes_;
            ES2PANDA_ASSERT(!types.empty());
            if (types.size() == 1) return Read(types[0]);
            RuntimeType result {Kind::UNION};
            for (auto *member : types) result.members.push_back(Read(member));
            return result;
        }
        if (type->IsTupleType()) return Read(type->AsTupleType()->GetWrapperType(), false);
        if (type->IsFunctionType()) {
            // CreateArrowType chooses its emitted class from exactly this arity.
            auto *signature = type->AsFunctionType()->ArrowSignature();
            return Read(checker_->GlobalBuiltinFunctionType(signature->MinArgCount(), signature->HasRestParameter()), false);
        }
        if (type->IsStringType()) type = checker_->GlobalBuiltinStringType();
        if (type->IsBigIntType()) type = checker_->GlobalBuiltinBigIntType();
        ES2PANDA_ASSERT(type->IsObjectType());
        RuntimeType result {Kind::NOMINAL};
        result.nominal = type->AsObjectType();
        return result;
    }
private:
    Checker *checker_;
    std::vector<TypeAliasType *> aliases_;
};

RuntimeType GetRuntimeType(Checker *checker, Type const *type)
{
    return RuntimeTypeQuery(checker).Read(const_cast<Type *>(type));
}
}  // namespace ark::es2panda::checker
