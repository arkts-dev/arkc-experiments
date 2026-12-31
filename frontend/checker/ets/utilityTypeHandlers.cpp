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
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/typeRelation.h"
#include "generated/signatures.h"
#include "ir/ets/typeReference.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "varbinder/variable.h"

#include <algorithm>
#include <vector>

namespace ark::es2panda::checker {

static void ValidateReturnTypeUtilityType(Checker *checker, const Type *typeToValidate, const Type *baseType,
                                          const ir::TSTypeParameterInstantiation *typeParams);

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

static Type *ResolveBuiltin(Checker *checker, lexer::TokenType keyword)
{
    using TT = lexer::TokenType;
    switch (keyword) {
        case TT::KEYW_BYTE:
            return checker->GlobalByteBuiltinType();
        case TT::KEYW_SHORT:
            return checker->GlobalShortBuiltinType();
        case TT::KEYW_INT:
            return checker->GlobalIntBuiltinType();
        case TT::KEYW_LONG:
            return checker->GlobalLongBuiltinType();
        case TT::KEYW_FLOAT:
            return checker->GlobalFloatBuiltinType();
        case TT::KEYW_NUMBER:
        case TT::KEYW_DOUBLE:
            return checker->GlobalDoubleBuiltinType();
        case TT::KEYW_BOOLEAN:
            return checker->GlobalBooleanBuiltinType();
        case TT::KEYW_CHAR:
            return checker->GlobalCharBuiltinType();
        case TT::KEYW_STRING:
            return checker->GlobalBuiltinStringType();
        case TT::KEYW_OBJECT:
            return checker->GlobalObjectType();
        case TT::KEYW_BIGINT:
            return checker->GlobalBuiltinBigIntType();
        case TT::KEYW_VOID:
            return checker->GlobalUndefinedType();
        default:
            ES2PANDA_UNREACHABLE();
    }
}

Type *Checker::ResolveIntrinsicType(ir::TypeReference *reference)
{
    using Names = compiler::Signatures;
    auto *ident = reference->TargetName();
    auto name = ident->Variable()->Name();
    auto *args = reference->TypeArguments();
    auto builtin = ident->Variable()->Declaration()->AsIntrinsicTypeDecl()->Builtin();
    if (builtin != lexer::TokenType::LITERAL_IDENT || name == Names::ANY_TYPE_NAME) {
        if (args != nullptr) {
            LogError(diagnostic::NON_GENERIC_TYPE, {name}, ident->Start());
            return GlobalTypeError();
        }
        return name == Names::ANY_TYPE_NAME ? GlobalAnyType() : ResolveBuiltin(this, builtin);
    }
    if (args == nullptr || args->Params().size() != 1) {
        LogError(diagnostic::BUILTIN_TYPE_ARGUMENT_COUNT, {name}, ident->Start());
        return GlobalTypeError();
    }

    Type *argument = Analyzer().CheckNode(args->Params()[0]);
    if (ContainsTypeError(argument)) {
        return GlobalTypeError();
    }
    if (name == Names::FIXED_ARRAY_TYPE_NAME) {
        return CreateArrayType(MaybeBoxType(argument), false);
    }
    if (name == Names::VALUE_ARRAY_TYPE_NAME) {
        if (!MaybeUnboxType(argument)->IsPrimitiveType()) {
            LogError(diagnostic::INVALID_VALUE_ARRAY_ELEMENT_TYPE, {}, reference->Start());
            return GlobalTypeError();
        }
        return CreateArrayType(argument, true);
    }
    if (name == Names::NON_NULLABLE_TYPE_NAME) {
        return GetNonNullishType(argument);
    }
    if (name == Names::AWAITED_TYPE_NAME) {
        if (HasUnresolvedRecursiveAlias(argument)) {
            LogError(diagnostic::CYCLIC_TYPE_ALIAS, {}, args->Start());
            return GlobalTypeError();
        }
        return HandleAwaitedUtilityType(argument);
    }
    ES2PANDA_ASSERT(name == Names::RETURN_TYPE_TYPE_NAME);
    auto *result = HandleReturnTypeUtilityType(argument);
    ValidateReturnTypeUtilityType(this, result, argument, args);
    return result;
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
        checker->LogError(diagnostic::INVALID_RETURN_TYPE_ARGUMENT, {baseType}, typeParams->Start());
    }
}

}  // namespace ark::es2panda::checker
