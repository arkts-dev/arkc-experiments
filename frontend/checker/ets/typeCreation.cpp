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

#include "checker/checker.h"
#include "checker/queryCacheScope.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/extensionFuncHelperType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/readonlyType.h"
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/ets/wildcardType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/phase.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/typeNode.h"
#include "util/helpers.h"

#include <algorithm>
#include <unordered_set>

namespace ark::es2panda::checker {

static ObjectType *CreateObjectTypeOrBuiltin(Checker *checker, ir::AstNode *declNode, ObjectFlags flags);

static bool CollectNominalApplications(Span<Type *const> sources, ObjectType *declaration,
                                       std::vector<ObjectType *> &applications)
{
    std::vector<Type *> pending(sources.begin(), sources.end());
    std::unordered_set<Type *> visited;
    while (!pending.empty()) {
        auto *type = pending.back();
        pending.pop_back();
        if (type == nullptr || !visited.insert(type).second) {
            continue;
        }
        if (type->IsObjectType()) {
            auto *object = type->AsObjectType();
            if (!object->IsHeaderComplete()) {
                QueryCacheScope::MarkIncomplete();
                return false;
            }
            if (object->GetOriginalBaseType() == declaration) {
                applications.push_back(object);
            } else {
                pending.push_back(object->SuperType());
                for (auto *interface : object->Interfaces()) {
                    pending.push_back(interface);
                }
            }
        } else if (type->IsTypeAliasType()) {
            auto *target = type->AsTypeAliasType()->GetTargetType();
            if (target == nullptr) {
                QueryCacheScope::MarkIncomplete();
                return false;
            }
            pending.push_back(target);
        } else if (type->IsTypeParameter()) {
            auto *bound = type->AsTypeParameter()->GetConstraintType();
            if (bound == nullptr) {
                QueryCacheScope::MarkIncomplete();
                return false;
            }
            pending.push_back(bound);
        } else if (type->IsReadonlyType()) {
            pending.push_back(type->AsReadonlyType()->GetUnderlying());
        } else if (type->IsWildcardType()) {
            pending.push_back(type->AsWildcardType()->GetUnderlying());
        } else if (type->IsDifferenceType()) {
            pending.push_back(type->AsDifferenceType()->Minuend());
        } else if (type->IsTupleType()) {
            pending.push_back(type->AsTupleType()->GetWrapperType());
        } else if (type->IsUnionType()) {
            auto const &members = type->AsUnionType()->ConstituentTypes();
            pending.insert(pending.end(), members.begin(), members.end());
        } else if (type->IsIntersectionType()) {
            auto const &members = type->AsIntersectionType()->ConstituentTypes();
            pending.insert(pending.end(), members.begin(), members.end());
        }
    }
    return !applications.empty();
}

Type *CreateCommonNominalSupertype(Checker *checker, Span<Type *const> sources, ObjectType *declaration)
{
    ES2PANDA_ASSERT(!sources.Empty());
    checker->Types().CheckType(declaration);
    for (auto *source : sources) {
        checker->Types().CheckType(source);
    }
    QueryCacheScope publication;
    declaration = declaration->GetOriginalBaseType();
    if (!declaration->IsHeaderComplete()) {
        QueryCacheScope::MarkIncomplete();
        return nullptr;
    }
    std::vector<ObjectType *> applications;
    if (!CollectNominalApplications(sources, declaration, applications)) {
        return nullptr;
    }
    Substitution substitution;
    auto const &parameters = declaration->TypeArguments();
    for (size_t i = 0; i < parameters.size(); ++i) {
        auto *binder = parameters[i]->AsTypeParameter();
        auto *argument = applications.front()->TypeArguments()[i];
        for (auto *application : applications) {
            if (!checker->Relation()->IsIdenticalTo(argument, application->TypeArguments()[i])) {
                // Keep the declaration binder's existential identity, including
                // dependent bounds. Its upper bound is not a writable argument.
                argument = checker->Allocator()->New<WildcardType>(checker->Types(), binder);
                break;
            }
        }
        substitution.emplace(binder, argument);
    }
    Type *result = declaration->Substitute(checker->Relation(), &substitution);
    auto covers = [&](Type *candidate) {
        return std::all_of(sources.begin(), sources.end(),
                           [&](auto *source) { return checker->Relation()->IsSubtypeOf(source, candidate); });
    };
    if (!covers(result)) {
        result = checker->GetReadonlyType(result);
        if (!covers(result)) {
            return nullptr;
        }
    }
    return publication.IsComplete() ? result : nullptr;
}

static size_t FunctionalInterfaceArity(Signature const *signature, size_t arity)
{
    auto *rest = signature->RestVar();
    // A wider spread tuple may be viewed through its accepted prefix. An empty
    // tuple rest contributes no positions; optional prefix parameters stay optional.
    return rest != nullptr && rest->TsType()->IsTupleType()
               ? std::clamp(arity, signature->MinimumParameterCount(), signature->FixedParameterCount())
               : arity;
}

static ObjectType *ArrowSignatureToFunctionalInterface(Checker *checker, Signature const *signature, size_t arity)
{
    auto *rest = signature->RestVar();
    bool tupleRest = rest != nullptr && rest->TsType()->IsTupleType();
    if (rest != nullptr && !tupleRest) {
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
        auto *elementType = checker->GetElementTypeOfArray(rest->TsType());
        substitution.emplace(functionN->TypeArguments()[nPosParams]->AsTypeParameter(), elementType);
        substitution.emplace(functionN->TypeArguments()[nPosParams + 1]->AsTypeParameter(), signature->ReturnType());
        auto result = functionN->Substitute(checker->Relation(), &substitution);
        return result;
    }

    // A tuple rest is a finite positional shape, independent of how many
    // syntactic arguments (including spreads) appeared at the source call.
    if (tupleRest) {
        arity = FunctionalInterfaceArity(signature, arity);
    } else {
        ES2PANDA_ASSERT(arity >= signature->MinArgCount() && arity <= signature->ArgCount());
    }

    auto *funcIface = checker->GlobalBuiltinFunctionType(arity, false);
    if (arity >= checker->GetGlobalTypesHolder()->VariadicFunctionTypeThreshold()) {
        return funcIface;
    }

    auto substitution = Substitution {};
    for (size_t i = 0; i < arity; i++) {
        auto *parameter = i < signature->ArgCount()
                              ? signature->Params()[i]->TsType()
                              : rest->TsType()->AsTupleType()->GetTypeAtIndex(i - signature->ArgCount());
        substitution.emplace(funcIface->TypeArguments()[i]->AsTypeParameter(), parameter);
    }
    substitution.emplace(funcIface->TypeArguments()[arity]->AsTypeParameter(), signature->ReturnType());
    auto result = funcIface->Substitute(checker->Relation(), &substitution);

    return result;
}

ObjectType *ArrowToFunctionalInterface(Checker *checker, ArrowType const *type)
{
    checker->Types().CheckType(type);
    auto &cached = checker->Queries().arrowToFuncInterfaces_;

    auto found = cached.find(type);
    if (LIKELY(found != cached.end())) {
        return found->second;
    }
    return cached
        .emplace(type, ArrowSignatureToFunctionalInterface(checker, type->ArrowSignature(),
                                                             type->ArrowSignature()->MinArgCount()))
        .first->second;
}

ObjectType *ArrowToFunctionalInterface(Checker *checker, ArrowType const *type, size_t arity)
{
    checker->Types().CheckType(type);
    arity = FunctionalInterfaceArity(type->ArrowSignature(), arity);
    if (LIKELY(arity == type->ArrowSignature()->MinimumParameterCount())) {
        return ArrowToFunctionalInterface(checker, type);
    }
    return ArrowSignatureToFunctionalInterface(checker, type->ArrowSignature(), arity);
}

Type *CreateUnionType(Checker *checker, Span<Type *const> constituentTypes)
{
    std::vector<Type *> members;
    auto append = [&](auto &&self, Type *type) -> void {
        checker->Types().CheckType(type);
        ES2PANDA_ASSERT(type != nullptr);
        if (type->IsUnionType()) {
            for (auto *member : type->AsUnionType()->ConstituentTypes()) {
                self(self, member);
            }
        } else if (!type->IsNeverType() && std::find(members.begin(), members.end(), type) == members.end()) {
            members.push_back(type);
        }
    };
    for (auto *type : constituentTypes) {
        append(append, type);
    }
    if (members.empty()) {
        return checker->GlobalNeverType();
    }
    if (members.size() == 1) {
        return members.front();
    }
    // Intern only structure. Bound/alias publication can change subtype answers,
    // so semantic reduction belongs to the dependency-aware relation query.
    auto &cache = checker->Queries().unionInstantiationCacheMap_;
    if (auto found = cache.find(members); found != cache.end()) {
        return found->second;
    }
    ArenaVector<Type *> constituents(checker->Allocator()->Adapter());
    constituents.assign(members.begin(), members.end());
    auto *type = checker->Allocator()->New<UnionType>(checker->Types(), std::move(constituents));
    cache.emplace(std::move(members), type);
    return type;
}

Type *CreateIntersectionType(Checker *checker, Span<Type *const> inputs)
{
    std::vector<Type *> members;
    auto append = [&](auto &&self, Type *type) -> void {
        checker->Types().CheckType(type);
        ES2PANDA_ASSERT(type != nullptr);
        if (type->IsVoidType())
            type = checker->GlobalUndefinedType();
        ES2PANDA_ASSERT(type->IsReferenceType());
        if (type->IsIntersectionType()) {
            for (auto *member : type->AsIntersectionType()->ConstituentTypes())
                self(self, member);
        } else if (!type->IsAnyType() && std::find(members.begin(), members.end(), type) == members.end()) {
            members.push_back(type);
        }
    };
    for (auto *type : inputs)
        append(append, type);
    if (members.empty())
        return checker->GlobalAnyType();
    if (std::any_of(members.begin(), members.end(), [](auto *type) { return type->IsNeverType(); }))
        return checker->GlobalNeverType();
    if (members.size() == 1)
        return members.front();
    // Immutable set law: intersection_i(A_i - B_i) equals
    // (intersection_i A_i) - (union_i B_i). Plain members have empty B_i.
    // Factoring avoids accumulating nested guard wrappers and reads no bounds.
    std::vector<Type *> positive;
    std::vector<Type *> excluded;
    for (auto *member : members) {
        if (member->IsDifferenceType()) {
            positive.push_back(member->AsDifferenceType()->Minuend());
            excluded.push_back(member->AsDifferenceType()->Subtrahend());
        } else {
            positive.push_back(member);
        }
    }
    if (!excluded.empty())
        return CreateDifferenceType(checker, CreateIntersectionType(checker, std::move(positive)),
                                    CreateUnionType(checker, std::move(excluded)));
    auto &cache = checker->Queries().intersectionInstantiationCacheMap_;
    if (auto it = cache.find(members); it != cache.end())
        return it->second;
    ArenaVector<Type *> values(checker->Allocator()->Adapter());
    values.assign(members.begin(), members.end());
    auto *result = checker->Allocator()->New<IntersectionType>(checker->Types(), std::move(values));
    cache.emplace(std::move(members), result);
    return result;
}

static bool IsExplicitNullishSet(Type const *type)
{
    if (type->IsNullType() || type->IsUndefinedType() || type->IsVoidType() || type->IsNeverType())
        return true;
    return type->IsUnionType() && std::all_of(type->AsUnionType()->ConstituentTypes().begin(),
                                              type->AsUnionType()->ConstituentTypes().end(), IsExplicitNullishSet);
}

Type *CreateDifferenceType(Checker *checker, Type *minuend, Type *subtrahend)
{
    checker->Types().CheckType(minuend);
    checker->Types().CheckType(subtrahend);
    ES2PANDA_ASSERT(minuend != nullptr && subtrahend != nullptr);
    if (minuend->IsVoidType())
        minuend = checker->GlobalUndefinedType();
    if (subtrahend->IsVoidType())
        subtrahend = checker->GlobalUndefinedType();
    // The Boolean source algebra is over reference values. Raw scalar lowering
    // representations only enter the established nil-removal no-op; synthetic
    // declaration types can also reach that path during diagnostic recovery.
    constexpr auto rawScalar = TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN;
    if (IsExplicitNullishSet(subtrahend) && (minuend->HasTypeFlag(rawScalar) || minuend->IsMethodType() ||
                                             minuend->IsExtensionFuncHelperType() || minuend->IsTypeError()))
        return minuend;
    ES2PANDA_ASSERT(minuend->IsReferenceType() && subtrahend->IsReferenceType());
    // Simplify immutable syntax only. Reading a mutable declaration bound here
    // would freeze a provisional relation answer into a permanent semantic type.
    if (minuend->IsNeverType() || subtrahend->IsNeverType())
        return minuend;
    if (subtrahend->IsAnyType() || minuend == subtrahend)
        return checker->GlobalNeverType();
    if (minuend->IsDifferenceType()) {
        auto *difference = minuend->AsDifferenceType();
        return CreateDifferenceType(checker, difference->Minuend(),
                                    CreateUnionType(checker, {difference->Subtrahend(), subtrahend}));
    }
    if (minuend->IsUnionType()) {
        std::vector<Type *> values;
        for (auto *member : minuend->AsUnionType()->ConstituentTypes())
            values.push_back(CreateDifferenceType(checker, member, subtrahend));
        return CreateUnionType(checker, std::move(values));
    }
    if (IsExplicitNullishSet(subtrahend)) {
        if (minuend->IsNullType() || minuend->IsUndefinedType()) {
            auto contains = [&](auto &&self, Type const *value) -> bool {
                if ((minuend->IsNullType() && value->IsNullType()) ||
                    (minuend->IsUndefinedType() && (value->IsUndefinedType() || value->IsVoidType())))
                    return true;
                if (!value->IsUnionType())
                    return false;
                return std::any_of(value->AsUnionType()->ConstituentTypes().begin(),
                                   value->AsUnionType()->ConstituentTypes().end(),
                                   [&](auto *part) { return self(self, part); });
            };
            return contains(contains, subtrahend) ? checker->GlobalNeverType() : minuend;
        }
        if (minuend->IsObjectType() || minuend->IsArrayType() || minuend->IsTupleType() || minuend->IsArrowType() ||
            minuend->IsEnumType())
            return minuend;
    }
    auto key = std::make_pair(minuend, subtrahend);
    auto &cache = checker->Queries().differences_;
    if (auto it = cache.find(key); it != cache.end())
        return it->second;
    auto *result = checker->Allocator()->New<DifferenceType>(checker->Types(), minuend, subtrahend);
    cache.emplace(key, result);
    return result;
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
    StringType *newValue = Allocator()->New<StringType>(Types(), Allocator(), GlobalBuiltinStringType(), value);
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

ArrayType *Checker::CreateArrayType(Type *elementType, bool isValueArray, bool readonly)
{
    return types_.InternArray(elementType, isValueArray, readonly).first;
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
    auto type = Allocator()->New<TupleType>(Types(), std::move(copiedTypes), wrapper, readonly);
    cache.insert({hash, type});
    return type;
}

// Construction ownership is per applied alias identity, independently of the
// declaration expansion-depth limit. Substitution can revisit this same cached
// instance while computing its target. That reference must remain recursive;
// it must not publish an inner target and then let the outer owner overwrite it.
class AliasTargetConstruction final {
public:
    AliasTargetConstruction(Checker *checker, TypeAliasType *instance)
        : checker_(checker), instance_(instance), previous_(checker->root_.aliasTargetConstruction_)
    {
        for (auto *active = previous_; active != nullptr; active = active->previous_) {
            if (active->instance_ == instance_) {
                return;
            }
        }
        checker_->root_.aliasTargetConstruction_ = this;
        entered_ = true;
    }

    ~AliasTargetConstruction()
    {
        if (entered_) {
            ES2PANDA_ASSERT(checker_->root_.aliasTargetConstruction_ == this);
            checker_->root_.aliasTargetConstruction_ = previous_;
        }
    }
    NO_COPY_SEMANTIC(AliasTargetConstruction);
    NO_MOVE_SEMANTIC(AliasTargetConstruction);

    bool Entered() const noexcept
    {
        return entered_;
    }

private:
    Checker *const checker_;
    TypeAliasType *const instance_;
    AliasTargetConstruction *const previous_;
    bool entered_ {false};
};

void CompleteAliasTarget(Checker *checker, TypeAliasType *instance)
{
    auto *base = instance->GetBaseType();
    if (instance->targetType_ != nullptr || base->targetType_ == nullptr ||
        !checker->ExpansionContext()->CanExpand(base)) {
        return;
    }
    AliasTargetConstruction construction(checker, instance);
    if (!construction.Entered()) {
        return;
    }
    TypeExpansionContext::Scope expansion {*checker->ExpansionContext(), base};
    Substitution substitution;
    ES2PANDA_ASSERT(base->typeArguments_.size() == instance->typeArguments_.size());
    for (size_t index = 0; index < base->typeArguments_.size(); ++index) {
        substitution.emplace(base->typeArguments_[index]->AsTypeParameter(), instance->typeArguments_[index]);
    }
    instance->SetTargetType(base->targetType_->Substitute(checker->Relation(), &substitution));
}

// References can precede their declaration target. Finish them at publication;
// relation queries only observe the completed target or an explicit dependency.
void CompleteAliasTargets(Checker *checker, TypeAliasType *alias)
{
    ES2PANDA_ASSERT(alias->targetType_ != nullptr);
    std::vector<TypeAliasType *> pending;
    for (auto const &[key, instance] : alias->instantiationMap_) {
        (void)key;
        if (instance->targetType_ == nullptr) {
            pending.push_back(instance);
        }
    }
    for (auto *instance : pending) {
        CompleteAliasTarget(checker, instance);
    }
}

TypeAliasType *Checker::CreateTypeAliasType(util::StringView name, const ir::AstNode *declNode, bool isRecursive)
{
    return Allocator()->New<TypeAliasType>(Types(), Allocator(), name, declNode, isRecursive);
}

ArrowType *Checker::CreateArrowType(Signature const *signature)
{
    signature->CheckDomain(Types());
    return Allocator()->New<ArrowType>(Types(), signature);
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

Signature const *Checker::CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunction *func,
                                     SignatureFlags extraFlags, ObjectType *owner, varbinder::Variable *ownerVar)
{
    if (info == nullptr) {  // #23134
        ES2PANDA_ASSERT(IsAnyError());
        return nullptr;
    }
    Types().CheckDomain(info->Domain());
    auto flags = ConvertToSignatureFlags(func->Modifiers(), func->Flags());
    flags |= extraFlags;
    if (func->HasReceiver()) {
        flags |= SignatureFlags::EXTENSION_FUNCTION;
    }
    return Allocator()->New<Signature>(info, returnType, func, flags, owner, ownerVar);
}

Signature const *Checker::CreateSignature(SignatureInfo *info, Type *returnType, ir::ScriptFunctionFlags sff,
                                    bool hasReceiver, ObjectType *owner, util::StringView internalName)
{
    if (info == nullptr) {  // #23134
        ES2PANDA_ASSERT(IsAnyError());
        return nullptr;
    }
    Types().CheckDomain(info->Domain());
    auto flags = ConvertToSignatureFlags(ir::ModifierFlags::NONE, sff);
    flags |= SignatureFlags::ABSTRACT | SignatureFlags::PUBLIC;
    if (hasReceiver) {
        flags |= SignatureFlags::EXTENSION_FUNCTION;
    }
    return Allocator()->New<Signature>(info, returnType, nullptr, flags, owner, nullptr, internalName);
}

SignatureInfo *Checker::CreateSignatureInfo()
{
    return Allocator()->New<SignatureInfo>(Types());
}

ExtensionFuncHelperType *Checker::CreateExtensionFuncHelperType(MethodType *classMethodType,
                                                                MethodType *extensionFunctionType)
{
    return Allocator()->New<ExtensionFuncHelperType>(Types(), classMethodType, extensionFunctionType);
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

static ObjectType *InitializeObjectBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    auto *objectType = CreateBuiltinObjectType(checker, declNode, flags);
    auto *objType =
        checker->GetGlobalTypesHolder()->SetIfAbsent(GlobalTypeId::OBJECT_BUILTIN, objectType)->AsObjectType();
    auto null = checker->GlobalNullType();
    auto undef = checker->GlobalUndefinedType();
    checker->GetGlobalTypesHolder()->SetIfAbsent(GlobalTypeId::UNION_UNDEFINED_NULL_OBJECT,
                                                 checker::CreateUnionType(checker, {objType, null, undef}));
    checker->GetGlobalTypesHolder()->SetIfAbsent(GlobalTypeId::UNION_UNDEFINED_NULL,
                                                 checker::CreateUnionType(checker, {null, undef}));
    return objType;
}

static ObjectType *InitializeStringBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    auto stringFlags = ObjectFlags::BUILTIN_STRING | ObjectFlags::STRING;
    auto *stringType = CreateBuiltinObjectType(checker, declNode, flags, stringFlags);
    auto *stringObj =
        checker->GetGlobalTypesHolder()->SetIfAbsent(GlobalTypeId::STRING_BUILTIN, stringType)->AsObjectType();
    return stringObj;
}

static ObjectType *InitializeBigIntBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    auto *bigIntType = CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_BIGINT);
    auto *bigIntObj =
        checker->GetGlobalTypesHolder()->SetIfAbsent(GlobalTypeId::BIG_INT_BUILTIN, bigIntType)->AsObjectType();
    return bigIntObj;
}

static ObjectType *InitializeArrayBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (declNode->AsClassDefinition()->InternalName().Utf8() != compiler::Signatures::STD_CORE_ARRAY) {
        return checker->CreateObjectType(declNode, flags);
    }

    auto *arrayType = CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_ARRAY);
    auto *arrayObj =
        checker->GetGlobalTypesHolder()->SetIfAbsent(GlobalTypeId::ARRAY_BUILTIN, arrayType)->AsObjectType();
    checker->GetGlobalTypesHolder()->SetIfAbsent(
        GlobalTypeId::ARRAY,
        checker->Allocator()->New<ResizableArrayType>(checker->Types(), checker->Allocator(), arrayObj));
    return arrayObj;
}

static ObjectType *InitializeReadonlyArrayBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (declNode->IsClassDefinition() ||
        declNode->AsTSInterfaceDeclaration()->InternalName().Utf8() != compiler::Signatures::STD_CORE_READONLYARRAY) {
        return checker->CreateObjectType(declNode, flags);
    }

    auto *readonlyArrayType = CreateBuiltinObjectType(checker, declNode, flags, ObjectFlags::BUILTIN_READONLY_ARRAY);
    return checker->GetGlobalTypesHolder()
        ->SetIfAbsent(GlobalTypeId::READONLY_ARRAY, readonlyArrayType)
        ->AsObjectType();
}

static ObjectType *InitializeIterableBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (!declNode->IsTSInterfaceDeclaration() || !IsStdCoreBuiltin(declNode, "std.core.Iterable")) {
        return checker->CreateObjectType(declNode, flags);
    }

    return checker->GetGlobalTypesHolder()
        ->SetIfAbsent(GlobalTypeId::ITERABLE_BUILTIN, CreateBuiltinObjectType(checker, declNode, flags))
        ->AsObjectType();
}

static ObjectType *InitializeIteratorBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (!declNode->IsTSInterfaceDeclaration() || !IsStdCoreBuiltin(declNode, "std.core.Iterator")) {
        return checker->CreateObjectType(declNode, flags);
    }

    return checker->GetGlobalTypesHolder()
        ->SetIfAbsent(GlobalTypeId::ITERATOR_BUILTIN, CreateBuiltinObjectType(checker, declNode, flags))
        ->AsObjectType();
}

static ObjectType *InitializeIteratorResultBuiltinType(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (!declNode->IsClassDefinition() || !IsStdCoreBuiltin(declNode, "std.core.IteratorResult")) {
        return checker->CreateObjectType(declNode, flags);
    }

    return checker->GetGlobalTypesHolder()
        ->SetIfAbsent(GlobalTypeId::ITERATOR_RESULT_BUILTIN, CreateBuiltinObjectType(checker, declNode, flags))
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
    if ((globalId >= GlobalTypeId::FUNCTION0_CLASS && globalId <= GlobalTypeId::FUNCTIONN_CLASS) ||
        (globalId >= GlobalTypeId::FUNCTIONR0_CLASS && globalId <= GlobalTypeId::FUNCTIONR16_CLASS)) {
        flags |= ObjectFlags::FUNCTIONAL;
    }
    auto *const complexType = InitializeComplexGlobalBuiltinObjectType(checker, globalId, declNode, flags);
    if (complexType != nullptr) {
        return complexType;
    }
    return InitializeSimpleGlobalBuiltinObjectType(checker, globalId, declNode, flags);
}

// Lexical ownership is a declaration fact. Resolving a top-level class while
// checking another class must not make that caller its enclosing class.
static ObjectType *LexicalObjectOwner(Checker *checker, ir::AstNode *declaration)
{
    auto *source = declaration->IsClassDefinition() ? declaration->AsClassDefinition()->PartialSource()
                                                    : declaration->AsTSInterfaceDeclaration()->PartialSource();
    auto *origin = source == nullptr ? declaration : source;
    for (auto *node = origin->Parent(); node != nullptr; node = node->Parent()) {
        if (node->IsClassDefinition() && node->AsClassDefinition()->IsGlobal()) {
            return nullptr;
        }
        if (node->IsClassDefinition() || node->IsTSInterfaceDeclaration()) {
            return ReserveObjectDeclaration(checker, node);
        }
        if (node->IsModule()) {
            // A module carrier is not a lexical class enclosing its top-level
            // declarations; sharing it would grant protected access to unrelated classes.
            return nullptr;
        }
    }
    return nullptr;
}

ObjectType *ReserveObjectDeclaration(Checker *checker, ir::AstNode *declaration)
{
    auto *variable = declaration->IsClassDefinition() ? declaration->AsClassDefinition()->Ident()->Variable()
                                                      : declaration->AsTSInterfaceDeclaration()->Id()->Variable();
    ES2PANDA_ASSERT(variable != nullptr);
    if (auto *existing = variable->TsType(); existing != nullptr) {
        return existing->IsObjectType() ? existing->AsObjectType() : nullptr;
    }
    auto flags = declaration->IsClassDefinition() ? ObjectFlags::CLASS : ObjectFlags::INTERFACE;
    auto *type = CreateObjectTypeOrBuiltin(checker, declaration, flags);
    type->SetVariable(variable);
    variable->SetTsType(type);
    type->SetEnclosingType(LexicalObjectOwner(checker, declaration));
    return type;
}

static ObjectType *CreateObjectTypeOrBuiltin(Checker *checker, ir::AstNode *declNode, ObjectFlags flags)
{
    if (LIKELY(checker->Analyzer().HasStatus(CheckerStatus::BUILTINS_INITIALIZED))) {
        return checker->CreateObjectType(declNode, flags);
    }
    // Note (zengran): should be determined whether is a builtin type through InternalName instead of DeclName.
    auto const globalId = checker->GetGlobalTypesHolder()->NameToId(GetObjectTypeDeclNames(declNode).first);
    if (!globalId.has_value()) {
        return checker->CreateObjectType(declNode, flags);
    }
    return InitializeGlobalBuiltinObjectType(checker, globalId.value(), declNode, flags);
}

ObjectType *Checker::CreateObjectType(ir::AstNode *declNode, ObjectFlags flags, UtilityProjection const *projection,
                                      bool readonly, ObjectType *base)
{
    auto *allocator = Allocator();
    if (declNode->HasAnyModifier(ir::ModifierFlags::ABSTRACT))
        flags |= ObjectFlags::ABSTRACT;
    if (declNode->IsClassDefinition()) {
        auto *definition = declNode->AsClassDefinition();
        if (definition->IsInner())
            flags |= ObjectFlags::INNER;
        if (definition->IsModule())
            flags |= ObjectFlags::GLOBAL;
    }
    if (declNode->IsClassDefinition() &&
        declNode->AsClassDefinition()->FunctionalReferenceReferencedMethod() != nullptr) {
        flags |= ObjectFlags::FUNCTIONAL_REFERENCE;
    }

    auto const [name, internalName] = GetObjectTypeDeclNames(declNode);
    if (declNode->IsClassDefinition() && (declNode->AsClassDefinition()->IsEnumTransformed())) {
        auto *originalDecl = declNode->AsClassDefinition()->OrigEnumDecl()->AsTSEnumDeclaration();
        Type *annotatedType = nullptr;
        if (auto *annotation = originalDecl->TypeAnnotation(); annotation != nullptr) {
            Analyzer().CheckNode(annotation);
            annotatedType = checker::TypeResolver(this).Resolve(annotation);
        }
        EnumType *enumObject = nullptr;
        if (declNode->AsClassDefinition()->IsNumericEnumTransformed()) {
            enumObject = allocator->New<NumericEnumType>(Types(), allocator, name, internalName, declNode, projection,
                                                         readonly, flags, base, annotatedType);
        } else {
            ES2PANDA_ASSERT(declNode->AsClassDefinition()->IsStringEnumTransformed());
            enumObject = allocator->New<StringEnumType>(Types(), allocator, name, internalName, declNode, projection,
                                                        readonly, flags, base, annotatedType);
        }

        return enumObject;
    }

    ObjectType *objectType = nullptr;
    if (internalName == compiler::Signatures::BUILTIN_ARRAY) {
        objectType =
            allocator->New<ResizableArrayType>(Types(), allocator, name, declNode, flags, projection, readonly, base);
        return objectType;
    }

    objectType = allocator->New<ObjectType>(Types(), allocator, name, internalName, declNode, flags, projection,
                                            readonly, TypeFlag::NONE, base);

    return objectType;
}

Signature const *Checker::CreateBuiltinArraySignature(const ArrayType *arrayType, uint32_t allocatedDimensions)
{
    QueryCacheScope publication;
    auto const &constructor = RuntimeTypeQuery(Types()).GetArrayConstructor(arrayType, allocatedDimensions);
    auto &cache = Queries().globalArraySignatures_;
    if (auto it = cache.find(&constructor); it != cache.end())
        return it->second;
    auto *info = CreateSignatureInfo();
    info->minArgCount = allocatedDimensions;
    for (uint32_t i = 0; i < allocatedDimensions; ++i) {
        auto name = util::UString(std::to_string(i), Allocator()).View();
        auto *param = varbinder::Scope::CreateVar(Allocator(), name, varbinder::VariableFlags::NONE, nullptr);
        param->SetTsType(GlobalIntType());
        info->params.push_back(Allocator()->New<SignatureParameter>(param));
    }
    auto *signature = CreateSignature(info, GlobalUndefinedType(), ir::ScriptFunctionFlags::NONE, false,
                                      nullptr, constructor.name);
    publication.CacheResult(cache, &constructor, signature);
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
