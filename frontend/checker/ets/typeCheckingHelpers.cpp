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
#include "checker/conditionFacts.h"
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/flowState.h"
#include "checker/objectMembers.h"
#include "checker/queryCacheScope.h"
#include "checker/scopeContext.h"
#include "checker/typeCreation.h"
#include "checker/typeErasure.h"
#include "checker/typeResolver.h"
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/differenceType.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/intersectionType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/type.h"
#include "checker/types/typeRelation.h"
#include "generated/diagnostic.h"
#include "generated/signatures.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/functionType.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/tuple.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/ets/unionType.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/arrowFunctionExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/unaryExpression.h"
#include "ir/statements/annotationDeclaration.h"
#include "ir/statements/annotationUsage.h"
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

#include <algorithm>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static bool IsAllowedTypeAliasRecursion(const ir::TSTypeAliasDeclaration *typeAliasNode,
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
    [[maybe_unused]] auto const testType = Analyzer().CheckNode(expr);
    ES2PANDA_ASSERT(testType != nullptr);
    RecordConditionValue(this, expr);
}

bool Checker::CheckNonNullish(ir::Expression const *expr)
{
    // Selected declaration groups are not stored values. Their receiver has its
    // own check; never pass these synthetic types to a source-value judgment.
    if (expr->TsType()->IsMethodType() || expr->TsType()->IsExtensionFuncHelperType()) {
        return true;
    }
    // Invalid recovered constituents are not evidence of a nullable value.
    // Keep primary expression diagnostics without inventing a nullish cascade.
    if (ContainsTypeError(expr->TsType()) || Relation()->IsDisjointFromNullish(expr->TsType())) {
        return true;
    }

    LogError(diagnostic::POSSIBLY_NULLISH_VALUE, {}, expr->Start());
    return false;
}

Type *Checker::GetNonNullishType(Type *type)
{
    return CreateDifferenceType(this, type, GlobalUnionUndefinedNull());
}

Type *Checker::RemoveNullType(Type *type)
{
    return CreateDifferenceType(this, type, GlobalNullType());
}

Type *Checker::RemoveUndefinedType(Type *type)
{
    return CreateDifferenceType(this, type, GlobalUndefinedType());
}

[[maybe_unused]] static bool IsSaneReferenceType(Type const *type)
{
    static constexpr TypeFlag SANE_REFERENCE_TYPE =
        TypeFlag::TYPE_ERROR | TypeFlag::NULL_TYPE | TypeFlag::UNDEFINED | TypeFlag::OBJECT | TypeFlag::TYPE_PARAMETER |
        TypeFlag::DIFFERENCE | TypeFlag::ANY | TypeFlag::NEVER | TypeFlag::UNION | TypeFlag::ARRAY | TypeFlag::ARROW |
        TypeFlag::INTERSECTION | TypeFlag::TUPLE | TypeFlag::ENUM | TypeFlag::AWAITED |
        TypeFlag::RETURN_TYPE_UTILITY | TypeFlag::WILDCARD;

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

static Type *GetTypeFromVarLikeVariableDeclaration(Checker *checker, varbinder::Variable *const var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto *declNode = var->Declaration()->Node();
    if (declNode->IsIdentifier() || declNode->IsDestructuring()) {
        declNode = declNode->Parent();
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
    // Declaration checking publishes the binding's storage contract separately
    // from its initialized value cover. A declarator initialized with undefined
    // can return that cover even when its annotation admits String as well.
    // Publishing the returned cover here would incorrectly restrict later stores.
    checker->Analyzer().CheckNode(declNode);
    if (auto *declared = var->TsType(); declared != nullptr) {
        return declared;
    }
    ES2PANDA_ASSERT(checker->IsAnyError());
    return var->SetTsType(checker->GlobalTypeError());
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
            variableType = node->IsMethodDefinition() ? checker::BuildMethodSignature(checker, node->AsMethodDefinition())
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

    auto *decl = var->Declaration()->Node();
    checker::ScopeContext scopeCtx(this, var->GetScope());
    FlowScope flow(Analyzer());
    auto const *owner = util::Helpers::GetContainingTypeDeclaration(decl);
    if (owner != nullptr && owner->IsClassDefinition() && util::Helpers::GetContainingObjectType(owner) == nullptr) {
        auto *classType = BuildBasicClassProperties(const_cast<ir::ClassDefinition *>(owner->AsClassDefinition()));
        if (classType->IsObjectType()) {
            ObjectMemberQuery(this).Resolve(classType->AsObjectType());
        }
    }

    return GetTypeFromVariableDeclaration(this, var);
}

bool Checker::NeedsErasureGuard(Type const *carrier, Type const *result)
{
    return carrier != result &&
           (!Relation()->IsRuntimeSubtypeOf(carrier, result) ||
            (!Relation()->IsDisjointFromUndefined(carrier) && Relation()->IsDisjointFromUndefined(result)));
}

Type *Checker::GuaranteedTypeForUncheckedCast(Type *base, Type const *substituted)
{
    return NeedsErasureGuard(base, substituted) ? base : nullptr;
}

Type *Checker::GuaranteedTypeForUncheckedArrayRead(Type const *array, Type const *result)
{
    auto *element = const_cast<Type *>(array->AsArrayType()->ElementType());
    RuntimeTypeQuery query(array->Domain());
    auto const &slot = query.GetArrayElement(array);
    if (slot.kind == RuntimeType::Kind::PRIMITIVE) {
        return nullptr;
    }
    // Recursive arrays may have a wider descriptor than their source view.
    // A write through that wider view can invalidate the next typed read.
    if (!TypeRelation::IsRuntimeSubtypeOf(array->Domain(), slot, query.Get(element))) {
        element = GlobalAnyType();
    }
    return GuaranteedTypeForUncheckedCast(element, result);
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
            auto *baseProp = prop->AsLocalVariable()->Original();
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
    if (slot.kind == RuntimeType::Kind::PRIMITIVE || slot.kind == RuntimeType::Kind::UNDEFINED ||
        slot.kind == RuntimeType::Kind::NON_RETURNING) {
        return nullptr;
    }
    // Receiver binding can refine the source result without changing the
    // declaration return slot. Guard from that slot, as for generic substitution.
    return GuaranteedTypeForUncheckedCast(baseSig->ReturnType(), sig->ReturnType());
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

    TypeStackElement tse(this, aliasTypeNode, {{diagnostic::CYCLIC_TYPE_ALIAS}}, aliasTypeNode->Start(),
                         isAllowedRecursion);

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

    auto *interfaceType = BuildBasicInterfaceProperties(var->Declaration()->Node()->AsTSInterfaceDeclaration());
    var->SetTsType(interfaceType);

    return interfaceType;
}

Type *Checker::GetTypeFromClassReference(varbinder::Variable *var)
{
    if (var->TsType() != nullptr) {
        return var->TsType();
    }

    auto classDef = var->Declaration()->Node()->AsClassDefinition();

    auto *classType = BuildBasicClassProperties(classDef);
    var->SetTsType(classType);
    return classType;
}

Type *Checker::GetNormalizedType(Type *tsType)
{
    return const_cast<Type *>(GetNormalizedType(static_cast<Type const *>(tsType)));
}

Type const *Checker::GetNormalizedType(Type const *tsType)
{
    std::vector<Type const *> active;
    auto normalize = [&](auto &&self, Type const *type) -> Type const * {
        if (type == nullptr)
            return nullptr;
        if (std::find(active.begin(), active.end(), type) != active.end()) {
            QueryCacheScope::MarkIncomplete();
            return type;
        }
        active.push_back(type);
        struct Pop final {
            std::vector<Type const *> &values;
            ~Pop()
            {
                values.pop_back();
            }
        } pop {active};
        auto *reduced = Relation()->FindEquivalentType(type);
        if (reduced != type)
            return self(self, reduced);
        if (type->IsUnionType() || type->IsIntersectionType()) {
            std::vector<Type *> values;
            auto append = [&](Type const *part) { values.push_back(const_cast<Type *>(self(self, part))); };
            if (type->IsUnionType()) {
                for (auto *part : Relation()->GetUnionMembers(type->AsUnionType()))
                    append(part);
            } else {
                for (auto *part : type->AsIntersectionType()->ConstituentTypes())
                    append(part);
            }
            auto *result = type->IsUnionType() ? checker::CreateUnionType(this, std::move(values))
                                               : CreateIntersectionType(this, std::move(values));
            return Relation()->FindEquivalentType(result);
        }
        if (type->IsDifferenceType()) {
            auto *difference = type->AsDifferenceType();
            auto *left = const_cast<Type *>(self(self, difference->Minuend()));
            auto *right = const_cast<Type *>(self(self, difference->Subtrahend()));
            return Relation()->FindEquivalentType(CreateDifferenceType(this, left, right));
        }
        return type;
    };
    return normalize(normalize, tsType);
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
            checker->LogError(diagnostic::AMBIENT_ANNOTATION_INITIALIZER_MISMATCH, {}, init->Start());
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
                checker->LogError(diagnostic::INVALID_UNARY_OPERATOR, {}, init->Start());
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
            LogError(diagnostic::UNDECLARED_ANNOTATION_FIELD, {fieldName, annoDecl->GetBaseName()->Name()},
                     field->Start());
            continue;
        }

        auto *fieldDecl = fieldDeclIter->second;
        Analyzer().CheckNode(fieldDecl);
        if (!Relation()->IsIdenticalTo(field->TsType(), fieldDecl->TsType())) {
            LogError(diagnostic::AMBIENT_ANNOTATION_FIELD_TYPE_MISMATCH, {fieldName, annoDecl->GetBaseName()->Name()},
                     field->TypeAnnotation()->Start());
        }

        bool hasValueMismatch = (field->Value() == nullptr) != (fieldDecl->Value() == nullptr);
        bool initializerInvalid = field->Value() != nullptr && fieldDecl->Value() != nullptr &&
                                  !CheckAmbientAnnotationFieldInitializer(this, field->Value(), fieldDecl->Value());
        if (hasValueMismatch || initializerInvalid) {
            LogError(diagnostic::AMBIENT_ANNOTATION_FIELD_INITIALIZER_MISMATCH,
                     {fieldName, annoDecl->GetBaseName()->Name()}, field->Start());
        }
        fieldMap.erase(fieldDeclIter);
    }

    for (auto it : fieldMap) {
        LogError(diagnostic::MISSING_ANNOTATION_FIELD_IMPLEMENTATION,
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
        for (auto *type : returnTypeAnnotation->AsUnionType()->Types()) {
            if (CheckAndLogInvalidThisUsage(checker, type, diagnostic::THIS_IN_UNION_TYPE)) {
                return;
            }
            ValidateThisUsage(checker, type);
        }
        return;
    }
    if (returnTypeAnnotation->IsTuple()) {
        for (auto *type : returnTypeAnnotation->AsTuple()->GetTupleTypeAnnotationsList()) {
            if (CheckAndLogInvalidThisUsage(checker, type, diagnostic::THIS_IN_TUPLE_TYPE)) {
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
            if (CheckAndLogInvalidThisUsage(checker, elementType, diagnostic::THIS_AS_ARRAY_ELEMENT_TYPE)) {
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
            LogError(diagnostic::DUPLICATE_ANNOTATION, {annoName}, anno->Start());
        }
        seenAnnotations.insert(annoName);
    }
}

static std::optional<ir::AnnotationTargets> GetFunctionTarget([[maybe_unused]] Checker *checker,
                                                              ir::ScriptFunction *func)
{
    if (func == nullptr) {
        return std::nullopt;
    }

    auto declNode = util::Helpers::GetContainingTypeDeclaration(func);
    ES2PANDA_ASSERT_POS(declNode != nullptr && (declNode->IsClassDefinition() || declNode->IsTSInterfaceDeclaration()),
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
        checker->LogError(diagnostic::MISPLACED_STANDARD_ANNOTATION, {compiler::Signatures::BUILTIN_TARGET},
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
        checker->LogError(diagnostic::MISPLACED_STANDARD_ANNOTATION, {compiler::Signatures::BUILTIN_RETENTION},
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
        checker->LogError(diagnostic::INVALID_ANNOTATION_RETENTION, {}, anno->Start());
    }
}

static void HandleAnnotationRetention(Checker *checker, ir::AnnotationUsage *anno, ir::AnnotationDeclaration *annoDecl)
{
    if (anno->Properties().size() != 1) {
        return;
    }
    const auto value = anno->Properties()[0]->AsClassProperty()->Value();
    if (value->IsBrokenExpression()) {
        return;
    }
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
    checker->LogError(diagnostic::INVALID_ANNOTATION_POLICY, {}, anno->Properties()[0]->Start());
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
    const auto &elements = value->AsArrayExpression()->Elements();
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
            checker->LogError(diagnostic::DUPLICATE_ANNOTATION_TARGET, {it->first}, memberExpr->Start());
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
        LogError(diagnostic::NONSTANDARD_ANNOTATION_ON_ANNOTATION, {}, anno->Start());
    }
    if (annoName == compiler::Signatures::STD_ANNOTATIONS_RETENTION) {
        HandleAnnotationRetention(this, anno, anno->Parent()->AsAnnotationDeclaration());
    } else if (annoName == compiler::Signatures::STD_ANNOTATIONS_TARGET) {
        HandleAnnotationTarget(this, anno, anno->Parent()->AsAnnotationDeclaration());
    }
}

std::optional<constant::Value> Checker::AnnotationValue(const ir::Expression *expr) const
{
    auto *type = expr->TsType();
    if (type != nullptr && type->IsEnumType()) {
        // Only annotation metadata may read a member's payload without initializing the enum.
        if (!type->AsEnumType()->NodeIsEnumLiteral(expr)) {
            return std::nullopt;
        }
        auto *var = expr->AsMemberExpression()->PropVar();
        auto *decl = var != nullptr ? var->Declaration() : nullptr;
        auto *node = decl != nullptr ? decl->Node() : nullptr;
        if (node == nullptr || !node->IsClassProperty()) {
            return std::nullopt;
        }
        auto *member = node->AsClassProperty()->OriginEnumMember();
        if (member == nullptr || member->Init() == nullptr) {
            return std::nullopt;  // A binary header may omit the payload.
        }
        expr = member->Init();
    }
    auto value = ConstantValue(expr);
    if (!value || std::holds_alternative<constant::Null>(*value) ||
        std::holds_alternative<constant::Undefined>(*value) || std::holds_alternative<constant::BigInt>(*value)) {
        return std::nullopt;
    }
    return value;
}

static bool IsValidAnnotationPropInitializer(Checker *checker, ir::Expression *init, Type *target)
{
    if (init == nullptr) {
        return true;
    }
    if (init->IsArrayExpression()) {
        auto const &elements = init->AsArrayExpression()->Elements();
        auto *element = target != nullptr && target->IsArrayType() ? target->AsArrayType()->ElementType() : nullptr;
        return std::all_of(elements.begin(), elements.end(),
                           [checker, element](auto *value) {
                               return IsValidAnnotationPropInitializer(checker, value, element);
                           });
    }
    auto *type = init->TsType();
    if (type != nullptr && type->IsTypeError() && init->IsBinaryExpression()) {
        // A failed operation on two constants already has a diagnostic, e.g. 1 / 0.
        auto *binary = init->AsBinaryExpression();
        return checker->ConstantValue(binary->Left()) && checker->ConstantValue(binary->Right());
    }
    if (type != nullptr && type->IsEnumType() &&
        (target == nullptr || !checker->Relation()->IsSubtypeOf(type, target))) {
        return false;
    }
    return checker->AnnotationValue(init).has_value();
}

static bool IsAnnotationFieldType(Checker *checker, Type *type)
{
    if (type == nullptr || type->IsTypeError()) {
        return false;
    }
    if (type->IsArrayType()) {
        auto *array = type->AsArrayType();
        auto *element = array->ElementType();
        if (array->IsValueArray()) {
            return checker->MaybeUnboxType(element)->HasTypeFlag(TypeFlag::NUMERIC | TypeFlag::CHAR | TypeFlag::BOOLEAN);
        }
        if (!checker->Relation()->IsSubtypeOf(checker->GlobalUndefinedType(), element)) {
            return false;
        }
        auto *present = checker->GetNormalizedType(checker->RemoveUndefinedType(element));
        return present->IsEnumType() || present == checker->GlobalBuiltinStringType();
    }
    return type->IsStringType() || type->IsEnumType() ||
           checker->MaybeUnboxType(type)->HasTypeFlag(TypeFlag::NUMERIC | TypeFlag::BOOLEAN);
}

static void CheckAnnotationValue(Checker *checker, ir::ClassProperty *property)
{
    auto *value = property->Value();
    if (!IsValidAnnotationPropInitializer(checker, value, property->TsType()) && !value->IsBrokenExpression()) {
        checker->LogError(diagnostic::NON_CONSTANT_ANNOTATION_VALUE, {}, value->Start());
    }
}

void Checker::CheckAnnotationPropertyType(ir::ClassProperty *property)
{
    auto *type = property->TsType();
    if (type != nullptr && !type->IsTypeError() && !IsAnnotationFieldType(this, type) && !ContainsTypeError(type)) {
        LogError(diagnostic::INVALID_ANNOTATION_FIELD_TYPE, {type}, property->Start());
    }
    CheckAnnotationValue(this, property);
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
        checker->Expect(value, declaredType);
    }

    Type *valueType = checker->Analyzer().CheckNode(value);
    if (declaredType != nullptr && valueType != nullptr && !valueType->IsTypeError()) {
        AssignmentContext(checker->Relation(), value, valueType, declaredType, value->Start(),
                          {{diagnostic::ASSIGNMENT_TYPE_MISMATCH, {valueType, declaredType}}})
            .IsAssignable();
    }

    param->SetTsType(declaredType);
    if (declaredType != nullptr) {
        CheckAnnotationValue(checker, param);
    }
}

void Checker::CheckSinglePropertyAnnotation(ir::AnnotationUsage *st, ir::AnnotationDeclaration *annoDecl)
{
    auto *param = st->Properties().at(0)->AsClassProperty();
    if (annoDecl->Properties().size() > 1) {
        LogError(diagnostic::MULTIPLE_REQUIRED_ANNOTATION_FIELDS, {st->GetBaseName()->Name()}, st->Start());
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
        if (id->IsErrorPlaceHolder()) {
            continue;
        }
        auto result = fieldMap.find(id->Name());
        if (result == fieldMap.end()) {
            LogError(diagnostic::UNKNOWN_ANNOTATION_FIELD, {id->Name(), baseName}, param->Start());
            continue;
        }

        ValidateAnnotationArgumentProperty(this, param, result->second);
        fieldMap.erase(result);
    }
}

Type *Checker::MaybeUnboxInRelation(Type const *type)
{
    auto const *bound = type == nullptr ? nullptr : Relation()->GetConversionBound(type);
    if (bound == nullptr || (!bound->IsPrimitiveType() && !bound->IsUnboxableObject())) {
        return nullptr;
    }
    // The bound supplies an operand conversion, not a replacement source type.
    // This adapter returns existing canonical primitives to mutable AST metadata.
    return const_cast<Type *>(MaybeUnboxType(bound));
}

Type *Checker::MaybeUnboxConditionalInRelation(Type *type)
{
    auto *unboxed = MaybeUnboxInRelation(type);
    return unboxed == nullptr ? type : unboxed;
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

}  // namespace ark::es2panda::checker
