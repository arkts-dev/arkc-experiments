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
#include "checker/declarations.h"
#include "checker/queryCacheScope.h"
#include "checker/typeCreation.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/awaitedType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/returnTypeUtilityType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/partialTypeConstruction.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/scriptFunctionSignature.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expression.h"
#include "ir/expressions/functionExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/objectExpression.h"
#include "ir/statements/throwStatement.h"
#include "ir/ts/tsInterfaceBody.h"
#include "ir/ts/tsInterfaceDeclaration.h"
#include "ir/ts/tsInterfaceHeritage.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "varbinder/binder.h"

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

static bool ValidBaseTypeOfRequiredAndPartial(Type *type)
{
    return type->IsObjectType() && type->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE | ObjectFlags::CLASS);
}

static bool InvalidBaseTypeOfRequiredPartialAndReadonly(Type *type, const std::string_view &utilityType)
{
    if (utilityType == compiler::Signatures::PARTIAL_TYPE_NAME ||
        utilityType == compiler::Signatures::REQUIRED_TYPE_NAME ||
        utilityType == compiler::Signatures::READONLY_TYPE_NAME) {
        return !(type->IsObjectType() &&
                 type->AsObjectType()->HasObjectFlag(ObjectFlags::INTERFACE | ObjectFlags::CLASS));
    }
    return false;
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

    if ((utilityType == compiler::Signatures::PARTIAL_TYPE_NAME ||
         utilityType == compiler::Signatures::REQUIRED_TYPE_NAME) &&
        !ValidBaseTypeOfRequiredAndPartial(baseType)) {
        LogError(diagnostic::MUST_BE_CLASS_INTERFACE_TYPE, {utilityType}, typeParams->Start());
        return GlobalTypeError();
    }

    if (InvalidBaseTypeOfRequiredPartialAndReadonly(baseType, utilityType)) {
        LogError(diagnostic::MUST_BE_CLASS_INTERFACE_TYPE, {utilityType}, typeParams->Start());
        return GlobalTypeError();
    }

    if (utilityType == compiler::Signatures::PARTIAL_TYPE_NAME) {
        return CreatePartialType(baseType);
    }

    if (utilityType == compiler::Signatures::READONLY_TYPE_NAME) {
        return GetReadonlyType(baseType);
    }

    if (utilityType == compiler::Signatures::REQUIRED_TYPE_NAME) {
        return HandleRequiredType(baseType);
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

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Partial utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+

ObjectType *Checker::CreateObjectUtilityView(ObjectType *source, ObjectType *carrier, bool removeNullish, bool optional,
                                             bool readonly)
{
    auto *checker = this;
    auto *allocator = checker->Allocator();
    auto *existing = source->GetUtilityProjection();
    auto *origin = existing == nullptr ? source : existing->source;
    std::stringstream key;
    key << "@projection:" << carrier << ':' << removeNullish << ':' << optional << ':' << readonly;
    if (auto *cached = checker->Types().FindObjectInstantiation(origin, key.str()); cached != nullptr) {
        return cached;
    }
    auto *projection = allocator->New<UtilityProjection>(UtilityProjection {origin, removeNullish, optional});
    auto flags = static_cast<ObjectFlags>(carrier->GetObjectFlags() & ~ObjectFlags::RESOLVED_HEADER);
    // Preserve the carrier's concrete type family (including enums and Array).
    auto *view = carrier->GetDeclNode() != nullptr
                     ? checker->CreateObjectType(carrier->GetDeclNode(), flags, projection, readonly, carrier)
                     : allocator->New<ObjectType>(checker->Types(), allocator, carrier->Name(), carrier->internalName_,
                                                  nullptr, flags, projection, readonly, TypeFlag::NONE, carrier);
    view->SetVariable(carrier->Variable());
    view->SetEnclosingType(carrier->EnclosingType());
    view->SetTypeArguments(ArenaVector<Type *>(carrier->TypeArguments()));
    // Reserve the projection identity before expanding inherited projections.
    // No members are copied or marked complete during this construction.
    checker->Types().CacheObjectInstantiation(origin, key.str(), view);
    ConstructObjectHeader(checker, carrier, view, {});
    return view;
}

Type *Checker::CreatePartialType(Type *type)
{
    if (type->IsTypeError() || type->IsNeverType() || type->IsAnyType()) {
        return type;
    }
    ES2PANDA_ASSERT(type->IsObjectType());
    auto *source = type->AsObjectType();
    auto *projection = source->GetUtilityProjection();
    if (source->IsPartial() && (projection == nullptr || projection->optional)) {
        return source;
    }
    auto *origin = projection == nullptr ? source : projection->source;
    auto *declaration = origin->Variable()->TsType()->AsObjectType();
    auto *partial = compiler::BuildPartialTypeDeclaration(this, declaration, declaration->GetDeclNode());
    if (partial->IsTypeError()) {
        return partial;
    }
    if (!origin->TypeArguments().empty()) {
        partial = InstantiateType(this, partial->AsObjectType(), ArenaVector<Type *>(origin->TypeArguments()),
                                  origin->GetDeclNode()->Start());
        if (partial->IsTypeError()) {
            return partial;
        }
    }
    return CreateObjectUtilityView(origin, partial->AsObjectType(), projection != nullptr && projection->removeNullish,
                                   true, source->HasTypeFlag(TypeFlag::READONLY));
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Readonly utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
Type *Checker::GetReadonlyType(Type *type)
{
    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::READONLY)>();
    if (const auto found = typeCache.find(type); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, type](Type *readonlyType) {
        typeCache.emplace(type, readonlyType);
        return readonlyType;
    };

    ES2PANDA_ASSERT(type != nullptr);
    if (type->HasTypeFlag(TypeFlag::READONLY)) {
        return type;
    }
    if (type->IsDifferenceType() || type->IsIntersectionType()) {
        // Qualification is not an injective set mapping. In particular, mapping
        // both operands then subtracting could erase writable values merely
        // because their readonly views coincide. Preserve the symbolic operand.
        return cacheType(Allocator()->New<ReadonlyType>(Types(), type));
    }
    if (type->IsArrayType()) {
        auto *array = type->AsArrayType();
        return cacheType(CreateArrayType(array->ElementType(), array->IsValueArray(), true));
    }
    if (type->IsTupleType()) {
        auto const &elements = type->AsTupleType()->GetTupleTypesList();
        return cacheType(CreateTupleType(Span<Type *const>(elements.data(), elements.size()), true));
    }

    if (type->IsObjectType()) {
        if (type->IsStringLiteralType()) {
            auto *literal = Allocator()->New<StringType>(Types(), Allocator(), GlobalBuiltinStringType(),
                                                         type->AsStringType()->GetValue(), true);
            return cacheType(literal);
        }
        auto *source = type->AsObjectType();
        auto *projection = source->GetUtilityProjection();
        auto *carrier = projection == nullptr ? source : source->GetBaseType();
        return cacheType(CreateObjectUtilityView(source, carrier, projection != nullptr && projection->removeNullish,
                                                 projection != nullptr && projection->optional, true));
    }

    if (type->IsTypeParameter()) {
        return cacheType(Allocator()->New<ReadonlyType>(Types(), type->AsTypeParameter()));
    }

    if (type->IsUnionType()) {
        std::vector<Type *> unionTypes;
        for (auto *t : type->AsUnionType()->ConstituentTypes()) {
            unionTypes.emplace_back(GetReadonlyType(t));
        }
        return cacheType(checker::CreateUnionType(this, std::move(unionTypes)));
    }

    return type;
}

// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
// Required utility type
// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
Type *Checker::HandleRequiredType(Type *typeToBeRequired)
{
    if (typeToBeRequired->IsStringLiteralType()) {
        return typeToBeRequired;
    }
    auto &typeCache = CachedUtilityTypes<static_cast<std::size_t>(UtilityType::REQUIRED)>();
    if (const auto found = typeCache.find(typeToBeRequired); found != typeCache.end()) {
        return found->second;
    }

    auto const cacheType = [&typeCache, typeToBeRequired](Type *requiredType) {
        typeCache.emplace(typeToBeRequired, requiredType);
        return requiredType;
    };

    if (typeToBeRequired->IsUnionType()) {
        std::vector<Type *> unionTypes;
        for (auto *type : typeToBeRequired->AsUnionType()->ConstituentTypes()) {
            if (type->IsObjectType()) {
                type = HandleRequiredType(type);
            }

            if (type->IsNullType() || type->IsUndefinedType()) {
                continue;
            }

            unionTypes.emplace_back(type);
        }

        return cacheType(checker::CreateUnionType(this, std::move(unionTypes)));
    }

    // Required projects a nominal object, including an open generic C<T>.
    // The source entry point rejects Required<T> on a bare logical parameter;
    // retaining a per-reference parameter flag here had no valid source producer.
    // Nested parameters instead remain in the projection's immutable source.
    auto *source = typeToBeRequired->AsObjectType();
    auto *projection = source->GetUtilityProjection();
    auto *carrier = projection == nullptr ? source : source->GetBaseType();
    return cacheType(CreateObjectUtilityView(source, carrier, true, false, source->HasTypeFlag(TypeFlag::READONLY)));
}

static bool StringEqualsPropertyName(const util::StringView pname1, const ir::Expression *const prop2Key)
{
    util::StringView pname2;
    if (prop2Key->IsStringLiteral()) {
        pname2 = prop2Key->AsStringLiteral()->Str();
    } else if (prop2Key->IsIdentifier()) {
        pname2 = prop2Key->AsIdentifier()->Name();
    }

    return pname1 == pname2;
}

void Checker::ValidateObjectLiteralForRequiredType(const ObjectType *const requiredType,
                                                   const ir::ObjectExpression *const initObjExpr)
{
    auto initObjExprContainsField = [&initObjExpr](const util::StringView pname1) {
        return std::find_if(initObjExpr->Properties().begin(), initObjExpr->Properties().end(),
                            [&pname1](const ir::Expression *const initProp) {
                                return StringEqualsPropertyName(pname1, initProp->AsProperty()->Key());
                            }) != initObjExpr->Properties().end();
    };

    if (requiredType->HasObjectFlag(ObjectFlags::INTERFACE)) {
        for (const auto *method : requiredType->GetDeclNode()->AsTSInterfaceDeclaration()->Body()->Body()) {
            if (!method->IsMethodDefinition()) {
                continue;
            }
            auto *func = method->AsMethodDefinition()->Function();
            ES2PANDA_ASSERT(func != nullptr);
            if (!func->IsGetter()) {
                continue;
            }

            auto fieldname = method->AsMethodDefinition()->Key()->AsIdentifier()->Name();
            if (!initObjExprContainsField(fieldname)) {
                LogError(diagnostic::REQUIRED_PROP_MISSING_INIT, {fieldname, requiredType->Name()},
                         initObjExpr->Start());
            }
        }

        return;
    }

    for (const auto &[propName, _] : requiredType->InstanceFields(this)) {
        if (!initObjExprContainsField(propName)) {
            LogError(diagnostic::REQUIRED_PROP_MISSING_INIT, {propName, requiredType->Name()}, initObjExpr->Start());
        }
    }
}

}  // namespace ark::es2panda::checker
