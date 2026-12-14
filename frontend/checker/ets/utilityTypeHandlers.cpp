/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

#include "checker/checker.h"
#include "checker/queryCacheScope.h"
#include "checker/typeCreation.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/typeRelation.h"
#include "generated/signatures.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"

#include <algorithm>
#include <optional>
#include <vector>

namespace ark::es2panda::checker {

static void ValidateReturnTypeUtilityType(Checker *checker, const Type *typeToValidate, const Type *baseType,
                                          const ir::TSTypeParameterInstantiation *typeParams);

static std::optional<ir::TypeNode *> GetUtilityTypeTypeParamNode(
    Checker *checker, const ir::TSTypeParameterInstantiation *const typeParams, const std::string_view &utilityTypeName)
{
    if (typeParams->Params().size() != 1) {
        checker->LogError(diagnostic::UTIL_TYPE_INVALID_TYPE_PARAM_COUNT, {utilityTypeName}, typeParams->Start());
        return std::nullopt;
    }
    return typeParams->Params().front();
}

static bool HasUnresolvedRecursiveAlias(const Type *type)
{
    bool hasUnresolvedRecursiveAlias = false;

    type->IterateRecursivelyPreorder([&hasUnresolvedRecursiveAlias](const Type *child) {
        if (hasUnresolvedRecursiveAlias || child == nullptr || !child->IsTypeAliasType()) {
            return;
        }

        auto *aliasType = child->AsTypeAliasType();
        hasUnresolvedRecursiveAlias = aliasType->IsRecursive() && aliasType->GetTargetType() == nullptr;
    });

    return hasUnresolvedRecursiveAlias;
}

Type *Checker::HandleUtilityTypeParameterNode(const ir::TSTypeParameterInstantiation *const typeParams,
                                              const ir::Identifier *const ident)
{
    if (typeParams == nullptr) {
        LogError(diagnostic::USING_RESERVED_NAME_AS_VARIABLE_OR_TYPE_NAME, {ident->Name().Utf8()}, ident->Start());
        return GlobalTypeError();
    }
    const std::string_view &utilityType = ident->Name().Utf8();
    std::optional<ir::TypeNode *> possiblyTypeParam = GetUtilityTypeTypeParamNode(this, typeParams, utilityType);
    if (!possiblyTypeParam.has_value()) {
        return GlobalTypeError();
    }

    Type *baseType = Analyzer().CheckNode(possiblyTypeParam.value());

    if (baseType->IsTypeError()) {
        return baseType;
    }

    if (utilityType == compiler::Signatures::AWAITED_TYPE_NAME && HasUnresolvedRecursiveAlias(baseType)) {
        LogError(diagnostic::CYCLIC_ALIAS, {}, typeParams->Start());
        return GlobalTypeError();
    }

    if (utilityType == compiler::Signatures::AWAITED_TYPE_NAME) {
        return HandleAwaitedUtilityType(baseType);
    }

    if (utilityType == compiler::Signatures::RETURN_TYPE_TYPE_NAME) {
        auto *returnType = HandleReturnTypeUtilityType(baseType);
        ValidateReturnTypeUtilityType(this, returnType, baseType, typeParams);
        return returnType;
    }

    LogError(diagnostic::UTILITY_TYPE_UNIMPLEMENTED, {}, typeParams->Start());
    return baseType;
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Awaited utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
bool Checker::IsPromiseType(Type *type)
{
    ES2PANDA_ASSERT(type);

    return Relation()->IsSubtypeOf(type, CreatePromiseOf(GlobalAnyType())) &&
           !Relation()->IsIdenticalTo(GlobalNeverType(), type);
}

/**
 * NOTE(knazarov): Needed to cover cases when spec requires type to be Promise<T> or T,
 * Since UnwrapPromiseType implements Awaited semantics, which unwrap recursively;
 */
Type *Checker::PromiseTypeArg(checker::ObjectType *type)
{
    ES2PANDA_ASSERT(type);
    ES2PANDA_ASSERT(type->IsObjectType());
    ES2PANDA_ASSERT(IsPromiseType(type));
    ES2PANDA_ASSERT(type->AsObjectType()->TypeArguments().size() == 1);

    return type->AsObjectType()->TypeArguments()[0];
}

Type *Checker::UnwrapPromiseType(checker::Type *type)
{
    Type *promiseType = GlobalBuiltinPromiseType();
    while (type->IsObjectType() && (type->AsObjectType()->GetOriginalBaseType() == promiseType)) {
        type = type->AsObjectType()->TypeArguments().at(0);
    }

    if (!type->IsUnionType()) {
        return type;
    }
    const auto &ctypes = type->AsUnionType()->ConstituentTypes();
    auto it = std::find_if(ctypes.begin(), ctypes.end(), [promiseType](checker::Type *t) {
        return t == promiseType || (t->IsObjectType() && (t->AsObjectType()->GetBaseType() == promiseType));
    });
    if (it == ctypes.end()) {
        return type;
    }
    auto newCTypes = std::vector<Type *>(ctypes.begin(), ctypes.end());
    do {
        size_t index = it - ctypes.begin();
        newCTypes[index] = UnwrapPromiseType(ctypes[index]);
        ++it;
        it = std::find_if(it, ctypes.end(), [promiseType](checker::Type *t) {
            return t == promiseType || (t->IsObjectType() && (t->AsObjectType()->GetBaseType() == promiseType));
        });
    } while (it != ctypes.end());
    return checker::CreateUnionType(this, std::move(newCTypes));
}

Type *Checker::HandleAwaitedUtilityType(Type *input)
{
    auto &cache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::AWAITED)>();
    if (auto found = cache.find(input); found != cache.end())
        return found->second;
    QueryCacheScope publication;
    if (input->IsAnyType() || input->IsAwaitedType() || input->IsTypeError())
        return input;
    auto projection = ClassifyLegacyAwaitedInput(Types(), input);
    if (projection.kind == LegacyAwaitedInput::Kind::VALUE)
        return input;
    if (input->IsTypeParameter()) {
        auto *bound = Relation()->GetConversionBound(input);
        auto identityOnBound = [&](const auto &check, Type const *type) -> bool {
            if (type->IsUnionType()) {
                auto const &members = type->AsUnionType()->ConstituentTypes();
                return std::all_of(members.begin(), members.end(), [&](auto *member) { return check(check, member); });
            }
            auto *value = MaybeUnboxType(type);
            return value->IsPrimitiveType() || value->IsStringType() || value->IsBigIntType() ||
                   value->IsNullType() || value->IsUndefinedType() || value->IsNeverType();
        };
        if (bound != nullptr && identityOnBound(identityOnBound, bound)) {
            return input;
        }
    }
    // Reserve the exact immutable operator before traversing recursive syntax.
    // Proved Promise membership never licenses downcasting a utility to Object.
    auto *deferred = Allocator()->New<AwaitedType>(Types(), input);
    cache.emplace(input, deferred);
    Type *result = deferred;
    if (input->IsTypeAliasType()) {
        auto *target = input->AsTypeAliasType()->GetTargetType();
        if (target == nullptr)
            QueryCacheScope::MarkIncomplete();
        else
            result = HandleAwaitedUtilityType(target);
    } else if (input->IsUnionType()) {
        std::vector<Type *> values;
        for (auto *part : input->AsUnionType()->ConstituentTypes())
            values.push_back(HandleAwaitedUtilityType(part));
        result = CreateUnionType(this, std::move(values));
    } else {
        if (projection.kind == LegacyAwaitedInput::Kind::PROMISE)
            result = HandleAwaitedUtilityType(projection.payload);
    }
    if (publication.IsComplete())
        cache[input] = result;
    else
        cache.erase(input);
    return result;
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// ReturnType utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+

Type *Checker::HandleReturnTypeUtilityType(Type *baseType)
{
    if (baseType->IsArrowType()) {
        auto *const funcTypeSig = baseType->AsArrowType()->ArrowSignature();
        return funcTypeSig->ReturnType();
    }

    if (baseType->IsNeverType()) {
        return baseType;
    }

    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::RETURN_TYPE)>();
    if (const auto found = typeCache.find(baseType); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, baseType](Type *returnType) {
        typeCache.emplace(baseType, returnType);
        return returnType;
    };

    if (baseType->IsTypeParameter()) {
        if (!Relation()->IsSubtypeOf(baseType->AsTypeParameter()->GetConstraintType(), GlobalBuiltinFunctionType())) {
            return GlobalTypeError();
        }

        return cacheType(Allocator()->New<ReturnTypeUtilityType>(Types(), baseType->AsTypeParameter()));
    }

    if (baseType->IsUnionType()) {
        std::vector<Type *> returnTypes;
        for (Type *type : baseType->AsUnionType()->ConstituentTypes()) {
            auto *constituentRetType = HandleReturnTypeUtilityType(type);
            if (constituentRetType->IsTypeError()) {
                return constituentRetType;
            }
            returnTypes.push_back(constituentRetType);
        }
        return cacheType(checker::CreateUnionType(this, std::move(returnTypes)));
    }

    if (Relation()->IsIdenticalTo(baseType, GlobalBuiltinFunctionType())) {
        return cacheType(GlobalAnyType());
    }

    return GlobalTypeError();
}

static void ValidateReturnTypeUtilityType(Checker *checker, const Type *typeToValidate, const Type *baseType,
                                          const ir::TSTypeParameterInstantiation *const typeParams)
{
    if (typeToValidate->IsTypeError()) {
        checker->LogError(diagnostic::RETURN_TYPE_UTILITY_INCORRECT_PARAM, {baseType}, typeParams->Start());
    }
}

}  // namespace ark::es2panda::checker
