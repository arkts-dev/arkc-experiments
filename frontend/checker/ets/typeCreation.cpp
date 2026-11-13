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

#include "checker/typeCreation.h"
#include "ir/base/methodDefinition.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/scriptFunction.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "checker/checker.h"

#include "checker/types/ets/unionType.h"
#include "util/helpers.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/types/typeError.h"
#include "ir/statements/annotationDeclaration.h"
#include "util/perfMetrics.h"

#include <compiler/lowering/phase.h>

namespace ark::es2panda::checker {
// #22951: proper this type implementation
static void HackThisParameterInExtensionFunctionInvoke(checker::Checker *checker, ObjectType *interface,
                                                       std::string &invokeName)
{
    auto *property = interface->AsObjectType()->GetOwnProperty<checker::PropertyType::INSTANCE_METHOD>(
        checker, util::StringView(invokeName));
    ES2PANDA_ASSERT(property != nullptr);
    auto *tsType = property->TsType();
    ES2PANDA_ASSERT(tsType != nullptr);
    auto &callSigsOfInvoke0 = tsType->AsFunctionType()->CallSignatures();
    for (auto sig : callSigsOfInvoke0) {
        sig->AddSignatureFlag(SignatureFlags::THIS_RETURN_TYPE);
    }
}

static ObjectType *FunctionTypeToFunctionalInterfaceType(Checker *checker, Signature *signature, size_t arity)
{
    // #22951: remove flags that affect ObjectType::Substitute
    bool isExtensionHack = signature->HasSignatureFlag(SignatureFlags::EXTENSION_FUNCTION);

    if (signature->RestVar() != nullptr) {
        auto sigParamsSize = signature->Params().size();
        auto nPosParams = arity < sigParamsSize ? arity : sigParamsSize;
        auto *functionN = checker->GlobalBuiltinFunctionType(nPosParams, true);

        if (nPosParams >= checker->GetGlobalTypesHolder()->VariadicFunctionTypeThreshold()) {
            return functionN;
        }

        auto substitution = Substitution {};
        ES2PANDA_ASSERT(functionN != nullptr && nPosParams <= functionN->TypeArguments().size());
        for (size_t i = 0; i < nPosParams; i++) {
            substitution.emplace(functionN->TypeArguments()[i]->AsTypeParameter(), signature->Params()[i]->TsType());
        }
        auto *elementType = !signature->RestVar()->TsType()->IsTupleType()
                                ? checker->GetElementTypeOfArray(signature->RestVar()->TsType())
                                : checker->GlobalAnyType();
        substitution.emplace(functionN->TypeArguments()[nPosParams]->AsTypeParameter(), elementType);
        substitution.emplace(functionN->TypeArguments()[nPosParams + 1]->AsTypeParameter(), signature->ReturnType());
        auto result = functionN->Substitute(checker->Relation(), &substitution, true, isExtensionHack);
        result->AddObjectFlag(checker::ObjectFlags::FUNCTIONAL);
        return result;
    }

    ES2PANDA_ASSERT(arity >= signature->MinArgCount() && arity <= signature->ArgCount());

    auto *funcIface = checker->GlobalBuiltinFunctionType(arity, false);
    if (arity >= checker->GetGlobalTypesHolder()->VariadicFunctionTypeThreshold()) {
        return funcIface;
    }

    auto substitution = Substitution {};
    for (size_t i = 0; i < arity; i++) {
        substitution.emplace(funcIface->TypeArguments()[i]->AsTypeParameter(), signature->Params()[i]->TsType());
    }
    substitution.emplace(funcIface->TypeArguments()[arity]->AsTypeParameter(), signature->ReturnType());
    auto result = funcIface->Substitute(checker->Relation(), &substitution, true, isExtensionHack);

    if (signature->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
        auto invokeName = checker->FunctionalInterfaceInvokeName(arity, false);
        HackThisParameterInExtensionFunctionInvoke(checker, result, invokeName);
    }

    result->AddObjectFlag(checker::ObjectFlags::FUNCTIONAL);
    return result;
}

ObjectType *ArrowToFunctionalInterface(Checker *checker, FunctionType *type)
{
    auto &cached = checker->CurrentChecker()->GetArrowToFuncInterfaces();

    auto found = cached.find(type);
    if (LIKELY(found != cached.end())) {
        return found->second;
    }
    return cached
        .emplace(type, FunctionTypeToFunctionalInterfaceType(checker, type->ArrowSignature(),
                                                             type->ArrowSignature()->MinArgCount()))
        .first->second;
}

ObjectType *ArrowToFunctionalInterface(Checker *checker, FunctionType *type, size_t arity)
{
    if (LIKELY(arity == type->ArrowSignature()->MinArgCount())) {
        return ArrowToFunctionalInterface(checker, type);
    }
    return FunctionTypeToFunctionalInterfaceType(checker, type->ArrowSignature(), arity);
}

FunctionType *MethodToArrow(Checker *checker, FunctionType *type)
{
    auto &cached = checker->CurrentChecker()->GetInvokeToArrowSignatures();

    auto found = cached.find(type);
    if (LIKELY(found != cached.end())) {
        return found->second;
    }

    ERROR_SANITY_CHECK(checker, !type->IsArrowType() && type->CallSignatures().size() == 1, return nullptr);
    return cached.emplace(type, checker->CreateArrowType(type->CallSignatures()[0])).first->second;
}

static std::string GetAssemblerTypeString(Type *type)
{
    std::stringstream ss;
    type->ToAssemblerTypeWithRank(ss);
    return ss.str();
}

static util::StringView AssemblyName(ArenaAllocator *allocator, ArenaVector<Type *> const &types)
{
    ES2PANDA_ASSERT(!types.empty());
    std::stringstream ss;
    if (types.size() == 1) {
        types[0]->ToAssemblerTypeWithRank(ss);
    } else {
        ss << "{U";
        for (size_t idx = 0; idx < types.size(); idx++) {
            if (idx != 0) {
                ss << ",";
            }
            if (types[idx]->IsNullType()) {
                ss << compiler::Signatures::NULL_ASSEMBLY_TYPE;
                continue;
            }
            types[idx]->ToAssemblerTypeWithRank(ss);
        }
        ss << "}";
    }
    return util::UString(ss.str(), allocator).View();
}

static void CanonicalAssemblyTypes(Checker *checker, ArenaVector<Type *> const &constituents,
                                   ArenaVector<Type *> &types)
{
    ES2PANDA_ASSERT(constituents.size() > 1);
    bool hasNull = false;
    for (auto *type : constituents) {
        ES2PANDA_ASSERT(!type->IsUnionType());
        if (type->IsUndefinedType()) {
            continue;
        }
        if (type->IsNullType() && !hasNull) {
            hasNull = true;
            types.push_back(type);
            continue;
        }
        if (type->IsTypeError()) {
            types.clear();
            types.push_back(checker->GlobalTypeError());
            return;
        }
        auto found = std::find_if(types.begin(), types.end(), [&type](Type *t) {
            return GetAssemblerTypeString(type) == GetAssemblerTypeString(t);
        });
        if (found == types.end()) {
            types.push_back(type);
        }
    }
    if (types.empty()) {
        types.push_back(checker->GlobalObjectType());
        return;
    }
    if (types.size() == 1) {
        return;
    }

    std::sort(types.begin(), types.end(),
              [](Type *a, Type *b) { return GetAssemblerTypeString(a) < GetAssemblerTypeString(b); });
}

static std::optional<Type *> LightMerge(TypeRelation *relation, Type *const t1, Type *const t2)
{
    auto *const checker = relation->GetChecker();
    auto *const never = checker->GetGlobalTypesHolder()->GlobalNeverType();

    if (util::Helpers::TypeContainsParameterUnderInference(t1) ||
        util::Helpers::TypeContainsParameterUnderInference(t2)) {
        return std::nullopt;
    }

    // Merge the same type to one in the union.
    if (relation->IsIdenticalTo(t1, t2)) {
        return t1;
    }

    // Clear the non-readonly type or the never type in the union.
    if (relation->IsReadonlyTypeOf(t1, t2) || t2 == never) {
        return t1;
    }

    if (relation->IsReadonlyTypeOf(t2, t1) || t1 == never) {
        return t2;
    }

    // Merge the string literal types to string type in the union.
    if (!t1->IsStringType() || !t2->IsStringType()) {
        return std::nullopt;
    }

    if (t1->IsConstantType() && t2->IsConstantType()) {
        // type identical situation had been excluded before.
        return std::nullopt;
    }
    return t1->IsConstantType() ? t2 : t1;
}

static std::optional<Type *> MergeSubTypes(TypeRelation *relation, Type *const t1, Type *const t2)
{
    if (util::Helpers::TypeContainsParameterUnderInference(t1) ||
        util::Helpers::TypeContainsParameterUnderInference(t2)) {
        return std::nullopt;
    }

    // Do Super-Sub type merge.
    if (relation->IsSupertypeOf(t1, t2)) {
        return t1;
    }
    if (relation->IsSupertypeOf(t2, t1)) {
        return t2;
    }
    return std::nullopt;
}

template <typename MergeFn>
static void MergeTypes(ArenaVector<Type *> &types, TypeRelation *relation, MergeFn &&tryMerge)
{
    for (auto cmpIt = types.begin(); cmpIt != types.end(); ++cmpIt) {
        auto it = std::next(cmpIt);
        while (it != types.end()) {
            if (auto merged = tryMerge(relation, *cmpIt, *it); !merged) {
                ++it;
            } else if (*merged == *cmpIt) {
                it = types.erase(it);
            } else {
                cmpIt = types.erase(cmpIt);
                it = cmpIt != types.end() ? std::next(cmpIt) : cmpIt;
            }
        }
    }
}

static void ReduceUnion(TypeRelation *relation, ArenaVector<Type *> &types, bool needSubtypeReduction)
{
    std::size_t const initialSz = types.size();
    for (std::size_t i = 0U; i < initialSz; ++i) {
        auto ct = types[i];
        ES2PANDA_ASSERT(ct != nullptr);
        if (ct->IsUnionType()) {
            auto const &otherTypes = ct->AsUnionType()->ConstituentTypes();
            types.insert(types.end(), otherTypes.begin(), otherTypes.end());
            types[i] = nullptr;
        }
    }

    // Remove nullptrs
    types.erase(std::remove_if(types.begin(), types.end(), [](Type *ct) { return ct == nullptr; }), types.end());

    // Do normalization
    if (!needSubtypeReduction) {
        MergeTypes(types, relation, LightMerge);
    } else {
        MergeTypes(types, relation, MergeSubTypes);
    }
}

Type *CreateUnionType(Checker *checker, Span<Type *const> constituentTypes, bool needSubtypeReduction)
{
    if (constituentTypes.empty()) {
        return nullptr;
    }
    std::stringstream ss;
    ss << needSubtypeReduction;
    for (auto t : constituentTypes) {
        ss << ":" << t;
    }
    auto hash = ss.str();
    auto &cache = checker->Queries().unionInstantiationCacheMap_;
    if (auto it = cache.find(hash); it != cache.end()) {
        return it->second;
    }
    auto *allocator = checker->Allocator();
    ArenaVector<Type *> constituents(allocator->Adapter());
    constituents.assign(constituentTypes.begin(), constituentTypes.end());
    ReduceUnion(checker->Relation(), constituents, needSubtypeReduction);
    if (constituents.size() == 1) {
        cache.insert({hash, constituents.front()});
        return constituents.front();
    }
    Type *normalized = nullptr;
    if (!needSubtypeReduction) {
        std::vector<Type *> tobeNormalized(constituentTypes.begin(), constituentTypes.end());
        normalized = CreateUnionType(checker, Span<Type *const>(tobeNormalized), true);
    }
    auto *type = allocator->New<UnionType>(allocator, std::move(constituents), normalized);
    ES2PANDA_ASSERT(type->constituentTypes_.size() > 1);
    // Apparent-type queries retain their existing recursive publication schedule.
    // Assembly preparation finishes before this operation returns; this is not
    // yet an immutable, independently published query result.
    auto &assemblyTypes = type->assemblerConstituentTypes_;
    if (type->IsNormalizedUnion()) {
        auto *apparent = checker->GetApparentType(type);
        if (!apparent->IsUnionType()) {
            assemblyTypes.push_back(apparent);
        } else if (apparent != type) {
            auto const &other = apparent->AsUnionType()->assemblerConstituentTypes_;
            assemblyTypes.insert(assemblyTypes.begin(), other.begin(), other.end());
        } else {
            CanonicalAssemblyTypes(checker, type->ConstituentTypes(), assemblyTypes);
        }
        type->assemblerTypeCache_ = AssemblyName(allocator, assemblyTypes);
    } else if (!normalized->IsUnionType()) {
        type->assemblerTypeCache_ = util::UString(normalized->ToAssemblerType(), allocator).View();
    } else {
        auto const &other = normalized->AsUnionType()->assemblerConstituentTypes_;
        assemblyTypes.assign(other.begin(), other.end());
        type->assemblerTypeCache_ = AssemblyName(allocator, assemblyTypes);
    }
    if (needSubtypeReduction) {
        auto ut = type->GetAssemblerType().Mutf8();
        if (std::count_if(ut.begin(), ut.end(), [](char c) { return c == ','; }) > 0) {
            checker->UnionAssemblerTypes().insert(type->GetAssemblerType());
        }
    }
    cache.insert({hash, type});
    return type;
}


BigIntType *Checker::CreateBigIntLiteralType(util::StringView value)
{
    return Allocator()->New<BigIntType>(Allocator(), GlobalBuiltinBigIntType(), &Types(), value);
}

StringType *Checker::CreateStringLiteralType(util::StringView value)
{
    auto valueString = std::string(value);
    auto it = stringLiteralTypes_.find(valueString);
    if (it != stringLiteralTypes_.end()) {
        // Key found
        return it->second;
    }

    // Key not found
    StringType *newValue = Allocator()->New<StringType>(Allocator(), GlobalBuiltinStringType(), &Types(), value);
    stringLiteralTypes_.emplace(std::move(valueString), newValue);
    return newValue;
}

ResizableArrayType *Checker::CreateMultiDimResizableArrayType(Type *element, size_t dimSize)
{
    ObjectType *type = GlobalBuiltinResizableArrayType();
    ES2PANDA_ASSERT(type != nullptr);
    ResizableArrayType *const arrayType = type->AsResizableArrayType();
    ES2PANDA_ASSERT(arrayType->TypeArguments().size() == 1U);

    Type *baseArrayType = element;
    ES2PANDA_ASSERT(!element->IsPrimitiveType());

    for (size_t dim = 0; dim < dimSize; ++dim) {
        auto tmpSubstitution = Substitution {};
        EmplaceSubstituted(&tmpSubstitution, arrayType->TypeArguments()[0]->AsTypeParameter()->GetOriginal(),
                           baseArrayType);
        baseArrayType = arrayType->Substitute(Relation(), &tmpSubstitution);
    }
    return baseArrayType->AsResizableArrayType();
}

ResizableArrayType *Checker::CreateResizableArrayType(Type *element)
{
    ObjectType *type = GlobalBuiltinResizableArrayType();
    ES2PANDA_ASSERT(type != nullptr);
    ResizableArrayType *arrayType = type->AsResizableArrayType();
    ES2PANDA_ASSERT(arrayType->TypeArguments().size() == 1U);

    auto substitution = Substitution {};
    ES2PANDA_ASSERT(!element->IsPrimitiveType());
    EmplaceSubstituted(&substitution, arrayType->TypeArguments()[0]->AsTypeParameter()->GetOriginal(), element);
    return arrayType->Substitute(Relation(), &substitution)->AsResizableArrayType();
}

ArrayType *Checker::CreateArrayType(Type *elementType, bool isValueArray)
{
    auto [arrayType, inserted] = types_.InternArray(
        elementType, isValueArray, isValueArray ? MaybeUnboxType(elementType) : elementType);
    if (inserted) {
        CreateBuiltinArraySignature(arrayType, arrayType->Rank());
    }

    return arrayType;
}

static ObjectType *PrepareTupleWrapper(Checker *checker, ArenaVector<Type *> const &elements)
{
    auto typeSize = elements.size();
    auto *type = checker->GlobalBuiltinTupleType(typeSize);

    auto const &typeArguments = type->TypeArguments();
    typeSize = typeArguments.size();  // We can have more actual parameters than type arguments!

    Substitution substitution {};
    for (std::size_t i = 0U; i < typeSize; ++i) {
        ES2PANDA_ASSERT(typeArguments[i]->IsTypeParameter());
        substitution.emplace(typeArguments[i]->AsTypeParameter(), elements[i]);
    }

    return type->Substitute(checker->Relation(), &substitution);
}

Type *TupleType::Instantiate([[maybe_unused]] ArenaAllocator *allocator, [[maybe_unused]] TypeRelation *relation,
                             [[maybe_unused]] GlobalTypesHolder *globalTypes)
{
    auto *const checker = relation->GetChecker();
    ArenaVector<Type *> copiedElements(checker->Allocator()->Adapter());
    copiedElements.reserve(GetTupleTypesList().size());
    for (auto t : GetTupleTypesList()) {
        copiedElements.push_back(t->Instantiate(allocator, relation, globalTypes));
    }
    auto *wrapper = PrepareTupleWrapper(checker, copiedElements);
    auto *const tupleType = allocator->New<TupleType>(std::move(copiedElements), wrapper);
    ES2PANDA_ASSERT(tupleType != nullptr);
    tupleType->typeFlags_ = typeFlags_;
    return tupleType;
}

TupleType *Checker::CreateTupleType(Span<Type *const> elements, bool readonly)
{
    std::stringstream ss;
    ss << "tup" << (readonly ? "-ro" : "");
    for (auto t : elements) {
        ss << ":" << t;
    }
    auto hash = ss.str();

    auto &cache = Queries().tupleInstantiationCacheMap_;
    if (auto it = cache.find(hash); it != cache.end()) {
        return it->second->AsTupleType();
    }

    ArenaVector<Type *> copiedTypes(Allocator()->Adapter());
    copiedTypes.assign(elements.begin(), elements.end());

    auto *wrapper = PrepareTupleWrapper(this, copiedTypes);
    auto type = Allocator()->New<TupleType>(std::move(copiedTypes), wrapper);
    if (readonly) {
        type->AddTypeFlag(TypeFlag::READONLY);
    }
    cache.insert({hash, type});
    return type;
}

TypeAliasType *Checker::CreateTypeAliasType(util::StringView name, const ir::AstNode *declNode, bool isRecursive)
{
    return Allocator()->New<TypeAliasType>(Allocator(), name, declNode, isRecursive);
}

// the "inference" routine of the generic type inference _mutates_ arrow function signature
// even in the case when the arrow signature is computed from the arrow function expression
// Conservatively disable the type caching in that case
static bool WorkaroundForSignatureMutationsInTypeInference(Signature *signature)
{
    if (!signature->HasFunction()) {
        return false;
    }
    auto ast = signature->Function();
    if (!(ast->Parent()->IsArrowFunctionExpression() && ast->Parent()->Parent()->IsCallExpression())) {
        return false;
    }

    auto callee = ast->Parent()->Parent()->AsCallExpression()->Callee()->TsType();
    if (callee == nullptr || !callee->IsMethodType()) {
        return false;
    }
    for (auto sig : callee->AsFunctionType()->CallSignatures()) {
        if (!sig->TypeParams().empty()) {
            return true;
        }
    }
    return false;
}

FunctionType *Checker::CreateArrowType(Signature *signature)
{
    bool noCaching = false;
    auto const typeRef = [&noCaching](Type *t) {
        noCaching |= t->IsTypeError();  // "inference" has not succeeded yet
        return t;
    };
    noCaching |= WorkaroundForSignatureMutationsInTypeInference(signature);

    std::stringstream ss;
    ss << "/" << helpers::ToUnderlying(signature->Flags());
    ss << "/";
    for (auto p : signature->GetSignatureInfo()->typeParams) {
        ss << ":" << p;
    }
    ss << "/" << signature->GetSignatureInfo()->minArgCount;
    ss << "/r" << typeRef(signature->ReturnType());
    ss << "/";
    for (auto p : signature->GetSignatureInfo()->params) {
        ss << ":" << typeRef(p->TsType());
    }
    auto restVar = signature->GetSignatureInfo()->restVar;
    if (restVar != nullptr) {
        ss << "/" << typeRef(restVar->TsType());
    }
    auto hash = ss.str();

    auto &cache = Queries().functionTypeInstantiationMap_;
    if (auto it = cache.find(hash); !noCaching && it != cache.end()) {
        return it->second;
    }
    auto *arrowSignature = signature->ToArrowSignature(Allocator());
    auto *builtin = GlobalBuiltinFunctionType(signature->MinArgCount(), signature->HasRestParameter());
    auto assemblerName = builtin != nullptr ? builtin->AsObjectType()->AssemblerName() : util::StringView("");
    auto type = Allocator()->New<FunctionType>(Allocator(), arrowSignature, assemblerName);
    cache.insert({hash, type});
    return type;
}

static SignatureFlags ConvertToSignatureFlags(ir::ModifierFlags inModifiers, ir::ScriptFunctionFlags inFunctionFlags)
{
    SignatureFlags outFlags = SignatureFlags::NO_OPTS;

    const auto convertModifier = [&outFlags, inModifiers](ir::ModifierFlags astFlag, SignatureFlags sigFlag) {
        if ((inModifiers & astFlag) != 0U) {
            outFlags |= sigFlag;
        }
    };
    const auto convertFlag = [&outFlags, inFunctionFlags](ir::ScriptFunctionFlags funcFlag, SignatureFlags sigFlag) {
        if ((inFunctionFlags & funcFlag) != 0U) {
            outFlags |= sigFlag;
        }
    };

    convertFlag(ir::ScriptFunctionFlags::CONSTRUCTOR, SignatureFlags::CONSTRUCTOR);
    convertFlag(ir::ScriptFunctionFlags::SETTER, SignatureFlags::SETTER);
    convertFlag(ir::ScriptFunctionFlags::GETTER, SignatureFlags::GETTER);

    convertModifier(ir::ModifierFlags::ABSTRACT, SignatureFlags::ABSTRACT);
    convertModifier(ir::ModifierFlags::PROTECTED, SignatureFlags::PROTECTED);
    convertModifier(ir::ModifierFlags::FINAL, SignatureFlags::FINAL);
    convertModifier(ir::ModifierFlags::STATIC, SignatureFlags::STATIC);
    convertModifier(ir::ModifierFlags::PUBLIC, SignatureFlags::PUBLIC);
    convertModifier(ir::ModifierFlags::PRIVATE, SignatureFlags::PRIVATE);
    convertModifier(ir::ModifierFlags::DEFAULT, SignatureFlags::DEFAULT);

    return outFlags;
}

Signature *Checker::CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunction *func)
{
    if (info == nullptr) {  // #23134
        ES2PANDA_ASSERT(IsAnyError());
        return nullptr;
    }
    auto signature = Allocator()->New<Signature>(info, returnType, func);
    auto convertedFlag = ConvertToSignatureFlags(func->Modifiers(), func->Flags());
    ES2PANDA_ASSERT(signature != nullptr);
    func->HasReceiver() ? signature->AddSignatureFlag(SignatureFlags::EXTENSION_FUNCTION | convertedFlag)
                        : signature->AddSignatureFlag(convertedFlag);
    return signature;
}

Signature *Checker::CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunctionFlags sff,
                                    bool hasReceiver)
{
    if (info == nullptr) {  // #23134
        ES2PANDA_ASSERT(IsAnyError());
        return nullptr;
    }
    auto signature = Allocator()->New<Signature>(info, returnType, nullptr);
    ES2PANDA_ASSERT(signature != nullptr);
    signature->AddSignatureFlag(ConvertToSignatureFlags(ir::ModifierFlags::NONE, sff));
    // synthetic arrow type signature flags
    auto extraFlags = SignatureFlags::ABSTRACT | SignatureFlags::CALL | SignatureFlags::PUBLIC;
    hasReceiver ? signature->AddSignatureFlag(SignatureFlags::EXTENSION_FUNCTION | extraFlags)
                : signature->AddSignatureFlag(extraFlags);
    return signature;
}

SignatureInfo *Checker::CreateSignatureInfo()
{
    return Allocator()->New<SignatureInfo>(Allocator());
}

TypeParameter *Checker::CreateTypeParameter()
{
    return Allocator()->New<TypeParameter>();
}

ExtensionFuncHelperType *Checker::CreateExtensionFuncHelperType(FunctionType *classMethodType,
                                                                FunctionType *extensionFunctionType)
{
    return Allocator()->New<ExtensionFuncHelperType>(classMethodType, extensionFunctionType);
}

static std::pair<util::StringView, util::StringView> GetObjectTypeDeclNames(ir::AstNode *node)
{
    if (node->IsClassDefinition()) {
        return {node->AsClassDefinition()->Ident()->Name(), node->AsClassDefinition()->InternalName()};
    }
    if (node->IsTSInterfaceDeclaration()) {
        return {node->AsTSInterfaceDeclaration()->Id()->Name(), node->AsTSInterfaceDeclaration()->InternalName()};
    }
    return {node->AsAnnotationDeclaration()->GetBaseName()->Name(), node->AsAnnotationDeclaration()->InternalName()};
}

static bool IsStdCoreBuiltin(ir::AstNode *declNode, std::string_view internalName)
{
    return GetObjectTypeDeclNames(declNode).second.Utf8() == internalName;
}

static ObjectType *CreateBuiltinObjectType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags,
                                           ObjectFlags addFlags = ObjectFlags::NO_OPTS)
{
    return checker->CreateObjectType(declNode, flags | addFlags);
}

static Type *SetGlobalTypeIfAbsent(Checker *checker, GlobalTypeId slotId, Type *type)
{
    auto &slot = checker->GetGlobalTypesHolder()->GlobalTypes()[helpers::ToUnderlying(slotId)];
    if (slot == nullptr) {
        slot = type;
    }
    return slot;
}

static ObjectType *InitializeObjectBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    auto *objectType = CreateBuiltinObjectType(checker, declNode, flags);
    auto *objType = SetGlobalTypeIfAbsent(checker, GlobalTypeId::OBJECT_BUILTIN, objectType)->AsObjectType();
    auto null = checker->GlobalNullType();
    auto undef = checker->GlobalUndefinedType();
    SetGlobalTypeIfAbsent(checker, GlobalTypeId::UNION_UNDEFINED_NULL_OBJECT,
                          checker::CreateUnionType(checker, {objType, null, undef}));
    SetGlobalTypeIfAbsent(checker, GlobalTypeId::UNION_UNDEFINED_NULL,
                          checker::CreateUnionType(checker, {null, undef}));
    return objType;
}

static ObjectType *InitializeStringBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    auto *const allocator = checker->Allocator();
    auto stringFlags = ObjectFlags::BUILTIN_STRING | ObjectFlags::STRING;
    auto *stringType = CreateBuiltinObjectType(checker, declNode, flags, stringFlags);
    auto *stringObj = SetGlobalTypeIfAbsent(checker, GlobalTypeId::STRING_BUILTIN, stringType)->AsObjectType();
    SetGlobalTypeIfAbsent(checker, GlobalTypeId::STRING,
                          allocator->New<StringType>(allocator, stringObj, &checker->Types()));
    return stringObj;
}

static ObjectType *InitializeBigIntBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    auto *bigIntType = CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_BIGINT);
    auto *bigIntObj = SetGlobalTypeIfAbsent(checker, GlobalTypeId::BIG_INT_BUILTIN, bigIntType)->AsObjectType();
    SetGlobalTypeIfAbsent(checker, GlobalTypeId::BIG_INT,
                          checker->Allocator()->New<BigIntType>(checker->Allocator(), bigIntObj));
    return bigIntObj;
}

static ObjectType *InitializeArrayBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (declNode->AsClassDefinition()->InternalName().Utf8() != compiler::Signatures::STD_CORE_ARRAY) {
        return checker->CreateObjectType(declNode, flags);
    }

    auto *arrayType = CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_ARRAY);
    auto *arrayObj = SetGlobalTypeIfAbsent(checker, GlobalTypeId::ARRAY_BUILTIN, arrayType)->AsObjectType();
    SetGlobalTypeIfAbsent(checker, GlobalTypeId::ARRAY,
                          checker->Allocator()->New<ResizableArrayType>(checker->Allocator(), arrayObj));
    return arrayObj;
}

static ObjectType *InitializeReadonlyArrayBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (declNode->IsClassDefinition() ||
        declNode->AsTSInterfaceDeclaration()->InternalName().Utf8() != compiler::Signatures::STD_CORE_READONLYARRAY) {
        return checker->CreateObjectType(declNode, flags);
    }

    auto *readonlyArrayType = CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_READONLY_ARRAY);
    return SetGlobalTypeIfAbsent(checker, GlobalTypeId::READONLY_ARRAY, readonlyArrayType)->AsObjectType();
}

static ObjectType *InitializeIterableBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (!declNode->IsTSInterfaceDeclaration() || !IsStdCoreBuiltin(declNode, "std.core.Iterable")) {
        return checker->CreateObjectType(declNode, flags);
    }

    return SetGlobalTypeIfAbsent(checker, GlobalTypeId::ITERABLE_BUILTIN,
                                 CreateBuiltinObjectType(checker, declNode, flags))
        ->AsObjectType();
}

static ObjectType *InitializeIteratorBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (!declNode->IsTSInterfaceDeclaration() || !IsStdCoreBuiltin(declNode, "std.core.Iterator")) {
        return checker->CreateObjectType(declNode, flags);
    }

    return SetGlobalTypeIfAbsent(checker, GlobalTypeId::ITERATOR_BUILTIN,
                                 CreateBuiltinObjectType(checker, declNode, flags))
        ->AsObjectType();
}

static ObjectType *InitializeIteratorResultBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (!declNode->IsClassDefinition() || !IsStdCoreBuiltin(declNode, "std.core.IteratorResult")) {
        return checker->CreateObjectType(declNode, flags);
    }

    return SetGlobalTypeIfAbsent(checker, GlobalTypeId::ITERATOR_RESULT_BUILTIN,
                                 CreateBuiltinObjectType(checker, declNode, flags))
        ->AsObjectType();
}

static ObjectType *InitializeComplexGlobalBuiltinObjectType(Checker *checker, GlobalTypeId globalId,
                                                            ir::AstNode *declNode, ObjectFlags flags)
{
    switch (globalId) {
        case GlobalTypeId::OBJECT_BUILTIN:
            return InitializeObjectBuiltinType(checker, declNode, flags);
        case GlobalTypeId::STRING_BUILTIN:
            return InitializeStringBuiltinType(checker, declNode, flags);
        case GlobalTypeId::BIG_INT_BUILTIN:
            return InitializeBigIntBuiltinType(checker, declNode, flags);
        case GlobalTypeId::ARRAY_BUILTIN:
            return InitializeArrayBuiltinType(checker, declNode, flags);
        case GlobalTypeId::READONLY_ARRAY:
            return InitializeReadonlyArrayBuiltinType(checker, declNode, flags);
        case GlobalTypeId::ITERABLE_BUILTIN:
            return InitializeIterableBuiltinType(checker, declNode, flags);
        case GlobalTypeId::ITERATOR_BUILTIN:
            return InitializeIteratorBuiltinType(checker, declNode, flags);
        case GlobalTypeId::ITERATOR_RESULT_BUILTIN:
            return InitializeIteratorResultBuiltinType(checker, declNode, flags);
        default:
            return nullptr;
    }
}

static ObjectType *InitializeSimpleGlobalBuiltinObjectType(Checker *checker, GlobalTypeId globalId,
                                                           ir::AstNode *declNode, ObjectFlags flags)
{
    switch (globalId) {
        case GlobalTypeId::BOOLEAN_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_BOOLEAN);
        case GlobalTypeId::BYTE_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_BYTE);
        case GlobalTypeId::CHAR_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_CHAR);
        case GlobalTypeId::SHORT_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_SHORT);
        case GlobalTypeId::INT_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_INT);
        case GlobalTypeId::LONG_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_LONG);
        case GlobalTypeId::FLOAT_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_FLOAT);
        case GlobalTypeId::DOUBLE_BUILTIN:
            return CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_DOUBLE);
        default:
            return CreateBuiltinObjectType(checker, declNode, flags);
    }
}

static ObjectType *InitializeGlobalBuiltinObjectType(Checker *checker, GlobalTypeId globalId, ir::AstNode *declNode,
                                                     ObjectFlags flags)
{
    auto *const complexType = InitializeComplexGlobalBuiltinObjectType(checker, globalId, declNode, flags);
    if (complexType != nullptr) {
        return complexType;
    }
    return InitializeSimpleGlobalBuiltinObjectType(checker, globalId, declNode, flags);
}

ObjectType *Checker::CreateObjectTypeOrBuiltin(ir::AstNode *declNode, ObjectFlags flags)
{
    if (LIKELY(Analyzer().HasStatus(CheckerStatus::BUILTINS_INITIALIZED))) {
        return CreateObjectType(declNode, flags);
    }
    // Note (zengran): should be determined whether is a builtin type through InternalName instead of DeclName.
    auto const globalId = GetGlobalTypesHolder()->NameToId(GetObjectTypeDeclNames(declNode).first);
    if (!globalId.has_value()) {
        return CreateObjectType(declNode, flags);
    }
    return InitializeGlobalBuiltinObjectType(this, globalId.value(), declNode, flags);
}

ObjectType *Checker::CreateObjectType(
    ir::AstNode *declNode, ObjectFlags flags,
    // Preserve allocation and declaration-storage selection for existing cached types.
    std::optional<std::pair<ArenaAllocator *, GlobalTypeContext *>> storage)
{
    auto const allocator = storage.has_value() ? storage->first : Allocator();
    auto *const types = storage.has_value() ? storage->second : &Types();

    auto const [name, internalName] = GetObjectTypeDeclNames(declNode);
    if (declNode->IsClassDefinition() && (declNode->AsClassDefinition()->IsEnumTransformed())) {
        EnumType *enumObject = nullptr;
        if (declNode->AsClassDefinition()->IsNumericEnumTransformed()) {
            enumObject = allocator->New<NumericEnumType>(Allocator(), name, internalName, declNode, types);
        } else {
            ES2PANDA_ASSERT(declNode->AsClassDefinition()->IsStringEnumTransformed());
            enumObject = allocator->New<StringEnumType>(Allocator(), name, internalName, declNode, types);
        }

        ir::TSEnumDeclaration *originalDecl = declNode->AsClassDefinition()->OrigEnumDecl()->AsTSEnumDeclaration();
        if (originalDecl->TypeAnnotation() != nullptr) {
            enumObject->SetEnumType(originalDecl->TypeAnnotation(), this);
        }
        return enumObject;
    }

    ObjectType *objectType = nullptr;
    if (internalName == compiler::Signatures::BUILTIN_ARRAY) {
        objectType = allocator->New<ResizableArrayType>(Allocator(), name, std::make_tuple(declNode, flags, types));
        return objectType;
    }

    objectType =
        allocator->New<ObjectType>(Allocator(), name, internalName, std::make_tuple(declNode, flags, types));

    return objectType;
}

std::tuple<util::StringView, SignatureInfo *> Checker::CreateBuiltinArraySignatureInfo(const ArrayType *arrayType,
                                                                                       size_t dim)
{
    std::stringstream ss;
    arrayType->ToAssemblerTypeWithRank(ss);
    ss << compiler::Signatures::METHOD_SEPARATOR << compiler::Signatures::CTOR << compiler::Signatures::MANGLE_BEGIN;
    arrayType->ToAssemblerTypeWithRank(ss);

    auto *info = CreateSignatureInfo();
    ES2PANDA_ASSERT(info != nullptr);
    info->minArgCount = dim;

    for (size_t i = 0; i < dim; i++) {
        util::UString param(std::to_string(i), Allocator());
        auto *paramVar =
            varbinder::Scope::CreateVar(Allocator(), param.View(), varbinder::VariableFlags::NONE, nullptr);
        ES2PANDA_ASSERT(paramVar != nullptr);
        paramVar->SetTsType(GlobalIntType());

        info->params.push_back(paramVar);

        ss << compiler::Signatures::MANGLE_SEPARATOR << compiler::Signatures::PRIMITIVE_INT;
    }

    ss << compiler::Signatures::MANGLE_SEPARATOR << compiler::Signatures::PRIMITIVE_VOID
       << compiler::Signatures::MANGLE_SEPARATOR;
    auto internalName = util::UString(ss.str(), Allocator()).View();

    return {internalName, info};
}

Signature *Checker::CreateBuiltinArraySignature(const ArrayType *arrayType, size_t dim)
{
    auto currentChecker =
        CurrentChecker();
    auto &globalArraySignatures = currentChecker->Queries().globalArraySignatures_;
    auto res = globalArraySignatures.find(arrayType);
    if (res != globalArraySignatures.end()) {
        return res->second;
    }

    auto [internalName, info] = CreateBuiltinArraySignatureInfo(arrayType, dim);
    auto *signature = CreateSignature(info, GlobalUndefinedType(), ir::ScriptFunctionFlags::NONE, false);
    ES2PANDA_ASSERT(signature != nullptr);
    signature->SetInternalName(internalName);
    globalArraySignatures.insert({arrayType, signature});

    return signature;
}

ObjectType *Checker::CreatePromiseOf(Type *type)
{
    ES2PANDA_ASSERT(type);
    const auto typeArg = MaybeBoxType(type);

    ObjectType *const promiseType = GlobalBuiltinPromiseType();
    ES2PANDA_ASSERT(promiseType != nullptr);
    ES2PANDA_ASSERT(promiseType->TypeArguments().size() == 1U);
    const auto globalBuiltinPromiseTypeParam = promiseType->TypeArguments()[0]->AsTypeParameter()->GetOriginal();

    auto substitution = Substitution {};
    EmplaceSubstituted(&substitution, globalBuiltinPromiseTypeParam, typeArg);

    return promiseType->Substitute(Relation(), &substitution);
}

static bool IsInValidKeyofTypeNode(ir::AstNode *node)
{
    return (node->Modifiers() & ir::ModifierFlags::PRIVATE) != 0 ||
           (node->Modifiers() & ir::ModifierFlags::PROTECTED) != 0;
}

static void ProcessTypeMembers(Checker *checker, ObjectType *type, std::vector<Type *> &literals)
{
    if (type == checker->GlobalObjectType()) {
        return;
    }

    for (auto *method : type->Methods(checker)) {
        auto *methodDef = method->Declaration()->Node()->AsMethodDefinition();
        for (auto *overload : methodDef->Overloads()) {
            if (IsInValidKeyofTypeNode(overload)) {
                continue;
            }
            literals.push_back(checker->CreateStringLiteralType(overload->Key()->Variable()->Name()));
        }
        if (!IsInValidKeyofTypeNode(method->Declaration()->Node())) {
            literals.push_back(checker->CreateStringLiteralType(method->Name()));
        }
    }

    for (auto *field : type->Fields(checker)) {
        if (IsInValidKeyofTypeNode(field->Declaration()->Node())) {
            continue;
        }
        literals.push_back(checker->CreateStringLiteralType(field->Name()));
    }
}

Type *Checker::CreateUnionFromKeyofType(ObjectType *const type)
{
    std::vector<Type *> stringLiterals;
    std::deque<ObjectType *> superTypes;
    superTypes.push_back(type);
    auto enqueueSupers = [&](ObjectType *currentType) {
        if (currentType->SuperType() != nullptr) {
            superTypes.push_back(currentType->SuperType());
        }
        for (auto interface : currentType->Interfaces()) {
            superTypes.push_back(interface);
        }
    };

    while (!superTypes.empty()) {
        auto *currentType = superTypes.front();
        superTypes.pop_front();

        ProcessTypeMembers(this, currentType, stringLiterals);
        enqueueSupers(currentType);
    }

    return stringLiterals.empty() ? GlobalNeverType() : checker::CreateUnionType(this, std::move(stringLiterals));
}

}  // namespace ark::es2panda::checker
