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

#include "ir/ets/etsFunctionType.h"
#include "ir/ets/etsTypeReference.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/ets/etsTypeReferencePart.h"
#include "ir/expression.h"
#include "ir/statements/annotationUsage.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "checker/checker.h"
#include "checker/checkerContext.h"
#include "checker/ets/wideningConverter.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/ets/etsObjectType.h"
#include "checker/types/ets/etsPartialTypeParameter.h"
#include "checker/types/type.h"
#include "ir/base/catchClause.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/ets/etsDestructuring.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/ets/etsNewClassInstanceExpression.h"
#include "ir/ets/etsParameterExpression.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ets/etsUnionType.h"
#include "ir/ets/etsTuple.h"
#include "ir/statements/annotationDeclaration.h"
#include "util/es2pandaMacros.h"
#include "varbinder/declaration.h"
#include "checker/ETSchecker.h"
#include "varbinder/ETSBinder.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/ets/boxingConverter.h"
#include "checker/ets/unboxingConverter.h"
#include "util/helpers.h"
#include "generated/diagnostic.h"

namespace ark::es2panda::checker {

void ETSChecker::CheckTruthinessOfType(ir::Expression *expr)
{
    auto const testType = expr->Check(this);
    ES2PANDA_ASSERT(testType != nullptr);
    // For T_S compatibility
    if (testType->IsETSEnumType()) {
        expr->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
}

bool ETSChecker::CheckNonNullish(ir::Expression const *expr)
{
    if (!expr->TsType()->PossiblyETSNullish()) {
        return true;
    }

    if (expr->TsType()->IsETSPartialTypeParameter()) {
        return true;
    }

    if (expr->TsType()->IsETSPartialTypeParameter()) {
        return true;
    }

    if (HasStatus(checker::CheckerStatus::IN_EXTENSION_ACCESSOR_CHECK)) {
        return false;
    }

    LogError(diagnostic::POSSIBLY_NULLISH, {}, expr->Start());
    return false;
}

Type *ETSChecker::GetNonNullishType(Type *type)
{
    if (type->DefinitelyNotETSNullish()) {
        return type;
    }
    if (type->IsETSAnyType()) {
        return ProgramAllocator()->New<ETSNonNullishType>(type);
    }
    if (type->IsETSTypeParameter()) {
        return ProgramAllocator()->New<ETSNonNullishType>(type->AsETSTypeParameter());
    }
    if (type->IsETSPartialTypeParameter()) {
        return type->AsETSPartialTypeParameter()->GetUnderlying();
    }
    if (type->IsETSNullType() || type->IsETSUndefinedType()) {
        return GetGlobalTypesHolder()->GlobalETSNeverType();
    }

    std::vector<Type *> copied;
    for (auto const &t : type->AsETSUnionType()->ConstituentTypes()) {
        if (t->IsETSNullType() || t->IsETSUndefinedType()) {
            continue;
        }
        copied.push_back(GetNonNullishType(t));
    }
    return copied.empty() ? GetGlobalTypesHolder()->GlobalETSNeverType() : CreateETSUnionType(std::move(copied));
}

Type *ETSChecker::RemoveNullType(Type *const type)
{
    if (type->IsETSAnyType() || type->DefinitelyNotETSNullish() || type->IsETSUndefinedType()) {
        return type;
    }

    if (type->IsETSPartialTypeParameter()) {
        return type;
    }

    if (type->IsETSTypeParameter()) {
        // Strict equality produces incorrect NonNullish types #21526
        return type;
    }

    if (type->IsETSNullType()) {
        return GetGlobalTypesHolder()->GlobalETSNeverType();
    }

    ES2PANDA_ASSERT(type->IsETSUnionType());
    std::vector<Type *> copiedTypes;

    for (auto *constituentType : type->AsETSUnionType()->ConstituentTypes()) {
        if (!constituentType->IsETSNullType()) {
            copiedTypes.push_back(RemoveNullType(constituentType));
        }
    }

    return copiedTypes.empty() ? GetGlobalTypesHolder()->GlobalETSNeverType()
                               : CreateETSUnionType(std::move(copiedTypes));
}

Type *ETSChecker::RemoveUndefinedType(Type *const type)
{
    if (type->IsETSAnyType() || type->DefinitelyNotETSNullish() || type->IsETSNullType()) {
        return type;
    }

    if (type->IsETSTypeParameter()) {
        // Strict equality produces incorrect NonNullish types #21526
        return type;
    }

    if (type->IsETSPartialTypeParameter()) {
        return type;
    }

    if (type->IsETSUndefinedType()) {
        return GetGlobalTypesHolder()->GlobalETSNeverType();
    }

    ES2PANDA_ASSERT(type->IsETSUnionType());
    std::vector<Type *> copiedTypes;

    for (auto *constituentType : type->AsETSUnionType()->ConstituentTypes()) {
        if (!constituentType->IsETSUndefinedType()) {
            copiedTypes.push_back(RemoveUndefinedType(constituentType));
        }
    }

    return copiedTypes.empty() ? GetGlobalTypesHolder()->GlobalETSNeverType()
                               : CreateETSUnionType(std::move(copiedTypes));
}

std::pair<Type *, Type *> ETSChecker::RemoveNullishTypes(Type *type)
{
    if (type->DefinitelyNotETSNullish()) {
        return {GetGlobalTypesHolder()->GlobalETSNeverType(), type};
    }

    if (type->IsETSAnyType()) {
        return {type, type};
    }

    if (type->IsETSPartialTypeParameter()) {
        return {GetGlobalTypesHolder()->GlobalETSNeverType(),
                ProgramAllocator()->New<ETSNonNullishType>(type->AsETSPartialTypeParameter()->GetUnderlying())};
    }

    if (type->IsETSTypeParameter()) {
        return {GetGlobalTypesHolder()->GlobalETSUnionUndefinedNull(),
                ProgramAllocator()->New<ETSNonNullishType>(type->AsETSTypeParameter())};
    }

    if (type->IsETSUndefinedType() || type->IsETSNullType()) {
        return {type, GetGlobalTypesHolder()->GlobalETSNeverType()};
    }

    ES2PANDA_ASSERT(type->IsETSUnionType());
    std::vector<Type *> nullishTypes;
    std::vector<Type *> notNullishTypes;

    for (auto *constituentType : type->AsETSUnionType()->ConstituentTypes()) {
        if (constituentType->IsETSUndefinedType() || constituentType->IsETSNullType()) {
            nullishTypes.push_back(constituentType);
        } else {
            notNullishTypes.push_back(
                !constituentType->IsETSTypeParameter()
                    ? constituentType
                    : ProgramAllocator()->New<ETSNonNullishType>(constituentType->AsETSTypeParameter()));
        }
    }

    Type *nullishType = nullishTypes.empty() ? GetGlobalTypesHolder()->GlobalETSNeverType()
                                             : CreateETSUnionType(std::move(nullishTypes));
    Type *notNullishType = notNullishTypes.empty() ? GetGlobalTypesHolder()->GlobalETSNeverType()
                                                   : CreateETSUnionType(std::move(notNullishTypes));
    return {nullishType, notNullishType};
}

// NOTE(vpukhov): can be implemented with relation if etscompiler will support it
template <typename Pred, typename Trv, typename OnConstraint>
static bool MatchConstituentOrConstraint(const Type *type, Pred const &pred, Trv const &trv,
                                       OnConstraint const &onConstraint)
{
    auto const traverse = [&pred, &trv, &onConstraint](const Type *ttype) {
        return MatchConstituentOrConstraint(ttype, pred, trv, onConstraint);
    };
    if (pred(type)) {
        return true;
    }
    if (!trv(type)) {
        return false;
    }
    if (type->IsETSUnionType()) {
        for (auto const &ctype : type->AsETSUnionType()->ConstituentTypes()) {
            if (traverse(ctype)) {
                return true;
            }
        }
        return false;
    }
    if (type->IsETSTypeParameter()) {
        onConstraint();
        return traverse(type->AsETSTypeParameter()->GetConstraintType());
    }
    if (type->IsETSNonNullishType()) {
        if (type->AsETSNonNullishType()->GetUnderlying()->IsETSTypeParameter()) {
            onConstraint();
        }
        return traverse(type->AsETSNonNullishType()->GetConstraintOrUnderlying());
    }
    if (type->IsETSPartialTypeParameter()) {
        onConstraint();
        auto tparam = type->AsETSPartialTypeParameter()->GetUnderlying();
        return traverse(tparam->GetConstraintType());
    }
    return false;
}

template <typename Pred, typename Trv>
static bool MatchConstituentOrConstraint(const Type *type, Pred const &pred, Trv const &trv)
{
    return MatchConstituentOrConstraint(type, pred, trv, [] {});
}

template <typename Pred>
static bool MatchConstituentOrConstraint(const Type *type, Pred const &pred)
{
    return MatchConstituentOrConstraint(type, pred, []([[maybe_unused]] const Type *t) { return true; });
}

bool Type::PossiblyETSNull() const
{
    return MatchConstituentOrConstraint(
        this, [](const Type *t) { return t->IsETSAnyType() || t->IsETSNullType(); },
        [](const Type *t) { return !t->IsETSNonNullishType(); });
}

bool Type::PossiblyETSUndefinedInRelation(Type const *type, TypeRelation *relation)
{
    return MatchConstituentOrConstraint(
        type, [](const Type *t) { return t->IsETSAnyType() || t->IsETSUndefinedType(); },
        [](const Type *t) { return !t->IsETSNonNullishType(); }, [relation] { PreventRelationCaching(relation); });
}

bool Type::PossiblyETSNullishInRelation(Type const *type, TypeRelation *relation)
{
    return MatchConstituentOrConstraint(
        type, [](const Type *t) { return t->IsETSAnyType() || t->IsETSNullType() || t->IsETSUndefinedType(); },
        [](const Type *t) { return !t->IsETSNonNullishType(); }, [relation] { PreventRelationCaching(relation); });
}

bool Type::PossiblyETSUndefined() const
{
    return MatchConstituentOrConstraint(
        this, [](const Type *t) { return t->IsETSAnyType() || t->IsETSUndefinedType(); },
        [](const Type *t) { return !t->IsETSNonNullishType(); });
}

bool Type::PossiblyETSNullish() const
{
    return MatchConstituentOrConstraint(
        this, [](const Type *t) { return t->IsETSAnyType() || t->IsETSNullType() || t->IsETSUndefinedType(); },
        [](const Type *t) { return !t->IsETSNonNullishType(); });
}

bool Type::DefinitelyETSNullish() const
{
    return !MatchConstituentOrConstraint(
        this,
        [](const Type *t) {
            return !(t->IsTypeParameter() || t->IsETSUnionType() || t->IsETSNullType() || t->IsETSUndefinedType());
        },
        [](const Type *t) { return !t->IsETSNonNullishType(); });
}

bool Type::DefinitelyNotETSNullish() const
{
    return !PossiblyETSNullish();
}

bool Type::PossiblyETSString() const
{
    return MatchConstituentOrConstraint(this, [](const Type *t) {
        return t->IsETSAnyType() || t->IsETSStringType() ||
               (t->IsETSObjectType() && t->AsETSObjectType()->IsGlobalETSObjectType());
    });
}

static bool IsValueTypedObjectType(ETSObjectType const *t)
{
    ETSObjectFlags flags = ETSObjectFlags::FUNCTIONAL_REFERENCE | ETSObjectFlags::VALUE_TYPED |
                           ETSObjectFlags::ENUM_OBJECT | ETSObjectFlags::FUNCTIONAL;
    return t->IsGlobalETSObjectType() || t->HasObjectFlag(flags);
}

bool Type::PossiblyETSValueTyped() const
{
    return MatchConstituentOrConstraint(this,
                                        [](const Type *t) { return t->IsETSNullType() || t->IsETSUndefinedType(); }) ||
           PossiblyETSValueTypedExceptNullish();
}

bool Type::PossiblyETSValueTypedExceptNullish() const
{
    return MatchConstituentOrConstraint(this, [](const Type *t) {
        return t->IsETSAnyType() || t->IsETSFunctionType() ||
               (t->IsETSObjectType() && IsValueTypedObjectType(t->AsETSObjectType()));
    });
}

bool Type::IsETSArrowType() const
{
    // Arrow types (in form `(p: A) => B`) will be isolated from Methods
    return IsETSFunctionType() && !IsETSMethodType();
}

bool Type::IsETSMethodType() const
{
    return HasTypeFlag(TypeFlag::ETS_METHOD);
}

[[maybe_unused]] static bool IsSaneETSReferenceType(Type const *type)
{
    static constexpr TypeFlag ETS_SANE_REFERENCE_TYPE =
        TypeFlag::TYPE_ERROR | TypeFlag::ETS_NULL | TypeFlag::ETS_UNDEFINED | TypeFlag::ETS_OBJECT |
        TypeFlag::ETS_TYPE_PARAMETER | TypeFlag::ETS_NONNULLISH | TypeFlag::ETS_REQUIRED_TYPE_PARAMETER |
        TypeFlag::ETS_ANY | TypeFlag::ETS_NEVER | TypeFlag::ETS_UNION | TypeFlag::ETS_ARRAY | TypeFlag::FUNCTION |
        TypeFlag::ETS_PARTIAL_TYPE_PARAMETER | TypeFlag::ETS_TUPLE | TypeFlag::ETS_ENUM | TypeFlag::ETS_READONLY |
        TypeFlag::ETS_AWAITED | TypeFlag::ETS_RETURN_TYPE_UTILITY | TypeFlag::ETS_WILDCARD;

    // Issues
    if (type->IsETSTypeAliasType()) {  // NOTE(vpukhov): #20561
        return true;
    }
    return type->HasTypeFlag(ETS_SANE_REFERENCE_TYPE);
}

bool Type::IsETSPrimitiveType() const
{
    static constexpr TypeFlag ETS_PRIMITIVE =
        TypeFlag::ETS_NUMERIC | TypeFlag::CHAR | TypeFlag::ETS_BOOLEAN | TypeFlag::ETS_VOID;

    // Do not modify
    ES2PANDA_ASSERT(!HasTypeFlag(ETS_PRIMITIVE) == IsSaneETSReferenceType(this));
    return HasTypeFlag(ETS_PRIMITIVE);
}

bool Type::IsETSReferenceType() const
{
    // Do not modify
    return !IsETSPrimitiveType();
}

bool Type::IsETSUnboxableObject() const
{
    return (IsETSObjectType() && AsETSObjectType()->HasObjectFlag(ETSObjectFlags::UNBOXABLE_TYPE)) ||
           IsETSUndefinedType();
}

Type *ETSChecker::GetNonConstantType(Type *type)
{
    ES2PANDA_ASSERT(type != nullptr);

    if (type->IsETSUnionType()) {
        std::vector<Type *> nonConstTypes;
        for (auto *ct : type->AsETSUnionType()->ConstituentTypes()) {
            nonConstTypes.emplace_back(GetNonConstantType(ct));
        }
        return CreateETSUnionType(std::move(nonConstTypes));
    }

    if (!type->HasTypeFlag(TypeFlag::CONSTANT)) {
        return type;
    }

    if (type->IsETSStringType()) {
        return GlobalBuiltinETSStringType();
    }

    if (type->IsETSBigIntType()) {
        return GlobalETSBigIntType();
    }

    // Avoid circular dependencies for base object types
    if (type->IsETSObjectType() && !type->HasTypeFlag(TypeFlag::GENERIC)) {
        return type->AsETSObjectType()->GetBaseType();
    }

    auto *clone = type->Clone(this);
    clone->RemoveTypeFlag(checker::TypeFlag::CONSTANT);
    return clone;
}

Type *ETSChecker::GetTypeOfSetterGetter(varbinder::Variable *const var)
{
    auto *propType = var->TsType()->AsETSFunctionType();
    if (propType->HasTypeFlag(checker::TypeFlag::GETTER)) {
        auto *getter = propType->FindGetter();
        ES2PANDA_ASSERT(getter != nullptr);
        return getter->ReturnType();
    }

    if (propType->FindSetter()->Params().empty()) {
        var->SetTsType(GlobalTypeError());
        return GlobalTypeError();
    }

    return propType->FindSetter()->Params()[0]->TsType();
}

Type *ETSChecker::CreateSyntheticTypeFromOverload(varbinder::Variable *const var)
{
    auto *overloadDeclaration = var->Declaration()->Node()->AsOverloadDeclaration();
    std::vector<Signature *> signatures;
    ETSFunctionType *syntheticFunctionType =
        CreateETSMethodType(overloadDeclaration->Id()->Name(), {{}, Allocator()->Adapter()});

    for (auto *overloadFunction : overloadDeclaration->OverloadedList()) {
        Type *functionType = overloadFunction->Check(this);
        if (functionType->IsTypeError()) {
            overloadDeclaration->SetTsType(GetGlobalTypesHolder()->GlobalTypeError());
            return GetGlobalTypesHolder()->GlobalTypeError();
        }
        ES2PANDA_ASSERT(functionType->IsETSFunctionType());
        for (auto *signature : functionType->AsETSFunctionType()->CallSignatures()) {
            if (std::find(signatures.begin(), signatures.end(), signature) != signatures.end()) {
                continue;
            }
            signatures.emplace_back(signature);
        }
    }

    for (auto &s : signatures) {
        syntheticFunctionType->AddCallSignature(s);
    }

    syntheticFunctionType->SetVariable(var);
    var->SetTsType(syntheticFunctionType);
    overloadDeclaration->SetTsType(syntheticFunctionType);
    return syntheticFunctionType;
}

SavedCheckerContext ETSChecker::CreateSavedCheckerContext(varbinder::Variable *const var)
{
    // Before computing the given variables type, we have to make a new checker context frame so that the checking is
    // done in the proper context, and have to enter the scope where the given variable is declared, so reference
    // resolution works properly
    auto constexpr STATUS = CheckerStatus::NO_OPTS;
    for (auto *iter = var->Declaration()->Node()->Parent(); iter != nullptr; iter = iter->Parent()) {
        if (iter->IsMethodDefinition()) {
            auto *methodDef = iter->AsMethodDefinition();
            ES2PANDA_ASSERT(methodDef->TsType());
            auto *func = methodDef->Function();
            ES2PANDA_ASSERT(func != nullptr);
            return SavedCheckerContext(this, STATUS, nullptr, func->Signature());
        }
        if (iter->IsClassDefinition()) {
            auto *classDef = iter->AsClassDefinition();
            Type *containingClass {};
            if (classDef->TsType() == nullptr) {
                containingClass = BuildBasicClassProperties(classDef);
                ResolveDeclaredMembersOfObject(containingClass);
            } else {
                containingClass = classDef->TsType()->AsETSObjectType();
            }
            ES2PANDA_ASSERT(classDef->TsType());
            if (!containingClass->IsTypeError()) {
                return SavedCheckerContext(this, STATUS, containingClass->AsETSObjectType());
            }
        }
    }
    return SavedCheckerContext(this, STATUS);
}

static Type *GetTypeFromVarLikeVariableDeclaration(ETSChecker *checker, varbinder::Variable *const var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto *declNode = var->Declaration()->Node();
    if (declNode->IsIdentifier()) {
        declNode = declNode->Parent();
    } else if (declNode->IsETSDestructuring()) {
        for (auto *const element : declNode->AsETSDestructuring()->Elements()) {
            if (element->TsType() == nullptr) {
                continue;
            }
            // NOTE(mozgovoykirill): not supported nested destructuring #275
            if (element->IsArrayPattern()) {
                checker->LogError(diagnostic::NOT_IMPLEMENTED, {}, element->Start());
                return checker->GlobalTypeError();
            }
            ES2PANDA_ASSERT(element->IsIdentifier());
            if (element->AsIdentifier()->Name().Is(var->Name().Utf8())) {
                return element->TsType();
            }
        }
    }
    TypeStackElement tse(
        checker, var->Declaration(),
        // OHOS CC thinks initializer lists are statement blocks...
        // CC-OFFNXT(G.FMT.03-CPP) project code style
        {{diagnostic::CIRCULAR_DEPENDENCY, util::DiagnosticMessageParams {var->Declaration()->Name()}}},
        declNode->Start());
    if (tse.HasTypeError()) {
        var->SetTsType(checker->GlobalTypeError());
        return checker->GlobalTypeError();
    }
    return var->SetTsType(declNode->Check(checker));
}

Type *ETSChecker::GetTypeFromVariableDeclaration(varbinder::Variable *const var)
{
    Type *variableType = nullptr;

    switch (var->Declaration()->Type()) {
        case varbinder::DeclType::CLASS: {
            auto *classDef = var->Declaration()->Node()->AsClassDefinition();
            BuildBasicClassProperties(classDef);
            variableType = classDef->TsType();
            break;
        }

        case varbinder::DeclType::CONST:
            [[fallthrough]];
        case varbinder::DeclType::READONLY:
            [[fallthrough]];
        case varbinder::DeclType::LET:
            [[fallthrough]];
        case varbinder::DeclType::VAR: {
            variableType = GetTypeFromVarLikeVariableDeclaration(this, var);
            break;
        }

        case varbinder::DeclType::FUNC:
            [[fallthrough]];
        case varbinder::DeclType::IMPORT:
            variableType = var->Declaration()->Node()->Check(this);
            break;

        case varbinder::DeclType::TYPE_ALIAS:
            variableType = GetTypeFromTypeAliasReference(var);
            break;

        case varbinder::DeclType::INTERFACE:
            variableType = BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
            break;

        case varbinder::DeclType::ANNOTATIONUSAGE:
            [[fallthrough]];
        case varbinder::DeclType::ANNOTATIONDECL:
            break;

        default:
            ES2PANDA_ASSERT(IsAnyError());
            break;
    }

    return variableType != nullptr ? variableType : GlobalTypeError();
}

Type *ETSChecker::GetTypeOfVariable(varbinder::Variable *const var)
{
    if (IsVariableExtensionAccessor(var)) {
        return var->TsType();
    }

    if (IsVariableGetterSetter(var)) {
        return GetTypeOfSetterGetter(var);
    }

    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    checker::SavedCheckerContext savedContext = CreateSavedCheckerContext(var);
    checker::ScopeContext scopeCtx(this, var->GetScope());

    return GetTypeFromVariableDeclaration(var);
}

// Determine if unchecked cast is needed and yield guaranteed source type
Type *ETSChecker::GuaranteedTypeForUncheckedCast(Type *base, Type *substituted)
{
    // Apparent type acts as effective representation for type.
    //  For T extends SomeClass|undefined
    //  Apparent(Int|T|null) is Int|SomeClass|undefined|null
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    auto *appBase = GetApparentType(base);
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    auto *appSubst = GetApparentType(substituted);
    // Base is supertype of Substituted AND Substituted is supertype of Base
    return Relation()->IsIdenticalTo(appSubst, appBase) ? nullptr : appBase;
}

// Determine if substituted property access requires cast from erased type
Type *ETSChecker::GuaranteedTypeForUncheckedPropertyAccess(varbinder::Variable *const prop)
{
    if (IsVariableStatic(prop)) {
        return nullptr;
    }

    if (prop->TsType() != nullptr && prop->TsType()->IsTypeError()) {
        return nullptr;
    }

    if (IsVariableGetterSetter(prop)) {
        auto *method = prop->TsType()->AsETSFunctionType();
        if (!method->HasTypeFlag(checker::TypeFlag::GETTER)) {
            return nullptr;
        }
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        return GuaranteedTypeForUncheckedCallReturn(method->FindGetter());
    }
    if (prop->Declaration() == nullptr || prop->Declaration()->Node() == nullptr) {
        return nullptr;
    }

    switch (auto node = prop->Declaration()->Node(); node->Type()) {
        case ir::AstNodeType::CLASS_PROPERTY: {
            auto *id = node->AsClassProperty()->Id();
            ES2PANDA_ASSERT(id != nullptr);
            auto baseProp = id->Variable();
            if (baseProp == prop) {
                return nullptr;
            }
            // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
            return GuaranteedTypeForUncheckedCast(GetTypeOfVariable(baseProp), GetTypeOfVariable(prop));
        }
        case ir::AstNodeType::METHOD_DEFINITION:
        case ir::AstNodeType::CLASS_DEFINITION:
            return GetTypeOfVariable(prop);
        default:
            return nullptr;
    }
}

// Determine if substituted method cast requires cast from erased type
Type *ETSChecker::GuaranteedTypeForUncheckedCallReturn(Signature *sig)
{
    ES2PANDA_ASSERT(sig != nullptr);
    ES2PANDA_ASSERT(sig->HasFunction());
    ES2PANDA_ASSERT(sig);
    if (sig->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE)) {
        return sig->ReturnType();
    }
    auto *const baseSig = sig->Function() != nullptr ? sig->Function()->Signature() : nullptr;
    if (baseSig == nullptr || baseSig == sig) {
        return nullptr;
    }
    // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
    return GuaranteedTypeForUncheckedCast(baseSig->ReturnType(), sig->ReturnType());
}

Type *ETSChecker::GuaranteedTypeForUnionFieldAccess(ir::MemberExpression *memberExpression, ETSUnionType *etsUnionType)
{
    const auto &types = etsUnionType->ConstituentTypes();
    std::vector<checker::Type *> apparentTypes;
    const auto *prop = memberExpression->Property();
    util::StringView propertyName;
    if (prop->IsIdentifier()) {
        propertyName = prop->AsIdentifier()->Name();
    } else if (prop->IsStringLiteral()) {
        propertyName = prop->AsStringLiteral()->Str();
    } else {
        return GlobalTypeError();
    }

    for (auto *type : types) {
        auto searchFlags = PropertySearchFlags::SEARCH_FIELD | PropertySearchFlags::SEARCH_METHOD |
                           PropertySearchFlags::SEARCH_IN_BASE;
        if (!type->IsETSObjectType()) {
            return nullptr;
        }
        auto *fieldVar = type->AsETSObjectType()->GetProperty(propertyName, searchFlags);
        if (fieldVar == nullptr) {
            return nullptr;
        }
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        auto *fieldType = GuaranteedTypeForUncheckedPropertyAccess(fieldVar);
        if (fieldType != nullptr) {
            apparentTypes.push_back(fieldType);
        }
    }
    return CreateETSUnionType(std::move(apparentTypes));
}

bool ETSChecker::CheckTypeParamsRecursion(ir::TSTypeParameterInstantiation *typeParams,
                                          std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    bool allowed = true;
    for (auto *typeParam : typeParams->Params()) {
        if (typeParam->IsETSTypeReference()) {
            allowed &= CheckTypeReferencePartRecursion(typeParam->AsETSTypeReference()->Part(), typeAliases);
        }
    }
    return allowed;
}

bool ETSChecker::CheckTypeReferencePartRecursion(ir::ETSTypeReferencePart *part,
                                                 std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    if (!part->Name()->IsIdentifier() && !part->Name()->IsTSQualifiedName()) {
        return false;
    }
    auto *var = part->Name()->IsIdentifier() ? part->Name()->Variable()
                                             : part->Name()->AsTSQualifiedName()->Right()->Variable();
    if (part->Name()->Variable() == nullptr) {
        return true;
    }

    auto const *const decl = var->Declaration();
    if (auto const *const node = decl->Node(); node != nullptr && node->IsTSTypeAliasDeclaration()) {
        bool allowed = IsAllowedTypeAliasRecursion(node->AsTSTypeAliasDeclaration(), typeAliases);
        if (allowed && part->TypeParams() != nullptr) {
            allowed &= CheckTypeParamsRecursion(part->TypeParams(), typeAliases);
        }

        return allowed;
    }

    return true;
}

bool ETSChecker::CheckTypeNodeRecursion(const ir::TypeNode *typeNode,
                                        std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    if (typeNode->IsETSTypeReference()) {
        return CheckTypeReferencePartRecursion(const_cast<ir::TypeNode *>(typeNode)->AsETSTypeReference()->Part(),
                                               typeAliases);
    }

    bool result = true;

    if (typeNode->IsETSUnionType()) {
        for (auto &type : const_cast<ir::TypeNode *>(typeNode)->AsETSUnionType()->Types()) {
            result &= CheckTypeNodeRecursion(type, typeAliases);
        }
    }

    if (result && typeNode->IsETSTuple()) {
        for (auto &type : const_cast<ir::TypeNode *>(typeNode)->AsETSTuple()->GetTupleTypeAnnotationsList()) {
            result &= CheckTypeNodeRecursion(type, typeAliases);
        }
    }

    if (!result || !typeNode->IsETSFunctionType()) {
        return result;
    }
    auto *funcType = const_cast<ir::TypeNode *>(typeNode)->AsETSFunctionType();
    auto *returnType = funcType->ReturnType();
    if (returnType != nullptr) {
        result &= CheckTypeNodeRecursion(returnType, typeAliases);
    }
    if (result) {
        for (auto *param : funcType->Params()) {
            if (!param->IsETSParameterExpression()) {
                continue;
            }
            auto *typeAnno = param->AsETSParameterExpression()->TypeAnnotation();
            if (typeAnno == nullptr) {
                continue;
            }
            result &= CheckTypeNodeRecursion(typeAnno, typeAliases);
        }
    }
    return result;
}

bool ETSChecker::IsAllowedTypeAliasRecursion(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                             std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    RecursionPreserver<const ir::TSTypeAliasDeclaration> recursionPreserver(typeAliases, typeAliasNode);

    if (*recursionPreserver) {
        return false;
    }

    return CheckTypeNodeRecursion(typeAliasNode->TypeAnnotation(), typeAliases);
}

Type *ETSChecker::GetTypeFromTypeAliasReference(varbinder::Variable *var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto *const aliasTypeNode = var->Declaration()->Node()->AsTSTypeAliasDeclaration();
    std::unordered_set<const ir::TSTypeAliasDeclaration *> typeAliases;
    auto isAllowedRecursion = IsAllowedTypeAliasRecursion(aliasTypeNode, typeAliases);

    TypeStackElement tse(this, aliasTypeNode, {{diagnostic::CYCLIC_ALIAS}}, aliasTypeNode->Start(), isAllowedRecursion);

    if (tse.HasTypeError()) {
        return var->SetTsType(GlobalTypeError());
    }

    auto *typeAliasType = tse.GetElementType();

    if (typeAliasType != nullptr) {
        typeAliasType->AsETSTypeAliasType()->SetRecursive();
        return var->SetTsType(typeAliasType);
    }

    typeAliasType = CreateETSTypeAliasType(aliasTypeNode->Id()->Name(), aliasTypeNode);
    tse.SetElementType(typeAliasType);
    if (aliasTypeNode->TypeParams() != nullptr) {
        auto [typeParamTypes, ok] = CreateUnconstrainedTypeParameters(aliasTypeNode->TypeParams());
        ES2PANDA_ASSERT(typeAliasType != nullptr);
        typeAliasType->AsETSTypeAliasType()->SetTypeArguments(std::move(typeParamTypes));
        tse.SetElementType(typeAliasType);
        if (ok) {
            ok = ValidateTypeParameterConstraints(aliasTypeNode->TypeParams());
        }
        if (ok) {
            AssignTypeParameterConstraints(aliasTypeNode->TypeParams());
        }
    }

    aliasTypeNode->Check(this);
    Type *targetType = aliasTypeNode->TypeAnnotation()->GetType(this);
    typeAliasType->AsETSTypeAliasType()->SetTargetType(targetType);

    return var->SetTsType(targetType);
}

Type *ETSChecker::GetTypeFromInterfaceReference(varbinder::Variable *var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    CheckerStatus status = CheckerStatus::IN_STATIC_CONTEXT;
    status &= this->Context().Status();
    this->Context().Status() &= ~CheckerStatus::IN_STATIC_CONTEXT;

    auto *interfaceType = BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
    var->SetTsType(interfaceType);

    this->Context().Status() |= status;
    return interfaceType;
}

Type *ETSChecker::GetTypeFromClassReference(varbinder::Variable *var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto classDef = var->Declaration()->Node()->AsClassDefinition();

    CheckerStatus status = CheckerStatus::IN_STATIC_CONTEXT;
    status &= this->Context().Status();
    this->Context().Status() &= ~CheckerStatus::IN_STATIC_CONTEXT;

    auto *classType = BuildBasicClassProperties(classDef);
    var->SetTsType(classType);
    this->Context().Status() |= status;
    return classType;
}

Type *ETSChecker::GetTypeFromTypeParameterReference(varbinder::LocalVariable *var, const lexer::SourcePosition &pos)
{
    ES2PANDA_ASSERT(var->Declaration()->Node()->IsTSTypeParameter());
    if ((var->Declaration()->Node()->AsTSTypeParameter()->Parent()->Parent()->IsClassDefinition() ||
         var->Declaration()->Node()->AsTSTypeParameter()->Parent()->Parent()->IsTSInterfaceDeclaration()) &&
        HasStatus(CheckerStatus::IN_STATIC_CONTEXT)) {
        return TypeError(var, diagnostic::STATIC_REF_TO_NONSTATIC, {var->Name()}, pos);
    }

    return var->TsType();
}

Type *ETSChecker::GetNormalizedType(Type *tsType)
{
    return tsType != nullptr && tsType->IsETSUnionType() ? tsType->AsETSUnionType()->NormalizedType() : tsType;
}

bool ETSChecker::CheckAmbientAnnotationFieldInitializer(ir::Expression *init, ir::Expression *expected)
{
    if (init->Type() != expected->Type()) {
        return false;
    }

    switch (init->Type()) {
        case ir::AstNodeType::NUMBER_LITERAL:
        case ir::AstNodeType::BOOLEAN_LITERAL:
        case ir::AstNodeType::STRING_LITERAL:
        case ir::AstNodeType::ARRAY_EXPRESSION:
        case ir::AstNodeType::MEMBER_EXPRESSION:
        case ir::AstNodeType::UNARY_EXPRESSION: {
            if (CheckAmbientAnnotationFieldInitializerValue(init, expected)) {
                break;
            }
            LogError(diagnostic::AMBIENT_ANNOT_FIELD_INIT_MISMATCH, {}, init->Start());
            return false;
        }
        default:
            ES2PANDA_UNREACHABLE();
    }

    return true;
}

static bool IsValidateUnaryExpression(lexer::TokenType operatorType)
{
    return operatorType == lexer::TokenType::PUNCTUATOR_PLUS || operatorType == lexer::TokenType::PUNCTUATOR_MINUS;
}

bool ETSChecker::CheckAmbientAnnotationFieldInitializerValue(ir::Expression *init, ir::Expression *expected)
{
    switch (init->Type()) {
        case ir::AstNodeType::NUMBER_LITERAL: {
            return init->AsNumberLiteral()->Number().GetDouble() == expected->AsNumberLiteral()->Number().GetDouble();
        }
        case ir::AstNodeType::BOOLEAN_LITERAL: {
            return init->AsBooleanLiteral()->Value() == expected->AsBooleanLiteral()->Value();
        }
        case ir::AstNodeType::STRING_LITERAL: {
            return init->AsStringLiteral()->Str() == expected->AsStringLiteral()->Str();
        }
        case ir::AstNodeType::ARRAY_EXPRESSION: {
            const auto &elements = init->AsArrayExpression()->Elements();
            const auto &expectedElements = expected->AsArrayExpression()->Elements();
            if (elements.size() != expectedElements.size()) {
                return false;
            }
            for (size_t i = 0; i < elements.size(); ++i) {
                if (!CheckAmbientAnnotationFieldInitializer(elements[i], expectedElements[i])) {
                    return false;
                }
            }
            return true;
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            if (!Relation()->IsIdenticalTo(init->TsType(), expected->TsType())) {
                return false;
            }
            auto elem = init->AsMemberExpression()->Property()->AsIdentifier()->Name();
            auto expectedElem = expected->AsMemberExpression()->Property()->AsIdentifier()->Name();
            return elem == expectedElem;
        }
        case ir::AstNodeType::UNARY_EXPRESSION: {
            if (!IsValidateUnaryExpression(init->AsUnaryExpression()->OperatorType()) ||
                !IsValidateUnaryExpression(expected->AsUnaryExpression()->OperatorType())) {
                LogError(diagnostic::ILLEGAL_UNARY_OP, {}, init->Start());
                return false;
            }
            if (init->AsUnaryExpression()->OperatorType() != expected->AsUnaryExpression()->OperatorType()) {
                return false;
            }
            return CheckAmbientAnnotationFieldInitializer(init->AsUnaryExpression()->Argument(),
                                                          expected->AsUnaryExpression()->Argument());
        }
        default:
            ES2PANDA_UNREACHABLE();
    }
}

void ETSChecker::CheckAmbientAnnotation(ir::AnnotationDeclaration *annoImpl, ir::AnnotationDeclaration *annoDecl)
{
    std::unordered_map<util::StringView, ir::ClassProperty *> fieldMap;

    for (auto *prop : annoDecl->Properties()) {
        auto *field = prop->AsClassProperty();
        ES2PANDA_ASSERT(field->Id() != nullptr);
        fieldMap[field->Id()->Name()] = field;
    }

    for (auto *prop : annoImpl->Properties()) {
        auto *field = prop->AsClassProperty();
        auto *id = field->Id();
        ES2PANDA_ASSERT(id != nullptr);
        auto fieldName = id->Name();
        auto fieldDeclIter = fieldMap.find(fieldName);
        if (fieldDeclIter == fieldMap.end()) {
            LogError(diagnostic::AMBIENT_ANNOT_IMPL_OF_UNDEFINED_FIELD, {fieldName, annoDecl->GetBaseName()->Name()},
                     field->Start());
            continue;
        }

        auto *fieldDecl = fieldDeclIter->second;
        fieldDecl->Check(this);
        if (!Relation()->IsIdenticalTo(field->TsType(), fieldDecl->TsType())) {
            LogError(diagnostic::AMBIENT_ANNOT_FIELD_TYPE_MISMATCH, {fieldName, annoDecl->GetBaseName()->Name()},
                     field->TypeAnnotation()->Start());
        }

        bool hasValueMismatch = (field->Value() == nullptr) != (fieldDecl->Value() == nullptr);
        bool initializerInvalid = field->Value() != nullptr && fieldDecl->Value() != nullptr &&
                                  !CheckAmbientAnnotationFieldInitializer(field->Value(), fieldDecl->Value());
        if (hasValueMismatch || initializerInvalid) {
            LogError(diagnostic::AMBIENT_ANNOT_FIELD_MISMATCH, {fieldName, annoDecl->GetBaseName()->Name()},
                     field->Start());
        }
        fieldMap.erase(fieldDeclIter);
    }

    for (auto it : fieldMap) {
        LogError(diagnostic::AMBIENT_ANNOT_FIELD_MISSING_IMPL,
                 {it.second->Key()->AsIdentifier()->Name(), annoDecl->GetBaseName()->Name()}, annoImpl->Start());
    }
}

void ETSChecker::CheckFunctionSignatureAnnotations(const ArenaVector<ir::Expression *> &params,
                                                   ir::TSTypeParameterDeclaration *typeParams,
                                                   ir::TypeNode *returnTypeAnnotation)
{
    for (auto *param : params) {
        if (param->IsETSParameterExpression()) {
            CheckAnnotations(param->AsETSParameterExpression());
            if (param->AsETSParameterExpression()->TypeAnnotation() != nullptr) {
                CheckAnnotations(param->AsETSParameterExpression()->TypeAnnotation());
            }
        }
    }

    if (typeParams != nullptr) {
        for (auto *typeParam : typeParams->Params()) {
            CheckAnnotations(typeParam);
        }
    }

    if (returnTypeAnnotation != nullptr) {
        ValidateThisUsage(returnTypeAnnotation);
        CheckAnnotations(returnTypeAnnotation);
    }
}

bool ETSChecker::CheckAndLogInvalidThisUsage(const ir::TypeNode *type, const diagnostic::DiagnosticKind &diagnostic)
{
    if (type->IsTSThisType()) {
        LogError(diagnostic, {}, type->Start());
        return true;
    }
    return false;
}

bool ETSChecker::IsFixedArray(ir::ETSTypeReferencePart *part)
{
    return part->Name()->IsIdentifier() &&
           part->Name()->AsIdentifier()->Name().Mutf8() == compiler::Signatures::FIXED_ARRAY_TYPE_NAME;
}

bool ETSChecker::IsValueArray(ir::ETSTypeReferencePart *part)
{
    return part->Name()->IsIdentifier() &&
           part->Name()->AsIdentifier()->Name().Mutf8() == compiler::Signatures::VALUE_ARRAY_TYPE_NAME;
}

void ETSChecker::ValidateThisUsage(const ir::TypeNode *returnTypeAnnotation)
{
    if (returnTypeAnnotation->IsETSUnionType()) {
        auto types = returnTypeAnnotation->AsETSUnionType()->Types();
        for (auto type : types) {
            if (CheckAndLogInvalidThisUsage(type, diagnostic::NOT_ALLOWED_THIS_IN_UNION_TYPE)) {
                return;
            }
            ValidateThisUsage(type);
        }
        return;
    }
    if (returnTypeAnnotation->IsETSTuple()) {
        auto types = returnTypeAnnotation->AsETSTuple()->GetTupleTypeAnnotationsList();
        for (auto type : types) {
            if (CheckAndLogInvalidThisUsage(type, diagnostic::NOT_ALLOWED_THIS_IN_TUPLE_TYPE)) {
                return;
            }
            ValidateThisUsage(type);
        }
        return;
    }
    if (returnTypeAnnotation->IsETSTypeReference() &&
        (IsFixedArray(returnTypeAnnotation->AsETSTypeReference()->Part()) ||
         IsValueArray(returnTypeAnnotation->AsETSTypeReference()->Part()))) {
        if (returnTypeAnnotation->AsETSTypeReference()->Part()->TypeParams() != nullptr) {
            auto elementType = returnTypeAnnotation->AsETSTypeReference()->Part()->TypeParams()->Params()[0];
            if (CheckAndLogInvalidThisUsage(elementType, diagnostic::NOT_ALLOWED_THIS_IN_ARRAY_TYPE)) {
                return;
            }
            ValidateThisUsage(elementType);
        }
        return;
    }
}

void ETSChecker::CheckAnnotations(const ArenaVector<ir::AnnotationUsage *> &annotations)
{
    ES2PANDA_ASSERT(!annotations.empty());

    std::unordered_set<util::StringView> seenAnnotations;
    for (const auto &anno : annotations) {
        anno->Check(this);
        CheckAnnotationRetention(anno);
        CheckAnnotationTarget(anno);

        auto annoName = anno->GetBaseName()->Name();
        if (seenAnnotations.find(annoName) != seenAnnotations.end()) {
            LogError(diagnostic::ANNOT_DUPLICATE, {annoName}, anno->Start());
        }
        seenAnnotations.insert(annoName);
    }
}

std::optional<ir::AnnotationTargets> ETSChecker::GetFunctionTarget(ir::ScriptFunction *func)
{
    if (func == nullptr) {
        return std::nullopt;
    }

    auto declNode = Context().ContainingClass()->GetDeclNode();
    ES2PANDA_ASSERT(declNode->IsClassDefinition() || declNode->IsTSInterfaceDeclaration());
    if (declNode->IsTSInterfaceDeclaration()) {
        if (func->IsInterfaceProperty()) {
            return ir::AnnotationTargets::INTERFACE_PROPERTY;
        }
        if (func->IsGetter()) {
            return ir::AnnotationTargets::INTERFACE_GETTER;
        }
        if (func->IsSetter()) {
            return ir::AnnotationTargets::INTERFACE_SETTER;
        }
        return ir::AnnotationTargets::INTERFACE_METHOD;
    }

    auto *classDef = declNode->AsClassDefinition();
    if (classDef->IsModule()) {
        return func->HasReceiver() ? ir::AnnotationTargets::FUNCTION_WITH_RECEIVER : ir::AnnotationTargets::FUNCTION;
    }
    if (func->IsGetter()) {
        return ir::AnnotationTargets::CLASS_GETTER;
    }
    if (func->IsSetter()) {
        return ir::AnnotationTargets::CLASS_SETTER;
    }
    return ir::AnnotationTargets::CLASS_METHOD;
}

std::optional<ir::AnnotationTargets> ETSChecker::GetParentNodeTarget(ir::AstNode *parent)
{
    if (parent == nullptr) {
        ES2PANDA_UNREACHABLE();
    }

    // Top-Level Declarations
    if (parent->IsClassDefinition()) {
        auto *classDef = parent->AsClassDefinition();
        if (classDef->IsNamespaceTransformed()) {
            return ir::AnnotationTargets::NAMESPACE;
        }

        if (classDef->IsEnumTransformed()) {
            return ir::AnnotationTargets::ENUMERATION;
        }

        if (classDef->IsFromStruct()) {
            return ir::AnnotationTargets::STRUCT;
        }
        return ir::AnnotationTargets::CLASS;
    }

    if (parent->IsTSInterfaceDeclaration()) {
        return ir::AnnotationTargets::INTERFACE;
    }

    if (parent->IsTSTypeAliasDeclaration()) {
        return ir::AnnotationTargets::TYPE_ALIAS;
    }

    if (parent->IsVariableDeclaration() || (parent->IsClassProperty() && parent->Parent()->IsClassDefinition() &&
                                            parent->Parent()->AsClassDefinition()->IsModule())) {
        return ir::AnnotationTargets::VARIABLE;
    }

    // Class Members
    if (parent->IsClassProperty()) {
        return ir::AnnotationTargets::CLASS_FIELD;
    }
    if (parent->IsScriptFunction()) {
        return GetFunctionTarget(parent->AsScriptFunction());
    }

    // Other targets
    if (parent->IsArrowFunctionExpression()) {
        return ir::AnnotationTargets::LAMBDA;
    }
    if (parent->IsETSParameterExpression()) {
        return ir::AnnotationTargets::PARAMETER;
    }
    if (parent->IsETSTypeReference() || parent->IsTSTypeParameter() || parent->IsETSFunctionType()) {
        return ir::AnnotationTargets::TYPE;
    }
    return std::nullopt;
}

static const std::unordered_map<std::string_view, ir::AnnotationTargets> &GetAnnotationTargetMap()
{
    static const std::unordered_map<std::string_view, ir::AnnotationTargets> TARGET_MAP = {
        {"CLASS", ir::AnnotationTargets::CLASS},
        {"ENUMERATION", ir::AnnotationTargets::ENUMERATION},
        {"FUNCTION", ir::AnnotationTargets::FUNCTION},
        {"FUNCTION_WITH_RECEIVER", ir::AnnotationTargets::FUNCTION_WITH_RECEIVER},
        {"INTERFACE", ir::AnnotationTargets::INTERFACE},
        {"NAMESPACE", ir::AnnotationTargets::NAMESPACE},
        {"TYPE_ALIAS", ir::AnnotationTargets::TYPE_ALIAS},
        {"VARIABLE", ir::AnnotationTargets::VARIABLE},
        {"CLASS_FIELD", ir::AnnotationTargets::CLASS_FIELD},
        {"CLASS_METHOD", ir::AnnotationTargets::CLASS_METHOD},
        {"CLASS_GETTER", ir::AnnotationTargets::CLASS_GETTER},
        {"CLASS_SETTER", ir::AnnotationTargets::CLASS_SETTER},
        {"INTERFACE_PROPERTY", ir::AnnotationTargets::INTERFACE_PROPERTY},
        {"INTERFACE_METHOD", ir::AnnotationTargets::INTERFACE_METHOD},
        {"INTERFACE_GETTER", ir::AnnotationTargets::INTERFACE_GETTER},
        {"INTERFACE_SETTER", ir::AnnotationTargets::INTERFACE_SETTER},
        {"LAMBDA", ir::AnnotationTargets::LAMBDA},
        {"PARAMETER", ir::AnnotationTargets::PARAMETER},
        {"STRUCT", ir::AnnotationTargets::STRUCT},
        {"TYPE", ir::AnnotationTargets::TYPE},
    };
    return TARGET_MAP;
}

static const std::unordered_map<ir::AnnotationTargets, std::string_view> &GetAnnotationTargetNameMap()
{
    static const std::unordered_map<ir::AnnotationTargets, std::string_view> TARGET_NAME_MAP = []() {
        std::unordered_map<ir::AnnotationTargets, std::string_view> reverseMap;
        const auto &forwardMap = GetAnnotationTargetMap();
        for (const auto &[name, target] : forwardMap) {
            reverseMap[target] = name;
        }
        return reverseMap;
    }();
    return TARGET_NAME_MAP;
}

static std::string FormatAnnotationTargets(const ArenaVector<ir::AnnotationTargets> &targets)
{
    if (targets.empty()) {
        ES2PANDA_UNREACHABLE();
    }

    const auto &targetNameMap = GetAnnotationTargetNameMap();
    std::string result;
    for (size_t i = 0; i < targets.size(); ++i) {
        if (i > 0) {
            result += ", ";
        }
        auto it = targetNameMap.find(targets[i]);
        if (it != targetNameMap.end()) {
            result += it->second;
        }
    }
    return result;
}

void ETSChecker::CheckAnnotationTarget(ir::AnnotationUsage *anno)
{
    if (anno->GetBaseName()->Name().Utf8() == compiler::Signatures::BUILTIN_TARGET &&
        !anno->Parent()->IsAnnotationDeclaration()) {
        LogError(diagnostic::INVALID_STANDARD_ANNOTATION, {compiler::Signatures::BUILTIN_TARGET}, anno->Start());
        return;
    }
    if (anno->GetBaseName()->Variable() == nullptr ||
        !anno->GetBaseName()->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        return;
    }
    auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    annoDecl->Check(this);

    // Check if annotation targets match the parent node type
    const auto &targets = annoDecl->Targets();
    if (targets.empty()) {
        // No target restriction, annotation can be used anywhere
        return;
    }

    auto parentTarget = GetParentNodeTarget(anno->Parent());
    if (!parentTarget.has_value()) {
        return;
    }

    // Check if the parent target is in the allowed targets list
    auto targetMatches = std::any_of(targets.begin(), targets.end(),
                                     [&parentTarget](const auto &target) { return target == parentTarget.value(); });
    if (!targetMatches) {
        auto annoName = annoDecl->GetBaseName()->Name();
        const auto &targetNameMap = GetAnnotationTargetNameMap();
        auto currentTargetIt = targetNameMap.find(parentTarget.value());
        ES2PANDA_ASSERT(currentTargetIt != targetNameMap.end());
        auto currentTargetStr = currentTargetIt->second;
        auto targetsStr = FormatAnnotationTargets(targets);
        LogError(diagnostic::ANNOTATION_TARGET_MISMATCH, {annoName, std::string(currentTargetStr), targetsStr},
                 anno->Start());
    }
}

static bool IsValidSourceRetentionUsage(ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
{
    bool isTransformedClassProperty = anno->Parent()->IsClassProperty() &&
                                      anno->Parent()->Parent()->IsClassDefinition() &&
                                      anno->Parent()->Parent()->AsClassDefinition()->IsModule();
    return (!anno->Parent()->IsClassDefinition() && !anno->Parent()->IsScriptFunction() &&
            !anno->Parent()->IsETSModule() && !anno->Parent()->IsTSInterfaceDeclaration() &&
            !anno->Parent()->IsETSParameterExpression() && !anno->Parent()->IsClassProperty() &&
            !annoDecl->IsSourceRetention()) ||
           (isTransformedClassProperty && !annoDecl->IsSourceRetention());
}

void ETSChecker::CheckAnnotationRetention(ir::AnnotationUsage *anno)
{
    if (anno->GetBaseName()->Name().Mutf8() == compiler::Signatures::BUILTIN_RETENTION &&
        !anno->Parent()->IsAnnotationDeclaration()) {
        LogError(diagnostic::INVALID_STANDARD_ANNOTATION, {compiler::Signatures::BUILTIN_RETENTION}, anno->Start());
        return;
    }
    if (anno->GetBaseName()->Variable() == nullptr ||
        !anno->GetBaseName()->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        return;
    }
    auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    annoDecl->Check(this);
    if (IsValidSourceRetentionUsage(anno, annoDecl)) {
        LogError(diagnostic::ANNOTATION_ON_LAMBDA_LOCAL_TYPE, {}, anno->Start());
    }
}

void ETSChecker::HandleAnnotationRetention(ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
{
    if (anno->Properties().size() != 1) {
        return;
    }
    const auto value = anno->Properties()[0]->AsClassProperty()->Value();
    if (value->IsStringLiteral()) {
        const auto policyStr = value->AsStringLiteral()->Str().Mutf8();
        if (policyStr == compiler::Signatures::SOURCE_POLICY) {
            annoDecl->SetSourceRetention();
            return;
        }
        if (policyStr == compiler::Signatures::BYTECODE_POLICY) {
            annoDecl->SetBytecodeRetention();
            return;
        }
        if (policyStr == compiler::Signatures::RUNTIME_POLICY) {
            annoDecl->SetRuntimeRetention();
            return;
        }
    }
    LogError(diagnostic::ANNOTATION_POLICY_INVALID, {}, anno->Properties()[0]->Start());
}

void ETSChecker::HandleAnnotationTarget(ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
{
    if (anno->Properties().size() != 1) {
        return;
    }
    const auto value = anno->Properties()[0]->AsClassProperty()->Value();
    if (!value->IsArrayExpression()) {
        return;
    }

    const auto &targetMap = GetAnnotationTargetMap();
    const auto elements = value->AsArrayExpression()->Elements();
    ArenaVector<ir::AnnotationTargets> targets(Allocator()->Adapter());
    std::unordered_set<ir::AnnotationTargets> seenTargets;

    for (auto elem : elements) {
        if (!elem->IsMemberExpression()) {
            continue;
        }
        const auto *memberExpr = elem->AsMemberExpression();
        if (!memberExpr->Property()->IsIdentifier()) {
            continue;
        }
        const auto targetName = memberExpr->Property()->AsIdentifier()->Name().Utf8();
        const auto it = targetMap.find(targetName);
        if (it == targetMap.end()) {
            continue;
        }

        auto targetVal = it->second;
        auto res = seenTargets.insert(targetVal);
        if (!res.second) {
            LogError(diagnostic::ANNOTATION_TARGET_DUPLICATE, {it->first}, memberExpr->Start());
            continue;
        }
        targets.push_back(targetVal);
    }

    if (!targets.empty()) {
        annoDecl->AddTargets(std::move(targets));
    }
}

void ETSChecker::CheckStandardAnnotation(ir::AnnotationUsage *anno)
{
    if (anno->GetBaseName()->Variable() == nullptr || IsTypeError(anno->GetBaseName()->TsType())) {
        return;
    }
    ES2PANDA_ASSERT(anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration() != nullptr);
    auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    auto annoName = annoDecl->InternalName().Mutf8();
    if (annoName.rfind(compiler::Signatures::STD_ANNOTATIONS) != 0 &&
        annoName != "arkruntime.annotation.AccessRestriction") {  // #34625
        LogError(diagnostic::STANDARD_ANNOTATION_REQUIRED, {}, anno->Start());
    }
    if (annoName == compiler::Signatures::STD_ANNOTATIONS_RETENTION) {
        HandleAnnotationRetention(anno, anno->Parent()->AsAnnotationDeclaration());
    } else if (annoName == compiler::Signatures::STD_ANNOTATIONS_TARGET) {
        HandleAnnotationTarget(anno, anno->Parent()->AsAnnotationDeclaration());
    }
}

static auto IsNonArrayLiteral(ir::Expression *init)
{
    if ((init == nullptr) || init->IsLiteral()) {
        return true;
    }

    if (init->TsType() != nullptr && init->TsType()->IsETSEnumType() &&
        init->TsType()->AsETSEnumType()->NodeIsEnumLiteral(init)) {
        return true;
    }
    return false;
}

static auto IsValidAnnotationPropInitializer(ir::Expression *init)
{
    if (IsNonArrayLiteral(init)) {
        return true;
    }

    if (init->IsArrayExpression()) {
        for (auto elem : init->AsArrayExpression()->Elements()) {
            if (!IsValidAnnotationPropInitializer(elem)) {
                return false;
            }
        }
        return true;
    }
    return false;
}

static bool ValidateAnnotationPropertyType(checker::Type *type, ETSChecker *checker)
{
    if (type == nullptr || type->IsTypeError()) {
        ES2PANDA_ASSERT(type == nullptr || !type->IsTypeError() || checker->IsAnyError());
        return false;
    }

    if (type->IsETSArrayType() || type->IsETSResizableArrayType()) {
        return ValidateAnnotationPropertyType(checker->GetElementTypeOfArray(type), checker);
    }

    auto relation = checker->Relation();
    return type->IsETSEnumType() || type->IsETSStringType() ||
           (type->IsETSObjectType() && (relation->IsSupertypeOf(checker->GlobalETSBooleanBuiltinType(), type) ||
                                        relation->IsSupertypeOf(checker->GlobalByteBuiltinType(), type) ||
                                        relation->IsSupertypeOf(checker->GlobalShortBuiltinType(), type) ||
                                        relation->IsSupertypeOf(checker->GlobalIntBuiltinType(), type) ||
                                        relation->IsSupertypeOf(checker->GlobalLongBuiltinType(), type) ||
                                        relation->IsSupertypeOf(checker->GlobalFloatBuiltinType(), type) ||
                                        relation->IsSupertypeOf(checker->GlobalDoubleBuiltinType(), type)));
}

void ETSChecker::CheckAnnotationPropertyType(ir::ClassProperty *property)
{
    // typeAnnotation check
    if (!ValidateAnnotationPropertyType(property->TsType(), this)) {
        LogError(diagnostic::ANNOT_FIELD_INVALID_TYPE, {}, property->Start());
    }

    if (IsValidAnnotationPropInitializer(property->Value())) {
        return;
    }

    // Avoid outputting the same syntax and type errors.
    if (property->Value()->IsBrokenExpression()) {
        ES2PANDA_ASSERT(IsAnyError());
        return;
    }

    LogError(diagnostic::ANNOTATION_FIELD_NONLITERAL, {}, property->Value()->Start());
}

static void ValidateAnnotationArgumentProperty(ETSChecker *checker, ir::ClassProperty *param,
                                               ir::ClassProperty *declaredProperty)
{
    auto *value = param->Value();
    if (value == nullptr || declaredProperty == nullptr) {
        return;
    }

    auto *declaredType = declaredProperty->TsType();
    if (declaredType != nullptr) {
        value->SetPreferredType(declaredType);
    }

    Type *valueType = value->Check(checker);
    if (declaredType != nullptr && valueType != nullptr && !valueType->IsTypeError()) {
        AssignmentContext(checker->Relation(), value, valueType, declaredType, value->Start(),
                          {{diagnostic::INVALID_ASSIGNMNENT, {valueType, declaredType}}})
            .IsAssignable();
    }

    param->SetTsType(declaredType);
    if (declaredType != nullptr) {
        checker->CheckAnnotationPropertyType(param);
    }
}

void ETSChecker::CheckSinglePropertyAnnotation(ir::AnnotationUsage *st, ir::AnnotationDeclaration *annoDecl)
{
    auto *param = st->Properties().at(0)->AsClassProperty();
    if (annoDecl->Properties().size() > 1) {
        LogError(diagnostic::ANNOT_MULTIPLE_FIELD, {st->GetBaseName()->Name()}, st->Start());
    }

    auto *declaredProperty =
        annoDecl->Properties().empty() ? nullptr : annoDecl->Properties().front()->AsClassProperty();
    ValidateAnnotationArgumentProperty(this, param, declaredProperty);
}

void ETSChecker::CheckMultiplePropertiesAnnotation(ir::AnnotationUsage *st, util::StringView const &baseName,
                                                   ArenaUnorderedMap<util::StringView, ir::ClassProperty *> &fieldMap)
{
    for (auto *it : st->Properties()) {
        auto *param = it->AsClassProperty();
        auto *id = param->Id();
        ES2PANDA_ASSERT(id != nullptr);
        auto result = fieldMap.find(id->Name());
        if (result == fieldMap.end()) {
            LogError(diagnostic::ANNOT_PROP_UNDEFINED, {id->Name(), baseName}, param->Start());
            continue;
        }

        ValidateAnnotationArgumentProperty(this, param, result->second);
        fieldMap.erase(result);
    }
}

Type *ETSChecker::MaybeUnboxInRelation(Type *type)
{
    if (type == nullptr) {
        return nullptr;
    }

    if (type->IsETSPrimitiveType()) {
        return type;
    }

    if (!type->IsETSUnboxableObject()) {
        return nullptr;
    }

    auto savedResult = Relation()->IsTrue();
    Relation()->Result(false);

    UnboxingConverter converter = UnboxingConverter(AsETSChecker(), Relation(), type, type);
    Relation()->Result(savedResult);
    return converter.Result();
}

Type *ETSChecker::MaybeUnboxConditionalInRelation(Type *const objectType)
{
    if (objectType != nullptr && objectType->IsTypeError()) {
        return objectType;
    }

    if (objectType == nullptr) {
        return nullptr;
    }

    if (auto *unboxed = MaybeUnboxInRelation(objectType); unboxed != nullptr) {
        return unboxed;
    }

    return objectType;
}

Type *ETSChecker::MaybeBoxInRelation(Type *objectType)
{
    if (objectType == nullptr) {
        return nullptr;
    }

    if (objectType->IsETSUnboxableObject()) {
        return objectType;
    }

    if (!objectType->IsETSPrimitiveType()) {
        return nullptr;
    }

    auto savedResult = Relation()->IsTrue();
    Relation()->Result(false);

    BoxingConverter converter = BoxingConverter(AsETSChecker(), Relation(), objectType,
                                                Checker::GetGlobalTypesHolder()->GlobalIntegerBuiltinType());
    Relation()->Result(savedResult);
    return converter.Result();
}

Type *ETSChecker::MaybeBoxType(Type *type) const
{
    ES2PANDA_ASSERT(type != nullptr);
    return type->IsETSPrimitiveType() ? BoxingConverter::Convert(this, type) : type;
}

Type *ETSChecker::MaybeUnboxType(Type *type) const
{
    ES2PANDA_ASSERT(type != nullptr);
    return type->IsETSUnboxableObject() ? UnboxingConverter::Convert(this, type) : type;
}

Type const *ETSChecker::MaybeBoxType(Type const *type) const
{
    return MaybeBoxType(const_cast<Type *>(type));
}

Type const *ETSChecker::MaybeUnboxType(Type const *type) const
{
    return MaybeUnboxType(const_cast<Type *>(type));
}

void ETSChecker::CheckUnboxedTypeWidenable(TypeRelation *relation, Type *target, Type *self)
{
    // NOTE: vpukhov. handle union type
    auto unboxedType = MaybeUnboxInRelation(target);
    if (unboxedType == nullptr) {
        return;
    }
    WideningConverter(this, relation, unboxedType, self);
}

void ETSChecker::CheckUnboxedTypesAssignable(TypeRelation *relation, Type *source, Type *target)
{
    auto *unboxedSourceType = relation->GetChecker()->AsETSChecker()->MaybeUnboxInRelation(source);
    auto *unboxedTargetType = relation->GetChecker()->AsETSChecker()->MaybeUnboxInRelation(target);
    if (unboxedSourceType == nullptr || unboxedTargetType == nullptr) {
        return;
    }
    relation->IsAssignableTo(unboxedSourceType, unboxedTargetType);
}

void ETSChecker::CheckBoxedSourceTypeAssignable(TypeRelation *relation, Type *source, Type *target)
{
    ES2PANDA_ASSERT(relation != nullptr);

    auto *boxedSourceType = relation->GetChecker()->AsETSChecker()->MaybeBoxInRelation(source);
    if (boxedSourceType == nullptr) {
        return;
    }
    ES2PANDA_ASSERT(target != nullptr);
    relation->IsAssignableTo(boxedSourceType, target);
    if (!relation->IsTrue()) {
        auto unboxedTargetType = MaybeUnboxInRelation(target);
        if (unboxedTargetType == nullptr) {
            return;
        }
        WideningConverter(this, relation, unboxedTargetType, source);
    }
}

void ETSChecker::CheckUnboxedSourceTypeWithWideningAssignable(TypeRelation *relation, Type *source, Type *target)
{
    auto *unboxedSourceType = relation->GetChecker()->AsETSChecker()->MaybeUnboxInRelation(source);
    if (unboxedSourceType == nullptr) {
        return;
    }
    relation->IsAssignableTo(unboxedSourceType, target);
    if (!relation->IsTrue()) {
        relation->GetChecker()->AsETSChecker()->CheckUnboxedTypeWidenable(relation, target, unboxedSourceType);
    }
}

// #22951 requires complete refactoring
bool ETSChecker::IsExtensionETSFunctionType(const checker::Type *type)
{
    if (type == nullptr || (!type->IsETSFunctionType() && !type->IsETSObjectType())) {
        return false;
    }

    if (type->IsETSObjectType()) {
        return type->AsETSObjectType()->HasObjectFlag(checker::ETSObjectFlags::EXTENSION_FUNCTION);
    }

    if (type->IsETSArrowType()) {
        // Lambda-with-receiver stays callable via f(receiver), but never binds as receiver.member().
        return false;
    }

    return type->AsETSFunctionType()->IsExtensionFunctionType();
}

// #22951 requires complete refactoring
bool ETSChecker::IsExtensionAccessorFunctionType(const checker::Type *type)
{
    if (type == nullptr || !type->IsETSFunctionType()) {
        return false;
    }

    if (type->IsETSArrowType()) {
        return type->AsETSFunctionType()->ArrowSignature()->IsExtensionAccessor();
    }

    return type->AsETSFunctionType()->IsExtensionAccessorType();
}

void ETSChecker::CheckExceptionClauseType(const std::vector<checker::ETSObjectType *> &exceptions,
                                          ir::CatchClause *catchClause, checker::Type *clauseType)
{
    for (auto *exception : exceptions) {
        this->Relation()->IsIdenticalTo(clauseType, exception);
        if (this->Relation()->IsTrue()) {
            LogError(diagnostic::EXCEPTION_REDECLARATION, {}, catchClause->Start());
        }
    }
}

static bool CheckAccessModifierForOverloadDeclaration(ETSChecker *const checker,
                                                      const ir::ModifierFlags &overLoadAliasFlags,
                                                      const ir::ModifierFlags &overloadedMethodFlags,
                                                      const lexer::SourcePosition &pos)
{
    auto getAccessModifier = [](const ir::ModifierFlags &flags) {
        if ((flags & ir::ModifierFlags::PRIVATE) != 0) {
            return ir::ModifierFlags::PRIVATE;
        }

        if ((flags & ir::ModifierFlags::PROTECTED) != 0) {
            return ir::ModifierFlags::PROTECTED;
        }

        return ir::ModifierFlags::PUBLIC;
    };
    if (((overLoadAliasFlags ^ overloadedMethodFlags) & (ir::ModifierFlags::STATIC | ir::ModifierFlags::ASYNC)) != 0) {
        checker->LogError(diagnostic::OVERLOAD_SAME_ACCESS_MODIFIERS_STATIC_ASYNC, {}, pos);
        return false;
    }

    if (((overLoadAliasFlags ^ overloadedMethodFlags) & (ir::ModifierFlags::CONSTRUCTOR)) != 0) {
        checker->LogError(diagnostic::OVERLOAD_MUST_BOTH_CONSTRUCT, {}, pos);
        return false;
    }

    if ((overLoadAliasFlags & ir::ModifierFlags::EXPORT) != 0 &&
        (((overLoadAliasFlags ^ overloadedMethodFlags) & (ir::ModifierFlags::EXPORT)) != 0)) {
        checker->LogError(diagnostic::OVERLOAD_MUST_ALSO_BE_EXPORTED, {}, pos);
        return false;
    }
    auto overloadAccess = getAccessModifier(overLoadAliasFlags);
    auto methodAccess = getAccessModifier(overloadedMethodFlags);
    // An explicit overload is public but at least one overloaded method is not public.
    if (overloadAccess == ir::ModifierFlags::PUBLIC && methodAccess != ir::ModifierFlags::PUBLIC) {
        checker->LogError(diagnostic::OVERLOAD_SAME_ACCESS_MODIFIERS, {}, pos);
        return false;
    }

    // An explicit overload is protected but at least one overloaded method is private.
    if (overloadAccess == ir::ModifierFlags::PROTECTED && methodAccess == ir::ModifierFlags::PRIVATE) {
        checker->LogError(diagnostic::OVERLOAD_SAME_ACCESS_MODIFIERS, {}, pos);
        return false;
    }

    return true;
}

static bool CheckOverloadedName(ETSChecker *checker, ir::OverloadDeclaration *node, ir::Expression *overloadedName)
{
    if (overloadedName->Variable()->Declaration() == nullptr) {
        checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, overloadedName->Start());
        overloadedName->SetTsType(checker->GlobalTypeError());
        return false;
    }

    auto *identDeclNode = overloadedName->Variable()->Declaration()->Node();
    if (identDeclNode->IsImportSpecifier()) {
        auto *importedVar = identDeclNode->AsImportSpecifier()->Imported()->Variable();
        if (importedVar == nullptr || importedVar->Declaration() == nullptr) {
            checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, overloadedName->Start());
            overloadedName->SetTsType(checker->GlobalTypeError());
            return false;
        }
        identDeclNode = importedVar->Declaration()->Node();
    }

    if (!identDeclNode->IsMethodDefinition()) {
        checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, overloadedName->Start());
        overloadedName->SetTsType(checker->GlobalTypeError());
        return false;
    }
    // Constructor will lowering to multiple Constructor if have rest parameters or optional parameters.
    // Need to modify RestTupleConstructionPhase.
    if (!identDeclNode->AsMethodDefinition()->Overloads().empty() && !identDeclNode->IsConstructor()) {
        checker->LogError(diagnostic::OVERLOADED_NAME_REFER_TO_OVERLOAD_FUNCTION, {overloadedName->Variable()->Name()},
                          overloadedName->Start());
        overloadedName->SetTsType(checker->GlobalTypeError());
        return false;
    }

    return CheckAccessModifierForOverloadDeclaration(checker, node->Modifiers(), identDeclNode->Modifiers(),
                                                     overloadedName->Start());
}

static bool ResolveFunctionOverloadIdentifier(ETSChecker *checker, ir::OverloadDeclaration *node,
                                              ir::Expression *overloadedName)
{
    auto *ident = overloadedName->AsIdentifier();
    auto *functionScope = node->Parent()->Scope();
    if (ident->Variable() == nullptr) {
        auto *identType = checker->ResolveIdentifier(ident->AsIdentifier());
        if (identType->IsTypeError()) {
            checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, ident->Start());
            ident->SetTsType(checker->GlobalTypeError());
            return false;
        }
    }

    auto *variable = ident->Variable();
    if (variable == nullptr) {
        checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, ident->Start());
        ident->SetTsType(checker->GlobalTypeError());
        return false;
    }

    ident->SetTsType(variable->TsType());
    ident->SetVariable(variable);

    varbinder::Scope *identScope =
        variable->Declaration() != nullptr ? variable->Declaration()->Node()->Parent()->Scope() : nullptr;
    if (functionScope != identScope) {
        checker->LogError(diagnostic::OVERLOADED_FUNCS_MUST_BE_IN_SAME_SCOPE, {}, overloadedName->Start());
    }
    return CheckOverloadedName(checker, node, overloadedName);
}

static std::unordered_set<util::StringView> CollectInstanceOverloadDeclsTransitive(
    ETSObjectType *classType, ir::OverloadDeclaration *currOverloadDecl)
{
    std::unordered_set<util::StringView> transitivePropNames;
    for (auto const t : classType->TransitiveSupertypes()) {
        for (auto const p : t->InstanceDecls()) {
            auto *node = p.second->Declaration()->Node();
            if (!node->IsOverloadDeclaration()) {
                continue;
            }
            auto *superOverloadDecl = node->AsOverloadDeclaration();
            if (!superOverloadDecl->Name().Is(currOverloadDecl->Name().Utf8())) {
                continue;
            }
            for (auto *id : superOverloadDecl->OverloadedList()) {
                transitivePropNames.insert(id->AsIdentifier()->Name());
            }
        }
    }
    return transitivePropNames;
}

void ETSChecker::CheckInheritedExplicitOverloadRedeclarationRequirement(ETSObjectType *objectType)
{
    auto isOverloadDecl = [](const auto prop) {
        auto *decl = prop ? prop->Declaration() : nullptr;
        return decl && decl->Node() && decl->Node()->IsOverloadDeclaration();
    };

    std::unordered_map<util::StringView, std::vector<ETSObjectType *>> inheritedOverloads;

    objectType->EnsureTransitiveSupertypesInitialized();
    for (auto *superType : objectType->TransitiveSupertypes()) {
        for (auto const [propName, prop] : superType->InstanceDecls()) {
            if (isOverloadDecl(prop)) {
                inheritedOverloads[propName].push_back(superType);
            }
        }
    }

    auto const loc = objectType->GetDeclNode() ? objectType->GetDeclNode()->Start() : lexer::SourcePosition {};
    auto const &localDecls = objectType->InstanceDecls();

    for (auto const &entry : inheritedOverloads) {
        auto const &name = entry.first;
        auto const &types = entry.second;

        if (types.size() <= 1) {
            continue;
        }

        if (auto it = localDecls.find(name); it != localDecls.end() && isOverloadDecl(it->second)) {
            continue;
        }

        auto independentCount = std::count_if(types.begin(), types.end(), [&](ETSObjectType *typeA) {
            return !std::any_of(types.begin(), types.end(), [&](ETSObjectType *typeB) {
                return typeA != typeB && Relation()->IsSupertypeOf(typeA, typeB);
            });
        });
        if (independentCount > 1) {
            LogError(diagnostic::NO_EXPLICIT_OVERLOAD_OVERRIDING, {name, objectType->Name()}, loc);
        }
    }
}

static void CheckOverloadDeclInheritance(ETSChecker *checker, ir::OverloadDeclaration *currOverloadDecl,
                                         const std::unordered_set<util::StringView> &currOverloadDeclNames)
{
    ETSObjectType *objType = nullptr;
    if (currOverloadDecl->Parent()->IsClassDefinition()) {
        objType = currOverloadDecl->Parent()->AsClassDefinition()->TsType()->AsETSObjectType();
    } else if (currOverloadDecl->Parent()->Parent()->IsTSInterfaceDeclaration()) {
        objType = currOverloadDecl->Parent()->Parent()->AsTSInterfaceDeclaration()->TsType()->AsETSObjectType();
    } else {
        ES2PANDA_UNREACHABLE();
    }
    auto transitivePropNames = CollectInstanceOverloadDeclsTransitive(objType, currOverloadDecl);
    if (transitivePropNames.empty()) {
        return;
    }
    for (auto tp : transitivePropNames) {
        if (currOverloadDeclNames.find(tp) == currOverloadDeclNames.end()) {
            checker->LogError(diagnostic::OVERLOAD_NAME_NOT_LISTED,
                              {tp, currOverloadDecl->AsClassElement()->Key()->AsIdentifier()->Name()},
                              currOverloadDecl->Start());
        }
    }
}

void ETSChecker::CheckFunctionOverloadDeclaration(ETSChecker *checker, ir::OverloadDeclaration *node) const
{
    for (auto *overloadedName : node->OverloadedList()) {
        if (overloadedName->IsMemberExpression()) {
            overloadedName->Check(checker);
            auto *var = overloadedName->AsMemberExpression()->Property()->Variable();
            overloadedName->SetVariable(var);
            if (var != nullptr) {
                checker->LogError(diagnostic::OVERLOADED_FUNCS_MUST_BE_IN_SAME_SCOPE, {}, overloadedName->Start());
            }
            continue;
        }
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        if (!ResolveFunctionOverloadIdentifier(checker, node, overloadedName)) {
            continue;
        }
    }
}

void ETSChecker::CheckClassMethodOverloadDeclaration(ETSChecker *checker, ir::OverloadDeclaration *node) const
{
    PropertySearchFlags searchFlags =
        PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES |
        PropertySearchFlags::IS_GETTER | PropertySearchFlags::IGNORE_OVERLOAD |
        (node->IsStatic() ? PropertySearchFlags::SEARCH_STATIC_METHOD : PropertySearchFlags::SEARCH_INSTANCE_METHOD);

    std::unordered_set<util::StringView> currOverloadedNames;
    for (auto *overloadedName : node->OverloadedList()) {
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        ir::Identifier *ident = overloadedName->AsIdentifier();

        Type *classType = node->Parent()->AsClassDefinition()->TsType();
        ES2PANDA_ASSERT(classType->IsETSObjectType());

        auto *variable =
            checker->ResolveOverloadReference(ident->AsIdentifier(), classType->AsETSObjectType(), searchFlags);

        if (variable == nullptr &&
            checker->ResolveOverloadReference(ident->AsIdentifier(), classType->AsETSObjectType(),
                                              searchFlags | PropertySearchFlags::SEARCH_METHOD) != nullptr) {
            checker->LogError(diagnostic::OVERLOAD_SAME_ACCESS_MODIFIERS_STATIC_ASYNC, {}, ident->Start());
            continue;
        }
        if (variable == nullptr) {
            checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, ident->Start());
            ident->SetTsType(checker->GlobalTypeError());
            continue;
        }

        ident->SetTsType(variable->TsType());
        ident->SetVariable(variable);

        if (!CheckOverloadedName(checker, node, overloadedName)) {
            continue;
        }
        currOverloadedNames.insert(overloadedName->AsIdentifier()->Name());
    }
    CheckOverloadDeclInheritance(checker, node, currOverloadedNames);
}

void ETSChecker::CheckInterfaceMethodOverloadDeclaration(ETSChecker *checker, ir::OverloadDeclaration *node) const
{
    PropertySearchFlags searchFlags =
        PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES |
        PropertySearchFlags::IS_GETTER | PropertySearchFlags::IGNORE_OVERLOAD |
        (node->IsStatic() ? PropertySearchFlags::SEARCH_STATIC_METHOD : PropertySearchFlags::SEARCH_INSTANCE_METHOD);

    std::unordered_set<util::StringView> currOverloadedNames;
    for (auto *overloadedName : node->OverloadedList()) {
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        ir::Identifier *ident = overloadedName->AsIdentifier();

        Type *interfaceType = node->Parent()->Parent()->AsTSInterfaceDeclaration()->TsType();
        ES2PANDA_ASSERT(interfaceType->IsETSObjectType());
        auto *variable =
            checker->ResolveOverloadReference(ident->AsIdentifier(), interfaceType->AsETSObjectType(), searchFlags);

        if (variable == nullptr &&
            checker->ResolveOverloadReference(ident->AsIdentifier(), interfaceType->AsETSObjectType(),
                                              searchFlags | PropertySearchFlags::SEARCH_METHOD) != nullptr) {
            checker->LogError(diagnostic::OVERLOAD_SAME_ACCESS_MODIFIERS_STATIC_ASYNC, {}, ident->Start());
            continue;
        }
        if (variable == nullptr) {
            checker->LogError(diagnostic::OVERLOADED_NAME_MUST_FUNCTION, {}, ident->Start());
            ident->SetTsType(checker->GlobalTypeError());
            continue;
        }

        ident->SetTsType(variable->TsType());
        ident->SetVariable(variable);

        if (!CheckOverloadedName(checker, node, overloadedName)) {
            continue;
        }
        currOverloadedNames.insert(overloadedName->AsIdentifier()->Name());
    }
    CheckOverloadDeclInheritance(checker, node, currOverloadedNames);
}

void ETSChecker::CheckConstructorOverloadDeclaration(ETSChecker *checker, ir::OverloadDeclaration *node) const
{
    for (auto *overloadedName : node->OverloadedList()) {
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        ir::Identifier *ident = overloadedName->AsIdentifier();

        // SUPPRESS_CSA_NEXTLINE(alpha.core.AllocatorETSCheckerHint)
        Type *identType = checker->ResolveIdentifier(ident->AsIdentifier());
        ident->SetTsType(identType);
        if (identType->IsTypeError()) {
            continue;
        }

        if (!CheckOverloadedName(checker, node, overloadedName)) {
            continue;
        }
    }
}

}  // namespace ark::es2panda::checker
