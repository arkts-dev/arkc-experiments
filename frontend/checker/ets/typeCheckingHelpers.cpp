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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/checkerContext.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/scopeContext.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/nonNullishType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/astNodeHelpers.h"
#include "ir/base/catchClause.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/overloadDeclaration.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/destructuring.h"
#include "ir/ets/functionType.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/tryStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsQualifiedName.h"
#include "ir/ts/tsTypeAliasDeclaration.h"
#include "ir/ts/tsTypeParameter.h"
#include "ir/ts/tsTypeParameterDeclaration.h"
#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/typeNode.h"
#include "parser/program/program.h"
#include "util/es2pandaMacros.h"
#include "util/helpers.h"
#include "varbinder/binder.h"
#include "varbinder/declaration.h"

namespace ark::es2panda::checker {

static  // Check type alias for recursive cases
    bool
    IsAllowedTypeAliasRecursion(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases);
static bool CheckTypeReferencePartRecursion(ir::TypeReferencePart *part,
                                            std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases);

static void ValidateThisUsage(Checker *checker, const ir::TypeNode *returnTypeAnnotation);
static bool CheckAmbientAnnotationFieldInitializerValue(Checker *checker, ir::Expression *init,
                                                        ir::Expression *expected);
static void CheckAnnotationRetention(Checker *checker, ir::AnnotationUsage *anno);
static void CheckAnnotationTarget(Checker *checker, ir::AnnotationUsage *anno);

void Checker::CheckTruthinessOfType(ir::Expression *expr)
{
    auto const testType = Analyzer().CheckNode(expr);
    ES2PANDA_ASSERT(testType != nullptr);
    // For T_S compatibility
    if (testType->IsEnumType()) {
        expr->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    }
}

bool Checker::CheckNonNullish(ir::Expression const *expr)
{
    if (!expr->TsType()->PossiblyNullish()) {
        return true;
    }

    LogError(diagnostic::POSSIBLY_NULLISH, {}, expr->Start());
    return false;
}

Type *Checker::GetNonNullishType(Type *type)
{
    if (type->DefinitelyNotNullish()) {
        return type;
    }
    if (type->IsAnyType()) {
        return Allocator()->New<NonNullishType>(Types(), type);
    }
    if (type->IsTypeParameter()) {
        return Allocator()->New<NonNullishType>(Types(), type->AsTypeParameter());
    }
    if (type->IsNullType() || type->IsUndefinedType()) {
        return GetGlobalTypesHolder()->GlobalNeverType();
    }

    std::vector<Type *> copied;
    for (auto const &t : type->AsUnionType()->ConstituentTypes()) {
        if (t->IsNullType() || t->IsUndefinedType()) {
            continue;
        }
        copied.push_back(GetNonNullishType(t));
    }
    return copied.empty() ? GetGlobalTypesHolder()->GlobalNeverType()
                          : checker::CreateUnionType(this, std::move(copied));
}

Type *Checker::RemoveNullType(Type *const type)
{
    if (type->IsAnyType() || type->DefinitelyNotNullish() || type->IsUndefinedType()) {
        return type;
    }

    if (type->IsTypeParameter()) {
        // Strict equality produces incorrect NonNullish types #21526
        return type;
    }

    if (type->IsNullType()) {
        return GetGlobalTypesHolder()->GlobalNeverType();
    }

    ES2PANDA_ASSERT(type->IsUnionType());
    std::vector<Type *> copiedTypes;

    for (auto *constituentType : type->AsUnionType()->ConstituentTypes()) {
        if (!constituentType->IsNullType()) {
            copiedTypes.push_back(RemoveNullType(constituentType));
        }
    }

    return copiedTypes.empty() ? GetGlobalTypesHolder()->GlobalNeverType()
                               : checker::CreateUnionType(this, std::move(copiedTypes));
}

Type *Checker::RemoveUndefinedType(Type *const type)
{
    if (type->IsAnyType() || type->DefinitelyNotNullish() || type->IsNullType()) {
        return type;
    }

    if (type->IsTypeParameter()) {
        // Strict equality produces incorrect NonNullish types #21526
        return type;
    }

    if (type->IsUndefinedType()) {
        return GetGlobalTypesHolder()->GlobalNeverType();
    }

    ES2PANDA_ASSERT(type->IsUnionType());
    std::vector<Type *> copiedTypes;

    for (auto *constituentType : type->AsUnionType()->ConstituentTypes()) {
        if (!constituentType->IsUndefinedType()) {
            copiedTypes.push_back(RemoveUndefinedType(constituentType));
        }
    }

    return copiedTypes.empty() ? GetGlobalTypesHolder()->GlobalNeverType()
                               : checker::CreateUnionType(this, std::move(copiedTypes));
}

std::pair<Type *, Type *> Checker::RemoveNullishTypes(Type *type)
{
    if (type->DefinitelyNotNullish()) {
        return {GetGlobalTypesHolder()->GlobalNeverType(), type};
    }

    if (type->IsAnyType()) {
        return {type, type};
    }

    if (type->IsTypeParameter()) {
        return {GetGlobalTypesHolder()->GlobalUnionUndefinedNull(),
                Allocator()->New<NonNullishType>(Types(), type->AsTypeParameter())};
    }

    if (type->IsUndefinedType() || type->IsNullType()) {
        return {type, GetGlobalTypesHolder()->GlobalNeverType()};
    }

    ES2PANDA_ASSERT(type->IsUnionType());
    std::vector<Type *> nullishTypes;
    std::vector<Type *> notNullishTypes;

    for (auto *constituentType : type->AsUnionType()->ConstituentTypes()) {
        if (constituentType->IsUndefinedType() || constituentType->IsNullType()) {
            nullishTypes.push_back(constituentType);
        } else {
            notNullishTypes.push_back(
                !constituentType->IsTypeParameter()
                    ? constituentType
                    : Allocator()->New<NonNullishType>(Types(), constituentType->AsTypeParameter()));
        }
    }

    Type *nullishType = nullishTypes.empty() ? GetGlobalTypesHolder()->GlobalNeverType()
                                             : checker::CreateUnionType(this, std::move(nullishTypes));
    Type *notNullishType = notNullishTypes.empty() ? GetGlobalTypesHolder()->GlobalNeverType()
                                                   : checker::CreateUnionType(this, std::move(notNullishTypes));
    return {nullishType, notNullishType};
}

// NOTE(vpukhov): can be implemented with relation if etscompiler will support it
template <typename Pred, typename Trv>
static bool MatchConstituentOrConstraint(const Type *type, Pred const &pred, Trv const &trv)
{
    // A bound under construction has not excluded any possibility. Do not
    // fabricate Any on the logical parameter or dereference an absent bound.
    if (type == nullptr)
        return true;
    auto const traverse = [&pred, &trv](const Type *ttype) { return MatchConstituentOrConstraint(ttype, pred, trv); };
    if (pred(type)) {
        return true;
    }
    if (!trv(type)) {
        return false;
    }
    if (type->IsUnionType()) {
        for (auto const &ctype : type->AsUnionType()->ConstituentTypes()) {
            if (traverse(ctype)) {
                return true;
            }
        }
        return false;
    }
    if (type->IsTypeParameter()) {
        return traverse(type->AsTypeParameter()->GetConstraintType());
    }
    if (type->IsNonNullishType()) {
        return traverse(type->AsNonNullishType()->GetConstraintOrUnderlying());
    }
    return false;
}

template <typename Pred>
static bool MatchConstituentOrConstraint(const Type *type, Pred const &pred)
{
    return MatchConstituentOrConstraint(type, pred, []([[maybe_unused]] const Type *t) { return true; });
}

bool Type::PossiblyNull() const
{
    return MatchConstituentOrConstraint(
        this, [](const Type *t) { return t->IsAnyType() || t->IsNullType(); },
        [](const Type *t) { return !t->IsNonNullishType(); });
}

bool Type::PossiblyUndefined() const
{
    return MatchConstituentOrConstraint(
        this, [](const Type *t) { return t->IsAnyType() || t->IsUndefinedType(); },
        [](const Type *t) { return !t->IsNonNullishType(); });
}

bool Type::PossiblyNullish() const
{
    return MatchConstituentOrConstraint(
        this, [](const Type *t) { return t->IsAnyType() || t->IsNullType() || t->IsUndefinedType(); },
        [](const Type *t) { return !t->IsNonNullishType(); });
}

bool Type::DefinitelyNullish() const
{
    return !MatchConstituentOrConstraint(
        this, [](const Type *t) { return !(t->IsUnionType() || t->IsNullType() || t->IsUndefinedType()); },
        [](const Type *t) { return !t->IsNonNullishType(); });
}

bool Type::DefinitelyNotNullish() const
{
    return !PossiblyNullish();
}

bool Type::PossiblyString() const
{
    return MatchConstituentOrConstraint(this, [](const Type *t) {
        return t->IsAnyType() || t->IsStringType() || (t->IsObjectType() && t->AsObjectType()->IsGlobalObjectType());
    });
}

static bool IsValueTypedObjectType(ObjectType const *t)
{
    ObjectFlags flags = ObjectFlags::FUNCTIONAL_REFERENCE | ObjectFlags::VALUE_TYPED | ObjectFlags::ENUM_OBJECT |
                        ObjectFlags::FUNCTIONAL;
    return t->IsGlobalObjectType() || t->HasObjectFlag(flags);
}

bool Type::PossiblyValueTyped() const
{
    return MatchConstituentOrConstraint(this, [](const Type *t) { return t->IsNullType() || t->IsUndefinedType(); }) ||
           PossiblyValueTypedExceptNullish();
}

bool Type::PossiblyValueTypedExceptNullish() const
{
    return MatchConstituentOrConstraint(this, [](const Type *t) {
        return t->IsAnyType() || t->IsArrowType() ||
               (t->IsObjectType() && IsValueTypedObjectType(t->AsObjectType()));
    });
}

[[maybe_unused]] static bool IsSaneReferenceType(Type const *type)
{
    static constexpr TypeFlag SANE_REFERENCE_TYPE =
        TypeFlag::TYPE_ERROR | TypeFlag::NULL_TYPE | TypeFlag::UNDEFINED | TypeFlag::OBJECT | TypeFlag::TYPE_PARAMETER |
        TypeFlag::NONNULLISH | TypeFlag::ANY | TypeFlag::NEVER | TypeFlag::UNION | TypeFlag::ARRAY | TypeFlag::ARROW |
        TypeFlag::TUPLE | TypeFlag::ENUM | TypeFlag::READONLY_TYPE | TypeFlag::AWAITED | TypeFlag::RETURN_TYPE_UTILITY |
        TypeFlag::WILDCARD;

    // Issues
    if (type->IsTypeAliasType()) {  // NOTE(vpukhov): #20561
        return true;
    }
    return type->HasTypeFlag(SANE_REFERENCE_TYPE);
}

bool Type::IsPrimitiveType() const
{
    static constexpr TypeFlag PRIMITIVE = TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN | TypeFlag::VOID;

    // Do not modify
    ES2PANDA_ASSERT(!HasTypeFlag(PRIMITIVE) == IsSaneReferenceType(this));
    return HasTypeFlag(PRIMITIVE);
}

bool Type::IsReferenceType() const
{
    // Do not modify
    return !IsPrimitiveType();
}

bool Type::IsUnboxableObject() const
{
    return (IsObjectType() && AsObjectType()->HasObjectFlag(ObjectFlags::UNBOXABLE_TYPE)) || IsUndefinedType();
}

Type *Checker::WidenStringLiterals(Type *type)
{
    ES2PANDA_ASSERT(type != nullptr);
    if (type->IsStringLiteralType()) {
        ES2PANDA_ASSERT(type->IsStringType());
        return GlobalBuiltinStringType();
    }
    if (!type->IsUnionType()) {
        return type;
    }
    std::vector<Type *> widened;
    bool changed = false;
    for (auto *part : type->AsUnionType()->ConstituentTypes()) {
        auto *result = WidenStringLiterals(part);
        widened.push_back(result);
        changed |= result != part;
    }
    return changed ? checker::CreateUnionType(this, std::move(widened)) : type;
}

static Type *GetAccessorPropertyType(Checker *checker, varbinder::Variable const *var)
{
    auto *method = var->TsType()->AsMethodType();
    if (HasOrdinaryAccessor(method, AccessorKind::GETTER)) {
        auto *getter = ResolveOrdinaryGetter(checker, method,
                                             var->Declaration() != nullptr && var->Declaration()->Node() != nullptr
                                                 ? var->Declaration()->Node()->Start()
                                                 : checker->Binder()->Program()->Ast()->Start());
        return getter != nullptr ? getter->ReturnType() : checker->GlobalTypeError();
    }
    // A declaration-only query has no assigned expression with which to choose
    // an overload. Its write domain is the union of its setter parameter types;
    // actual writes select and record their own operation independently.
    std::vector<Type *> inputs;
    for (auto *signature : method->CallSignatures()) {
        if (signature->HasSignatureFlag(SignatureFlags::SETTER) && !signature->IsExtensionAccessor() &&
            signature->Params().size() == 1U && signature->RestVar() == nullptr) {
            inputs.push_back(signature->Params()[0]->TsType());
        }
    }
    return inputs.empty() ? checker->GlobalTypeError() : checker::CreateUnionType(checker, std::move(inputs));
}

Type *Checker::CreateSyntheticTypeFromOverload(varbinder::Variable *const var)
{
    auto *overloadDeclaration = var->Declaration()->Node()->AsOverloadDeclaration();
    std::vector<Signature const *> signatures;
    for (auto *overloadFunction : overloadDeclaration->OverloadedList()) {
        Type *functionType = Analyzer().CheckNode(overloadFunction);
        if (functionType->IsTypeError()) {
            overloadDeclaration->SetTsType(GetGlobalTypesHolder()->GlobalTypeError());
            return GetGlobalTypesHolder()->GlobalTypeError();
        }
        ES2PANDA_ASSERT(functionType->IsMethodType());
        for (auto *signature : functionType->AsMethodType()->CallSignatures()) {
            if (std::find(signatures.begin(), signatures.end(), signature) != signatures.end()) {
                continue;
            }
            signatures.emplace_back(signature);
        }
    }

    auto *syntheticFunctionType = Allocator()->New<MethodType>(
        Types(), overloadDeclaration->Id()->Name(),
        ArenaVector<Signature const *>(signatures.begin(), signatures.end(), Allocator()->Adapter()));

    syntheticFunctionType->SetVariable(var);
    var->SetTsType(syntheticFunctionType);
    overloadDeclaration->SetTsType(syntheticFunctionType);
    return syntheticFunctionType;
}

static SavedCheckerContext CreateSavedCheckerContext(Checker *checker, varbinder::Variable *const var)
{
    // Before computing the given variables type, we have to make a new checker context frame so that the checking is
    // done in the proper context, and have to enter the scope where the given variable is declared, so reference
    // resolution works properly
    auto constexpr STATUS = CheckerStatus::NO_OPTS;
    for (auto *iter = var->Declaration()->Node()->Parent(); iter != nullptr; iter = iter->Parent()) {
        if (iter->IsMethodDefinition()) {
            auto *methodDef = iter->AsMethodDefinition();
            ES2PANDA_ASSERT_POS(methodDef->TsType(), checker->GetPositionForDiagnostic());
            auto *func = methodDef->Function();
            ES2PANDA_ASSERT_POS(func != nullptr, checker->GetPositionForDiagnostic());
            return SavedCheckerContext(checker, STATUS, nullptr, func->Signature());
        }
        if (iter->IsClassDefinition()) {
            auto *classDef = iter->AsClassDefinition();
            Type *containingClass {};
            if (classDef->TsType() == nullptr) {
                containingClass = checker->BuildBasicClassProperties(classDef);
                checker::ResolveMembers(checker, containingClass->AsObjectType());
            } else {
                containingClass = classDef->TsType()->AsObjectType();
            }
            ES2PANDA_ASSERT_POS(classDef->TsType(), checker->GetPositionForDiagnostic());
            if (!containingClass->IsTypeError()) {
                return SavedCheckerContext(checker, STATUS, containingClass->AsObjectType());
            }
        }
    }
    return SavedCheckerContext(checker, STATUS);
}

static Type *GetTypeFromVarLikeVariableDeclaration(Checker *checker, varbinder::Variable *const var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto *declNode = var->Declaration()->Node();
    if (declNode->IsIdentifier()) {
        declNode = declNode->Parent();
    } else if (declNode->IsDestructuring()) {
        for (auto *const element : declNode->AsDestructuring()->Elements()) {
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
    if (declNode->IsClassProperty() && declNode->AsClassProperty()->TypeAnnotation() != nullptr) {
        auto *field = declNode->AsClassProperty();
        var->SetTsType(TypeResolver(checker).Resolve(field->TypeAnnotation()));
        return checker->FixOptionalVariableType(var, field->Modifiers());
    }
    return var->SetTsType(checker->Analyzer().CheckNode(declNode));
}

static Type *GetTypeFromVariableDeclaration(Checker *checker, varbinder::Variable *const var)
{
    Type *variableType = nullptr;

    switch (var->Declaration()->Type()) {
        case varbinder::DeclType::CLASS: {
            auto *classDef = var->Declaration()->Node()->AsClassDefinition();
            checker->BuildBasicClassProperties(classDef);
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
            variableType = GetTypeFromVarLikeVariableDeclaration(checker, var);
            break;
        }

        case varbinder::DeclType::FUNC: {
            auto *node = var->Declaration()->Node();
            variableType = node->IsMethodDefinition()
                               ? node->AsMethodDefinition()->SetTsType(
                                     checker::BuildMethodSignature(checker, node->AsMethodDefinition()))
                               : checker->Analyzer().CheckNode(node);
            break;
        }
        case varbinder::DeclType::IMPORT:
            variableType = checker->Analyzer().CheckNode(var->Declaration()->Node());
            break;

        case varbinder::DeclType::TYPE_ALIAS:
            variableType = checker->GetTypeFromTypeAliasReference(var);
            break;

        case varbinder::DeclType::INTERFACE:
            variableType =
                checker->BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
            break;

        case varbinder::DeclType::ANNOTATIONUSAGE:
            [[fallthrough]];
        case varbinder::DeclType::ANNOTATIONDECL:
            break;

        default:
            ES2PANDA_ASSERT_POS(checker->IsAnyError(), checker->GetPositionForDiagnostic());
            break;
    }

    return variableType != nullptr ? variableType : checker->GlobalTypeError();
}

Type *Checker::GetTypeOfVariable(varbinder::Variable *const var)
{
    if (IsVariableExtensionAccessor(var)) {
        return var->TsType();
    }

    if (IsVariableGetterSetter(var)) {
        return GetAccessorPropertyType(this, var);
    }

    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    checker::SavedCheckerContext savedContext = CreateSavedCheckerContext(this, var);
    checker::ScopeContext scopeCtx(this, var->GetScope());

    return GetTypeFromVariableDeclaration(this, var);
}

// Determine if unchecked cast is needed and yield guaranteed source type
Type *Checker::GuaranteedTypeForUncheckedCast(Type *base, Type *substituted)
{
    // Apparent type acts as effective representation for type.
    //  For T extends SomeClass|undefined
    //  Apparent(Int|T|null) is Int|SomeClass|undefined|null

    auto *appBase = GetApparentType(base);

    auto *appSubst = GetApparentType(substituted);
    // Base is supertype of Substituted AND Substituted is supertype of Base
    return Relation()->IsIdenticalTo(appSubst, appBase) ? nullptr : appBase;
}

// Determine if substituted property access requires cast from erased type
Type *Checker::GuaranteedTypeForUncheckedPropertyAccess(varbinder::Variable *const prop)
{
    if (IsVariableStatic(prop)) {
        return nullptr;
    }

    if (prop->TsType() != nullptr && prop->TsType()->IsTypeError()) {
        return nullptr;
    }

    ES2PANDA_ASSERT(!IsVariableGetterSetter(prop));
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
Type *Checker::GuaranteedTypeForUncheckedCallReturn(Signature const *sig)
{
    ES2PANDA_ASSERT(sig != nullptr);
    ES2PANDA_ASSERT(sig->HasFunction());
    ES2PANDA_ASSERT(sig);
    auto *const baseSig = sig->Function()->Signature();
    if (baseSig == nullptr || baseSig == sig) {
        return nullptr;
    }

    // An unchecked guard narrows a returned reference. Primitive and void slots
    // require representation adaptation by lowering, never a reference guard.
    // Specializations may retain their boxed source spelling after lowering has
    // replaced the declaration's immutable signature with a primitive prototype.
    auto const &slot = RuntimeTypeQuery(Types()).Get(baseSig->ReturnType(), RuntimeTypeUse::RETURN);
    if (slot.kind == RuntimeType::Kind::PRIMITIVE || slot.kind == RuntimeType::Kind::NEVER) {
        return nullptr;
    }
    // Receiver binding can refine the source result without changing the
    // declaration return slot. Guard from that slot, as for generic substitution.
    return GuaranteedTypeForUncheckedCast(baseSig->ReturnType(), sig->ReturnType());
}

Type *Checker::GuaranteedTypeForUnionFieldAccess(ir::MemberExpression *memberExpression, UnionType *etsUnionType)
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
        if (!type->IsObjectType()) {
            return nullptr;
        }
        auto *fieldVar = type->AsObjectType()->GetProperty(this, propertyName, searchFlags);
        if (fieldVar == nullptr) {
            return nullptr;
        }

        Type *fieldType;
        if (IsVariableGetterSetter(fieldVar)) {
            auto *getter = ResolveOrdinaryGetter(this, fieldVar->TsType()->AsMethodType(),
                                                   memberExpression->Start());
            fieldType = getter != nullptr ? GuaranteedTypeForUncheckedCallReturn(getter) : nullptr;
        } else {
            fieldType = GuaranteedTypeForUncheckedPropertyAccess(fieldVar);
        }
        if (fieldType != nullptr) {
            apparentTypes.push_back(fieldType);
        }
    }
    return checker::CreateUnionType(this, std::move(apparentTypes));
}

static bool CheckTypeParamsRecursion(ir::TSTypeParameterInstantiation *typeParams,
                                     std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    bool allowed = true;
    for (auto *typeParam : typeParams->Params()) {
        if (typeParam->IsTypeReference()) {
            allowed &= CheckTypeReferencePartRecursion(typeParam->AsTypeReference()->Part(), typeAliases);
        }
    }
    return allowed;
}

static bool CheckTypeReferencePartRecursion(ir::TypeReferencePart *part,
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

static bool CheckTypeNodeRecursion(const ir::TypeNode *typeNode,
                                   std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    if (typeNode->IsTypeReference()) {
        return CheckTypeReferencePartRecursion(const_cast<ir::TypeNode *>(typeNode)->AsTypeReference()->Part(),
                                               typeAliases);
    }

    bool result = true;

    if (typeNode->IsUnionType()) {
        for (auto &type : const_cast<ir::TypeNode *>(typeNode)->AsUnionType()->Types()) {
            result &= CheckTypeNodeRecursion(type, typeAliases);
        }
    }

    if (result && typeNode->IsTuple()) {
        for (auto &type : const_cast<ir::TypeNode *>(typeNode)->AsTuple()->GetTupleTypeAnnotationsList()) {
            result &= CheckTypeNodeRecursion(type, typeAliases);
        }
    }

    if (!result || !typeNode->IsFunctionType()) {
        return result;
    }
    auto *funcType = const_cast<ir::TypeNode *>(typeNode)->AsFunctionType();
    auto *returnType = funcType->ReturnType();
    if (returnType != nullptr) {
        result &= CheckTypeNodeRecursion(returnType, typeAliases);
    }
    if (result) {
        for (auto *param : funcType->Params()) {
            if (!param->IsParameterExpression()) {
                continue;
            }
            auto *typeAnno = param->AsParameterExpression()->TypeAnnotation();
            if (typeAnno == nullptr) {
                continue;
            }
            result &= CheckTypeNodeRecursion(typeAnno, typeAliases);
        }
    }
    return result;
}

static bool IsAllowedTypeAliasRecursion(const ir::TSTypeAliasDeclaration *typeAliasNode,
                                        std::unordered_set<const ir::TSTypeAliasDeclaration *> &typeAliases)
{
    RecursionPreserver<const ir::TSTypeAliasDeclaration> recursionPreserver(typeAliases, typeAliasNode);

    if (*recursionPreserver) {
        return false;
    }

    return CheckTypeNodeRecursion(typeAliasNode->TypeAnnotation(), typeAliases);
}

Type *Checker::GetTypeFromTypeAliasReference(varbinder::Variable *var)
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
        typeAliasType->AsTypeAliasType()->MarkRecursive();
        return var->SetTsType(typeAliasType);
    }

    // GENERIC ALIASES MUST BE WELL-FORMED AT THEIR DECLARATION.
    //
    // For class Bounded<T extends String>, type Alias<T> = Bounded<T> is
    // invalid even if every current use supplies String. The alias promises to
    // accept every T admitted by its own declaration, so it must say
    // type Alias<T extends String> = Bounded<T>. Bounds are universal facts,
    // not requirements to discover by expanding each concrete use of an alias.
    // This also applies to dependent bounds, recursive aliases and unused aliases.
    //
    // The old implementation permanently marked alias parameters as being under
    // inference, accepting unproved subtype claims, and cloned/rechecked an alias
    // AST at use sites. Besides bypassing declaration errors, that made cached
    // relation results depend on construction and use order. An ordinary alias
    // parameter now has only its declared bound; never make TypeRelation optimistic
    // to recover that behavior. Actual call-local inference is instead owned by
    // ArgumentInferenceScope, which replays its checks after substitution.
    //
    // Recursive references are incomplete while resolving this target. Hold
    // constructor-bound checks until the target, its parameter bounds and pending
    // instances are published, then prove them normally. This barrier postpones
    // checking construction, not the declaration well-formedness requirement.
    ConstraintCheckScope constraintChecks(this);
    typeAliasType = CreateTypeAliasType(aliasTypeNode->Id()->Name(), aliasTypeNode);
    tse.SetElementType(typeAliasType);
    if (aliasTypeNode->TypeParams() != nullptr) {
        auto [typeParamTypes, ok] = CreateUnconstrainedTypeParameters(aliasTypeNode->TypeParams());
        ES2PANDA_ASSERT(typeAliasType != nullptr);
        typeAliasType->AsTypeAliasType()->SetTypeArguments(std::move(typeParamTypes));
        tse.SetElementType(typeAliasType);
        if (ok) {
            ok = ValidateTypeParameterConstraints(aliasTypeNode->TypeParams());
        }
        if (ok) {
            AssignTypeParameterConstraints(aliasTypeNode->TypeParams());
        }
    }

    Analyzer().CheckNode(aliasTypeNode);
    Type *targetType = checker::TypeResolver(this).Resolve(aliasTypeNode->TypeAnnotation());
    typeAliasType->AsTypeAliasType()->SetTargetType(targetType);
    CompleteAliasTargets(this, typeAliasType->AsTypeAliasType());
    constraintChecks.TryCheckConstraints();

    return var->SetTsType(targetType);
}

Type *Checker::GetTypeFromInterfaceReference(varbinder::Variable *var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    CheckerStatus status = CheckerStatus::IN_STATIC_CONTEXT;
    status &= Analyzer().State().Status();
    Analyzer().State().Status() &= ~CheckerStatus::IN_STATIC_CONTEXT;

    auto *interfaceType = BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
    var->SetTsType(interfaceType);

    Analyzer().State().Status() |= status;
    return interfaceType;
}

Type *Checker::GetTypeFromClassReference(varbinder::Variable *var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto classDef = var->Declaration()->Node()->AsClassDefinition();

    CheckerStatus status = CheckerStatus::IN_STATIC_CONTEXT;
    status &= Analyzer().State().Status();
    Analyzer().State().Status() &= ~CheckerStatus::IN_STATIC_CONTEXT;

    auto *classType = BuildBasicClassProperties(classDef);
    var->SetTsType(classType);
    Analyzer().State().Status() |= status;
    return classType;
}

Type *Checker::GetTypeFromTypeParameterReference(varbinder::LocalVariable *var, const lexer::SourcePosition &pos)
{
    ES2PANDA_ASSERT(var->Declaration()->Node()->IsTSTypeParameter());
    if ((var->Declaration()->Node()->AsTSTypeParameter()->Parent()->Parent()->IsClassDefinition() ||
         var->Declaration()->Node()->AsTSTypeParameter()->Parent()->Parent()->IsTSInterfaceDeclaration()) &&
        Analyzer().HasStatus(CheckerStatus::IN_STATIC_CONTEXT)) {
        LogError(diagnostic::STATIC_REF_TO_NONSTATIC, {var->Name()}, pos);
        return GlobalTypeError();
    }

    return var->TsType();
}

Type *Checker::GetNormalizedType(Type *tsType)
{
    return tsType != nullptr && tsType->IsUnionType() ? tsType->AsUnionType()->NormalizedType() : tsType;
}

static bool CheckAmbientAnnotationFieldInitializer(Checker *checker, ir::Expression *init, ir::Expression *expected)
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
            if (CheckAmbientAnnotationFieldInitializerValue(checker, init, expected)) {
                break;
            }
            checker->LogError(diagnostic::AMBIENT_ANNOT_FIELD_INIT_MISMATCH, {}, init->Start());
            return false;
        }
        default:
            ES2PANDA_UNREACHABLE_POS(checker->GetPositionForDiagnostic());
    }

    return true;
}

static bool IsValidateUnaryExpression(lexer::TokenType operatorType)
{
    return operatorType == lexer::TokenType::PUNCTUATOR_PLUS || operatorType == lexer::TokenType::PUNCTUATOR_MINUS;
}

static bool CheckAmbientAnnotationFieldInitializerValue(Checker *checker, ir::Expression *init,
                                                        ir::Expression *expected)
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
                if (!CheckAmbientAnnotationFieldInitializer(checker, elements[i], expectedElements[i])) {
                    return false;
                }
            }
            return true;
        }
        case ir::AstNodeType::MEMBER_EXPRESSION: {
            if (!checker->Relation()->IsIdenticalTo(init->TsType(), expected->TsType())) {
                return false;
            }
            auto elem = init->AsMemberExpression()->Property()->AsIdentifier()->Name();
            auto expectedElem = expected->AsMemberExpression()->Property()->AsIdentifier()->Name();
            return elem == expectedElem;
        }
        case ir::AstNodeType::UNARY_EXPRESSION: {
            if (!IsValidateUnaryExpression(init->AsUnaryExpression()->OperatorType()) ||
                !IsValidateUnaryExpression(expected->AsUnaryExpression()->OperatorType())) {
                checker->LogError(diagnostic::ILLEGAL_UNARY_OP, {}, init->Start());
                return false;
            }
            if (init->AsUnaryExpression()->OperatorType() != expected->AsUnaryExpression()->OperatorType()) {
                return false;
            }
            return CheckAmbientAnnotationFieldInitializer(checker, init->AsUnaryExpression()->Argument(),
                                                          expected->AsUnaryExpression()->Argument());
        }
        default:
            ES2PANDA_UNREACHABLE_POS(checker->GetPositionForDiagnostic());
    }
}

void Checker::CheckAmbientAnnotation(ir::AnnotationDeclaration *annoImpl, ir::AnnotationDeclaration *annoDecl)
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
        Analyzer().CheckNode(fieldDecl);
        if (!Relation()->IsIdenticalTo(field->TsType(), fieldDecl->TsType())) {
            LogError(diagnostic::AMBIENT_ANNOT_FIELD_TYPE_MISMATCH, {fieldName, annoDecl->GetBaseName()->Name()},
                     field->TypeAnnotation()->Start());
        }

        bool hasValueMismatch = (field->Value() == nullptr) != (fieldDecl->Value() == nullptr);
        bool initializerInvalid = field->Value() != nullptr && fieldDecl->Value() != nullptr &&
                                  !CheckAmbientAnnotationFieldInitializer(this, field->Value(), fieldDecl->Value());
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

void Checker::CheckFunctionSignatureAnnotations(const ArenaVector<ir::Expression *> &params,
                                                ir::TSTypeParameterDeclaration *typeParams,
                                                ir::TypeNode *returnTypeAnnotation)
{
    for (auto *param : params) {
        if (param->IsParameterExpression()) {
            CheckAnnotations(param->AsParameterExpression());
            if (param->AsParameterExpression()->TypeAnnotation() != nullptr) {
                CheckAnnotations(param->AsParameterExpression()->TypeAnnotation());
            }
        }
    }

    if (typeParams != nullptr) {
        for (auto *typeParam : typeParams->Params()) {
            CheckAnnotations(typeParam);
        }
    }

    if (returnTypeAnnotation != nullptr) {
        ValidateThisUsage(this, returnTypeAnnotation);
        CheckAnnotations(returnTypeAnnotation);
    }
}

static bool CheckAndLogInvalidThisUsage(Checker *checker, const ir::TypeNode *type,
                                        const diagnostic::DiagnosticKind &diagnostic)
{
    if (type->IsTSThisType()) {
        checker->LogError(diagnostic, {}, type->Start());
        return true;
    }
    return false;
}

bool Checker::IsFixedArray(ir::TypeReferencePart *part)
{
    return part->Name()->IsIdentifier() &&
           part->Name()->AsIdentifier()->Name().Mutf8() == compiler::Signatures::FIXED_ARRAY_TYPE_NAME;
}

bool Checker::IsValueArray(ir::TypeReferencePart *part)
{
    return part->Name()->IsIdentifier() &&
           part->Name()->AsIdentifier()->Name().Mutf8() == compiler::Signatures::VALUE_ARRAY_TYPE_NAME;
}

static void ValidateThisUsage(Checker *checker, const ir::TypeNode *returnTypeAnnotation)
{
    if (returnTypeAnnotation->IsUnionType()) {
        auto types = returnTypeAnnotation->AsUnionType()->Types();
        for (auto type : types) {
            if (CheckAndLogInvalidThisUsage(checker, type, diagnostic::NOT_ALLOWED_THIS_IN_UNION_TYPE)) {
                return;
            }
            ValidateThisUsage(checker, type);
        }
        return;
    }
    if (returnTypeAnnotation->IsTuple()) {
        auto types = returnTypeAnnotation->AsTuple()->GetTupleTypeAnnotationsList();
        for (auto type : types) {
            if (CheckAndLogInvalidThisUsage(checker, type, diagnostic::NOT_ALLOWED_THIS_IN_TUPLE_TYPE)) {
                return;
            }
            ValidateThisUsage(checker, type);
        }
        return;
    }
    if (returnTypeAnnotation->IsTypeReference() &&
        (checker->IsFixedArray(returnTypeAnnotation->AsTypeReference()->Part()) ||
         checker->IsValueArray(returnTypeAnnotation->AsTypeReference()->Part()))) {
        if (returnTypeAnnotation->AsTypeReference()->Part()->TypeParams() != nullptr) {
            auto elementType = returnTypeAnnotation->AsTypeReference()->Part()->TypeParams()->Params()[0];
            if (CheckAndLogInvalidThisUsage(checker, elementType, diagnostic::NOT_ALLOWED_THIS_IN_ARRAY_TYPE)) {
                return;
            }
            ValidateThisUsage(checker, elementType);
        }
        return;
    }
}

void Checker::CheckAnnotations(const ArenaVector<ir::AnnotationUsage *> &annotations)
{
    ES2PANDA_ASSERT(!annotations.empty());

    std::unordered_set<util::StringView> seenAnnotations;
    for (const auto &anno : annotations) {
        Analyzer().CheckNode(anno);
        CheckAnnotationRetention(this, anno);
        CheckAnnotationTarget(this, anno);

        auto annoName = anno->GetBaseName()->Name();
        if (seenAnnotations.find(annoName) != seenAnnotations.end()) {
            LogError(diagnostic::ANNOT_DUPLICATE, {annoName}, anno->Start());
        }
        seenAnnotations.insert(annoName);
    }
}

static std::optional<ir::AnnotationTargets> GetFunctionTarget(Checker *checker, ir::ScriptFunction *func)
{
    if (func == nullptr) {
        return std::nullopt;
    }

    auto declNode = checker->Analyzer().State().ContainingClass()->GetDeclNode();
    ES2PANDA_ASSERT_POS(declNode->IsClassDefinition() || declNode->IsTSInterfaceDeclaration(),
                        checker->GetPositionForDiagnostic());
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

static std::optional<ir::AnnotationTargets> GetParentNodeTarget(Checker *checker, ir::AstNode *parent)
{
    if (parent == nullptr) {
        ES2PANDA_UNREACHABLE_POS(checker->GetPositionForDiagnostic());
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
        return GetFunctionTarget(checker, parent->AsScriptFunction());
    }

    // Other targets
    if (parent->IsArrowFunctionExpression()) {
        return ir::AnnotationTargets::LAMBDA;
    }
    if (parent->IsParameterExpression()) {
        return ir::AnnotationTargets::PARAMETER;
    }
    if (parent->IsTypeReference() || parent->IsTSTypeParameter() || parent->IsFunctionType()) {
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

static void CheckAnnotationTarget(Checker *checker, ir::AnnotationUsage *anno)
{
    if (anno->GetBaseName()->Name().Utf8() == compiler::Signatures::BUILTIN_TARGET &&
        !anno->Parent()->IsAnnotationDeclaration()) {
        checker->LogError(diagnostic::INVALID_STANDARD_ANNOTATION, {compiler::Signatures::BUILTIN_TARGET},
                          anno->Start());
        return;
    }
    if (anno->GetBaseName()->Variable() == nullptr ||
        !anno->GetBaseName()->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        return;
    }
    auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    checker->Analyzer().CheckNode(annoDecl);

    // Check if annotation targets match the parent node type
    const auto &targets = annoDecl->Targets();
    if (targets.empty()) {
        // No target restriction, annotation can be used anywhere
        return;
    }

    auto parentTarget = GetParentNodeTarget(checker, anno->Parent());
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
        ES2PANDA_ASSERT_POS(currentTargetIt != targetNameMap.end(), checker->GetPositionForDiagnostic());
        auto currentTargetStr = currentTargetIt->second;
        auto targetsStr = FormatAnnotationTargets(targets);
        checker->LogError(diagnostic::ANNOTATION_TARGET_MISMATCH, {annoName, std::string(currentTargetStr), targetsStr},
                          anno->Start());
    }
}

static bool IsValidSourceRetentionUsage(ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
{
    bool isTransformedClassProperty = anno->Parent()->IsClassProperty() &&
                                      anno->Parent()->Parent()->IsClassDefinition() &&
                                      anno->Parent()->Parent()->AsClassDefinition()->IsModule();
    return (!anno->Parent()->IsClassDefinition() && !anno->Parent()->IsScriptFunction() &&
            !anno->Parent()->IsModule() && !anno->Parent()->IsTSInterfaceDeclaration() &&
            !anno->Parent()->IsParameterExpression() && !anno->Parent()->IsClassProperty() &&
            !annoDecl->IsSourceRetention()) ||
           (isTransformedClassProperty && !annoDecl->IsSourceRetention());
}

static void CheckAnnotationRetention(Checker *checker, ir::AnnotationUsage *anno)
{
    if (anno->GetBaseName()->Name().Mutf8() == compiler::Signatures::BUILTIN_RETENTION &&
        !anno->Parent()->IsAnnotationDeclaration()) {
        checker->LogError(diagnostic::INVALID_STANDARD_ANNOTATION, {compiler::Signatures::BUILTIN_RETENTION},
                          anno->Start());
        return;
    }
    if (anno->GetBaseName()->Variable() == nullptr ||
        !anno->GetBaseName()->Variable()->Declaration()->Node()->IsAnnotationDeclaration()) {
        return;
    }
    auto *annoDecl = anno->GetBaseName()->Variable()->Declaration()->Node()->AsAnnotationDeclaration();
    checker->Analyzer().CheckNode(annoDecl);
    if (IsValidSourceRetentionUsage(anno, annoDecl)) {
        checker->LogError(diagnostic::ANNOTATION_ON_LAMBDA_LOCAL_TYPE, {}, anno->Start());
    }
}

static void HandleAnnotationRetention(Checker *checker, ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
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
    checker->LogError(diagnostic::ANNOTATION_POLICY_INVALID, {}, anno->Properties()[0]->Start());
}

static void HandleAnnotationTarget(Checker *checker, ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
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
    ArenaVector<ir::AnnotationTargets> targets(checker->Allocator()->Adapter());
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
            checker->LogError(diagnostic::ANNOTATION_TARGET_DUPLICATE, {it->first}, memberExpr->Start());
            continue;
        }
        targets.push_back(targetVal);
    }

    if (!targets.empty()) {
        annoDecl->AddTargets(std::move(targets));
    }
}

void Checker::CheckStandardAnnotation(ir::AnnotationUsage *anno)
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
        HandleAnnotationRetention(this, anno, anno->Parent()->AsAnnotationDeclaration());
    } else if (annoName == compiler::Signatures::STD_ANNOTATIONS_TARGET) {
        HandleAnnotationTarget(this, anno, anno->Parent()->AsAnnotationDeclaration());
    }
}

static auto IsNonArrayLiteral(ir::Expression *init)
{
    if ((init == nullptr) || init->IsLiteral()) {
        return true;
    }

    if (init->TsType() != nullptr && init->TsType()->IsEnumType() &&
        init->TsType()->AsEnumType()->NodeIsEnumLiteral(init)) {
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

static bool ValidateAnnotationPropertyType(checker::Type *type, Checker *checker)
{
    if (type == nullptr || type->IsTypeError()) {
        ES2PANDA_ASSERT(type == nullptr || !type->IsTypeError() || checker->IsAnyError());
        return false;
    }

    if (type->IsArrayType() || type->IsResizableArrayType()) {
        return ValidateAnnotationPropertyType(checker->GetElementTypeOfArray(type), checker);
    }

    auto relation = checker->Relation();
    return type->IsEnumType() || type->IsStringType() ||
           (type->IsObjectType() && (relation->IsSubtypeOf(type, checker->GlobalBooleanBuiltinType()) ||
                                     relation->IsSubtypeOf(type, checker->GlobalByteBuiltinType()) ||
                                     relation->IsSubtypeOf(type, checker->GlobalShortBuiltinType()) ||
                                     relation->IsSubtypeOf(type, checker->GlobalIntBuiltinType()) ||
                                     relation->IsSubtypeOf(type, checker->GlobalLongBuiltinType()) ||
                                     relation->IsSubtypeOf(type, checker->GlobalFloatBuiltinType()) ||
                                     relation->IsSubtypeOf(type, checker->GlobalDoubleBuiltinType())));
}

void Checker::CheckAnnotationPropertyType(ir::ClassProperty *property)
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

static void ValidateAnnotationArgumentProperty(Checker *checker, ir::ClassProperty *param,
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

    Type *valueType = checker->Analyzer().CheckNode(value);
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

void Checker::CheckSinglePropertyAnnotation(ir::AnnotationUsage *st, ir::AnnotationDeclaration *annoDecl)
{
    auto *param = st->Properties().at(0)->AsClassProperty();
    if (annoDecl->Properties().size() > 1) {
        LogError(diagnostic::ANNOT_MULTIPLE_FIELD, {st->GetBaseName()->Name()}, st->Start());
    }

    auto *declaredProperty =
        annoDecl->Properties().empty() ? nullptr : annoDecl->Properties().front()->AsClassProperty();
    ValidateAnnotationArgumentProperty(this, param, declaredProperty);
}

void Checker::CheckMultiplePropertiesAnnotation(ir::AnnotationUsage *st, util::StringView const &baseName,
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

Type *Checker::MaybeUnboxInRelation(Type *type)
{
    return type != nullptr && (type->IsPrimitiveType() || type->IsUnboxableObject()) ? MaybeUnboxType(type) : nullptr;
}

Type *Checker::MaybeUnboxConditionalInRelation(Type *type)
{
    return type == nullptr ? nullptr : MaybeUnboxType(type);
}

Type *Checker::MaybeBoxInRelation(Type *type)
{
    return type != nullptr && (type->IsPrimitiveType() || type->IsUnboxableObject()) ? MaybeBoxType(type) : nullptr;
}

template <class T>
static T *MaybeBoxTypeImpl(Checker const *checker, T *type)
{
    ES2PANDA_ASSERT(type != nullptr);
    if (!type->IsPrimitiveType()) {
        return type;
    }
    switch (Checker::TypeKind(type)) {
        case TypeFlag::BOOLEAN:
            return checker->GlobalBooleanBuiltinType();
        case TypeFlag::BYTE:
            return checker->GlobalByteBuiltinType();
        case TypeFlag::SHORT:
            return checker->GlobalShortBuiltinType();
        case TypeFlag::CHAR:
            return checker->GlobalCharBuiltinType();
        case TypeFlag::INT:
            return checker->GlobalIntBuiltinType();
        case TypeFlag::LONG:
            return checker->GlobalLongBuiltinType();
        case TypeFlag::FLOAT:
            return checker->GlobalFloatBuiltinType();
        case TypeFlag::DOUBLE:
            return checker->GlobalDoubleBuiltinType();
        case TypeFlag::VOID:
            return checker->GlobalUndefinedType();
        default:
            ES2PANDA_UNREACHABLE();
    }
}

template <class T>
static T *MaybeUnboxTypeImpl(Checker const *checker, T *type)
{
    ES2PANDA_ASSERT(type != nullptr);
    if (!type->IsUnboxableObject()) {
        return type;
    }
    if (type->IsUndefinedType()) {
        return checker->GlobalUndefinedType();
    }
    switch (type->AsObjectType()->UnboxableKind()) {
        case ObjectFlags::BUILTIN_BOOLEAN:
            return checker->GlobalBooleanType();
        case ObjectFlags::BUILTIN_BYTE:
            return checker->GlobalByteType();
        case ObjectFlags::BUILTIN_SHORT:
            return checker->GlobalShortType();
        case ObjectFlags::BUILTIN_CHAR:
            return checker->GlobalCharType();
        case ObjectFlags::BUILTIN_INT:
            return checker->GlobalIntType();
        case ObjectFlags::BUILTIN_LONG:
            return checker->GlobalLongType();
        case ObjectFlags::BUILTIN_FLOAT:
            return checker->GlobalFloatType();
        case ObjectFlags::BUILTIN_DOUBLE:
            return checker->GlobalDoubleType();
        default:
            ES2PANDA_UNREACHABLE();
    }
}

Type *Checker::MaybeBoxType(Type *type) const
{
    return MaybeBoxTypeImpl(this, type);
}

Type const *Checker::MaybeBoxType(Type const *type) const
{
    return MaybeBoxTypeImpl(this, type);
}

Type *Checker::MaybeUnboxType(Type *type) const
{
    return MaybeUnboxTypeImpl(this, type);
}

Type const *Checker::MaybeUnboxType(Type const *type) const
{
    return MaybeUnboxTypeImpl(this, type);
}

void Checker::CheckExceptionClauseType(const std::vector<checker::ObjectType *> &exceptions,
                                       ir::CatchClause *catchClause, checker::Type *clauseType)
{
    for (auto *exception : exceptions) {
        if (Relation()->IsIdenticalTo(clauseType, exception)) {
            LogError(diagnostic::EXCEPTION_REDECLARATION, {}, catchClause->Start());
        }
    }
}

static bool CheckAccessModifierForOverloadDeclaration(Checker *const checker,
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

static bool CheckOverloadedName(Checker *checker, ir::OverloadDeclaration *node, ir::Expression *overloadedName)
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
    if (!identDeclNode->AsMethodDefinition()->Overloads().empty() && !identDeclNode->AsMethodDefinition()->IsConstructor()) {
        checker->LogError(diagnostic::OVERLOADED_NAME_REFER_TO_OVERLOAD_FUNCTION, {overloadedName->Variable()->Name()},
                          overloadedName->Start());
        overloadedName->SetTsType(checker->GlobalTypeError());
        return false;
    }

    return CheckAccessModifierForOverloadDeclaration(checker, node->Modifiers(), identDeclNode->Modifiers(),
                                                     overloadedName->Start());
}

static bool ResolveFunctionOverloadIdentifier(Checker *checker, ir::OverloadDeclaration *node,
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

static std::unordered_set<util::StringView> CollectInstanceOverloadDeclsTransitive(checker::Checker *checker,
    ObjectType *classType, ir::OverloadDeclaration *currOverloadDecl)
{
    std::unordered_set<util::StringView> transitivePropNames;
    for (auto const t : CollectSupertypes(classType)) {
        for (auto const p : t->InstanceDecls(checker)) {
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

void Checker::CheckInheritedExplicitOverloadRedeclarationRequirement(ObjectType *objectType)
{
    auto isOverloadDecl = [](const auto prop) {
        auto *decl = prop ? prop->Declaration() : nullptr;
        return decl && decl->Node() && decl->Node()->IsOverloadDeclaration();
    };

    std::unordered_map<util::StringView, std::vector<ObjectType const *>> inheritedOverloads;

    for (auto *superType : CollectSupertypes(objectType)) {
        for (auto const [propName, prop] : superType->InstanceDecls(this)) {
            if (isOverloadDecl(prop)) {
                inheritedOverloads[propName].push_back(superType);
            }
        }
    }

    auto const loc = objectType->GetDeclNode() ? objectType->GetDeclNode()->Start() : lexer::SourcePosition {};
    auto const &localDecls = objectType->InstanceDecls(this);

    for (auto const &entry : inheritedOverloads) {
        auto const &name = entry.first;
        auto const &types = entry.second;

        if (types.size() <= 1) {
            continue;
        }

        if (auto it = localDecls.find(name); it != localDecls.end() && isOverloadDecl(it->second)) {
            continue;
        }

        auto independentCount = std::count_if(types.begin(), types.end(), [&](ObjectType const *typeA) {
            return !std::any_of(types.begin(), types.end(), [&](ObjectType const *typeB) {
                return typeA != typeB && Relation()->IsSubtypeOf(typeB, typeA);
            });
        });
        if (independentCount > 1) {
            LogError(diagnostic::NO_EXPLICIT_OVERLOAD_OVERRIDING, {name, objectType->Name()}, loc);
        }
    }
}

static void CheckOverloadDeclInheritance(Checker *checker, ir::OverloadDeclaration *currOverloadDecl,
                                         const std::unordered_set<util::StringView> &currOverloadDeclNames)
{
    ObjectType *objType = nullptr;
    if (currOverloadDecl->Parent()->IsClassDefinition()) {
        objType = currOverloadDecl->Parent()->AsClassDefinition()->TsType()->AsObjectType();
    } else if (currOverloadDecl->Parent()->Parent()->IsTSInterfaceDeclaration()) {
        objType = currOverloadDecl->Parent()->Parent()->AsTSInterfaceDeclaration()->Id()->Variable()->TsType()->AsObjectType();
    } else {
        ES2PANDA_UNREACHABLE();
    }
    auto transitivePropNames = CollectInstanceOverloadDeclsTransitive(checker, objType, currOverloadDecl);
    if (transitivePropNames.empty()) {
        return;
    }
    for (auto tp : transitivePropNames) {
        if (currOverloadDeclNames.find(tp) == currOverloadDeclNames.end()) {
            checker->LogError(diagnostic::OVERLOAD_NAME_NOT_LISTED,
                              {tp, ir::AsClassElement(currOverloadDecl)->Key()->AsIdentifier()->Name()},
                              currOverloadDecl->Start());
        }
    }
}

void Checker::CheckFunctionOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const
{
    for (auto *overloadedName : node->OverloadedList()) {
        if (overloadedName->IsMemberExpression()) {
            checker->Analyzer().CheckNode(overloadedName);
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

        if (!ResolveFunctionOverloadIdentifier(checker, node, overloadedName)) {
            continue;
        }
    }
}

void Checker::CheckClassMethodOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const
{
    PropertySearchFlags searchFlags =
        PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES |
        PropertySearchFlags::IS_GETTER | PropertySearchFlags::IGNORE_OVERLOAD |
        (node->HasAnyModifier(ir::ModifierFlags::STATIC) ? PropertySearchFlags::SEARCH_STATIC_METHOD : PropertySearchFlags::SEARCH_INSTANCE_METHOD);

    std::unordered_set<util::StringView> currOverloadedNames;
    for (auto *overloadedName : node->OverloadedList()) {
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        ir::Identifier *ident = overloadedName->AsIdentifier();

        Type *classType = node->Parent()->AsClassDefinition()->TsType();
        ES2PANDA_ASSERT(classType->IsObjectType());

        auto *variable =
            checker->ResolveOverloadReference(ident->AsIdentifier(), classType->AsObjectType(), searchFlags);

        if (variable == nullptr &&
            checker->ResolveOverloadReference(ident->AsIdentifier(), classType->AsObjectType(),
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

void Checker::CheckInterfaceMethodOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const
{
    PropertySearchFlags searchFlags =
        PropertySearchFlags::SEARCH_IN_BASE | PropertySearchFlags::SEARCH_IN_INTERFACES |
        PropertySearchFlags::IS_GETTER | PropertySearchFlags::IGNORE_OVERLOAD |
        (node->HasAnyModifier(ir::ModifierFlags::STATIC) ? PropertySearchFlags::SEARCH_STATIC_METHOD : PropertySearchFlags::SEARCH_INSTANCE_METHOD);

    std::unordered_set<util::StringView> currOverloadedNames;
    for (auto *overloadedName : node->OverloadedList()) {
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        ir::Identifier *ident = overloadedName->AsIdentifier();

        Type *interfaceType = node->Parent()->Parent()->AsTSInterfaceDeclaration()->Id()->Variable()->TsType();
        ES2PANDA_ASSERT(interfaceType->IsObjectType());
        auto *variable =
            checker->ResolveOverloadReference(ident->AsIdentifier(), interfaceType->AsObjectType(), searchFlags);

        if (variable == nullptr &&
            checker->ResolveOverloadReference(ident->AsIdentifier(), interfaceType->AsObjectType(),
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

void Checker::CheckConstructorOverloadDeclaration(Checker *checker, ir::OverloadDeclaration *node) const
{
    for (auto *overloadedName : node->OverloadedList()) {
        if (!overloadedName->IsIdentifier()) {
            overloadedName->SetTsType(checker->GlobalTypeError());
            continue;
        }
        ir::Identifier *ident = overloadedName->AsIdentifier();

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
