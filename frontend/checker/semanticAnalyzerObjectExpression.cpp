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
#include "checker/declarations.h"
#include "checker/ets/typeRelationContext.h"
#include "checker/semanticAnalyzer.h"
#include "checker/semanticAnalyzerHelpers.h"
#include "checker/signatureRelations.h"
#include "checker/typePrinter.h"
#include "checker/types/ets/arrowType.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/typeAliasType.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "ir/base/classDefinition.h"
#include "ir/base/classProperty.h"
#include "ir/base/methodDefinition.h"
#include "ir/base/property.h"
#include "ir/base/scriptFunction.h"
#include "ir/base/spreadElement.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/expressions/objectExpression.h"
#include "varbinder/declaration.h"
#include "varbinder/variable.h"

#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ark::es2panda::checker {

static bool ValidatePreferredType(Checker *checker, ir::ObjectExpression *expr)
{
    auto preferredType = expr->PreferredType();
    if (preferredType == nullptr) {
        checker->LogError(diagnostic::CLASS_COMPOSITE_UNKNOWN_TYPE, {}, expr->Start());
        return false;
    }

    if (preferredType->IsTypeError()) {
        //  Don't need to duplicate error message for a single error.
        return false;
    }

    if (!preferredType->IsObjectType()) {
        checker->LogError(diagnostic::CLASS_COMPOSITE_INVALID_TARGET, {preferredType}, expr->Start());
        return false;
    }

    return true;
}

static void SetTypeforRecordProperties(const ir::ObjectExpression *expr, checker::ObjectType *objType,
                                       Checker *checker)
{
    const auto &recordProperties = expr->Properties();
    auto typeArguments = objType->TypeArguments();
    auto *const valueType = typeArguments[1];  //  Record<K, V>  type arguments

    for (auto *const recordProperty : recordProperties) {
        ir::Expression *recordPropertyExpr = nullptr;
        if (recordProperty->IsProperty()) {
            recordProperty->AsProperty()->Key()->SetPreferredType(typeArguments[0]);
            checker->Analyzer().CheckNode(recordProperty->AsProperty()->Key());
            recordPropertyExpr = recordProperty->AsProperty()->Value();
        } else if (recordProperty->IsSpreadElement()) {
            recordPropertyExpr = recordProperty->AsSpreadElement()->Argument();
        } else if (recordProperty->IsIdentifier() && recordProperty->AsIdentifier()->IsErrorPlaceHolder()) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            continue;
        } else {
            ES2PANDA_UNREACHABLE();
        }

        recordPropertyExpr->SetPreferredType(valueType);
        checker->Analyzer().CheckNode(recordPropertyExpr);
    }
}

// Helper to check for parameterless constructor
static bool HasParameterlessConstructor(checker::ObjectType *objType, Checker *checker, const ir::ObjectExpression *use)
{
    for (checker::Signature const *sig : objType->ConstructSignatures(checker)) {
        if (sig->MinArgCount() == 0) {
            checker->ValidateSignatureAccessibility(objType, sig, use);
            return true;
        }
    }
    return false;
}

// Helper to resolve property name from key expression
static std::optional<util::StringView> GetPropertyNameFromKey(ir::Expression *key)
{
    if (key->IsStringLiteral()) {
        return key->AsStringLiteral()->Str();
    }
    if (key->IsIdentifier()) {
        return key->AsIdentifier()->Name();
    }
    return std::nullopt;  // Indicates invalid key type
}

// Helper to determine property search flags based on object type
static checker::PropertySearchFlags DetermineSearchFlagsForLiteral(checker::ObjectType *potentialObjType)
{
    if (potentialObjType->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        return checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD |
               checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD |
               checker::PropertySearchFlags::SEARCH_INSTANCE_DECL | checker::PropertySearchFlags::SEARCH_IN_INTERFACES;
    }
    return checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD | checker::PropertySearchFlags::SEARCH_IN_BASE |
           checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD;
}

static bool CheckSinglePropertyCompatibility(Checker *checker, ir::Expression *propExpr, checker::ObjectType *potentialObjType)
{
    if (!propExpr->IsProperty()) {
        return false;  // Not a key-value property
    }
    ir::Expression *key = propExpr->AsProperty()->Key();

    std::optional<util::StringView> optPname = GetPropertyNameFromKey(key);
    if (!optPname.has_value()) {
        return false;  // Invalid key type in literal
    }
    util::StringView pname = optPname.value();

    checker::PropertySearchFlags searchFlags = DetermineSearchFlagsForLiteral(potentialObjType);
    return potentialObjType->GetProperty(checker, pname, searchFlags) != nullptr;
}

static bool CheckObjectLiteralCompatibility(Checker *checker, ir::ObjectExpression *expr, checker::ObjectType *potentialObjType)
{
    for (ir::Expression *propExpr : expr->Properties()) {
        if (!CheckSinglePropertyCompatibility(checker, propExpr, potentialObjType)) {
            return false;
        }
    }
    return true;  // All properties found
}

// Helper to check if a property type indicates optionality (union with undefined)
static bool IsPropertyTypeOptional(checker::Type *propertyType)
{
    if (!propertyType->IsUnionType()) {
        return false;
    }

    auto *unionType = propertyType->AsUnionType();
    for (auto *constituentType : unionType->ConstituentTypes()) {
        if (constituentType->IsUndefinedType()) {
            return true;
        }
    }
    return false;
}

// Helper to check if a property has a default value in its declaration
static bool HasPropertyDefaultValue(varbinder::LocalVariable *property)
{
    auto *decl = property->Declaration();
    if (decl == nullptr || decl->Node() == nullptr || !decl->Node()->IsClassProperty()) {
        return false;
    }

    auto *classProp = decl->Node()->AsClassProperty();
    return classProp->Value() != nullptr;
}

// Helper to check if a property is optional (flag or declaration)
static bool IsPropertyOptional(varbinder::LocalVariable *property, checker::Type *propertyType)
{
    // Check if property is marked as optional
    if (property->HasFlag(varbinder::VariableFlags::OPTIONAL)) {
        return true;
    }

    // Check if property type includes undefined (indicating optional)
    if (IsPropertyTypeOptional(propertyType)) {
        return true;
    }

    // Check if declaration has optional modifier
    auto *decl = property->Declaration();
    if (decl != nullptr && decl->Node() != nullptr && decl->Node()->IsClassProperty()) {
        auto *classProp = decl->Node()->AsClassProperty();
        if (classProp->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
            return true;
        }
    }

    return false;
}

// Helper to check if a method property is only getters/setters
static bool IsMethodOnlyAccessors(checker::Type *propertyType)
{
    if (!propertyType->IsMethodType()) {
        return false;
    }

    auto methodType = propertyType->AsMethodType();
    for (auto *sig : methodType->CallSignatures()) {
        if (!sig->HasSignatureFlag(checker::SignatureFlags::GETTER) &&
            !sig->HasSignatureFlag(checker::SignatureFlags::SETTER)) {
            // Regular method found
            return false;
        }
    }
    return true;
}

// Helper to check if an interface property is compatible with object literal property
static bool IsInterfacePropertyCompatible(ir::Expression *propExpr, checker::ObjectType *interfaceType,
                                          Checker *checker)
{
    if (!propExpr->IsProperty()) {
        return false;
    }

    ir::Expression *key = propExpr->AsProperty()->Key();
    std::optional<util::StringView> optPname = GetPropertyNameFromKey(key);
    if (!optPname.has_value()) {
        return false;
    }
    util::StringView pname = optPname.value();

    // Check if property exists in interface
    varbinder::LocalVariable *property =
        interfaceType->GetProperty(checker, pname, checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD |
                                              checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD |
                                              checker::PropertySearchFlags::SEARCH_INSTANCE_DECL |
                                              checker::PropertySearchFlags::SEARCH_IN_INTERFACES);

    if (property == nullptr) {
        return false;
    }

    auto *propertyType = checker->GetTypeOfVariable(property);

    // If it's a method type, it should only be getter/setter, not regular methods
    if (propertyType->IsMethodType()) {
        return IsMethodOnlyAccessors(propertyType);
    }

    return true;
}

// Helper to check if all required interface properties are satisfied
static bool AreAllRequiredInterfacePropertiesSatisfied(ir::ObjectExpression *expr,
                                                       checker::ObjectType *interfaceType, Checker *checker)
{
    // Get all properties of the interface using GetAllProperties
    auto allProperties = interfaceType->GetAllProperties(checker);

    // Create a set of property names provided in the object literal
    std::unordered_set<std::string_view> literalProperties;
    for (ir::Expression *propExpr : expr->Properties()) {
        if (propExpr->IsProperty()) {
            ir::Expression *key = propExpr->AsProperty()->Key();
            if (auto optPname = GetPropertyNameFromKey(key); optPname.has_value()) {
                literalProperties.insert(optPname.value().Utf8());
            }
        }
    }

    // Check if all literal properties exist in this interface
    for (const auto &litPropName : literalProperties) {
        bool found = false;
        for (auto *property : allProperties) {
            if (property->Name().Utf8() == litPropName) {
                found = true;
                break;
            }
        }
        if (!found) {
            return false;
        }
    }

    // Check that all required interface properties are satisfied
    for (auto *property : allProperties) {
        auto *propertyType = checker->GetTypeOfVariable(property);

        // Skip method types that aren't getters/setters (they make interface incompatible anyway)
        if (propertyType->IsMethodType()) {
            if (!IsMethodOnlyAccessors(propertyType)) {
                // Regular methods not allowed
                return false;
            }
        }
        // Check if this property is provided in the literal
        bool isInLiteral = literalProperties.find(property->Name().Utf8()) != literalProperties.end();
        if (!isInLiteral) {
            // Property not in literal - check if it's optional or has default value
            bool isOptional = IsPropertyOptional(property, propertyType);
            bool hasDefaultValue = HasPropertyDefaultValue(property);
            if (!isOptional && !hasDefaultValue) {
                return false;
            }
        }
    }

    return true;  // All required properties are satisfied
}

static bool IsObjectTypeCompatibleWithLiteral(Checker *checker, ir::ObjectExpression *expr,
                                              checker::ObjectType *potentialObjType)
{
    // Split record/map types, class types and interfaces as requested by reviewer

    checker::ObjectType *originalBaseType = potentialObjType->GetOriginalBaseType();
    checker::GlobalTypesHolder *globalTypes = checker->GetGlobalTypesHolder();

    // Handle Record/Map types
    if (checker->IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalMapBuiltinType()) ||
        checker->IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalRecordBuiltinType())) {
        // Maps and Records are always compatible with object literals
        return true;
    }

    // Handle interface types
    if (potentialObjType->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        // For interface types, check that all literal properties exist in the interface
        // and that interface has no regular methods (only getters/setters allowed)

        // For non-empty literals, check that all literal properties exist in interface
        // and all required interface properties are satisfied
        for (ir::Expression *propExpr : expr->Properties()) {
            if (!IsInterfacePropertyCompatible(propExpr, potentialObjType, checker)) {
                return false;
            }
        }

        // Check all required interface properties are satisfied
        return AreAllRequiredInterfacePropertiesSatisfied(expr, potentialObjType, checker);
    }

    // Handle class types
    // For class types, you need to check:
    // - that there is a parameterless constructor, and
    // - that all fields/properties set in the object literal are present in the class

    if (!HasParameterlessConstructor(potentialObjType, checker, expr)) {
        return false;
    }

    // Check that all properties in literal exist in class
    return CheckObjectLiteralCompatibility(checker, expr, potentialObjType);
}

static checker::ObjectType *ResolveObjectTypeFromPreferredType(ir::ObjectExpression *expr)
{
    // Assume not null, checked by caller in Check()
    checker::Type *preferredType = expr->PreferredType();

    if (preferredType->IsObjectType()) {
        return preferredType->AsObjectType();
    }

    return nullptr;
}

static void CheckObjectExprProps(Checker *checker, const ir::ObjectExpression *expr,
                                 checker::ObjectType *objectTypeForProperties,
                                 checker::PropertySearchFlags searchFlags);

// Helper to handle interface type objects
static checker::Type *HandleInterfaceType(Checker *checker, ir::ObjectExpression *expr,
                                          checker::ObjectType *objType)
{
    CheckObjectExprProps(
        checker, expr, objType,
        checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD | checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD |
            checker::PropertySearchFlags::SEARCH_INSTANCE_DECL | checker::PropertySearchFlags::SEARCH_IN_INTERFACES);
    expr->SetTsType(objType);
    return objType;
}

// Helper to handle Record/Map types
static checker::Type *HandleRecordOrMapType(Checker *checker, ir::ObjectExpression *expr,
                                            checker::ObjectType *objType)
{
    expr->SetTsType(objType);
    SetTypeforRecordProperties(expr, objType, checker);
    return objType;
}

static bool IsMapOrRecordBuiltinType(checker::Checker *checker, checker::ObjectType *objType)
{
    checker::ObjectType *originalBaseObjType = objType->GetOriginalBaseType();
    checker::GlobalTypesHolder *globalTypes = checker->GetGlobalTypesHolder();
    return checker->IsTypeIdenticalTo(originalBaseObjType, globalTypes->GlobalMapBuiltinType()) ||
           checker->IsTypeIdenticalTo(originalBaseObjType, globalTypes->GlobalRecordBuiltinType());
}

static checker::Type *CheckObjectExprBaseOnObjectType(Checker *checker, ir::ObjectExpression *expr,
                                                     checker::ObjectType *objType)
{
    if (objType == nullptr) {
        if (!expr->PreferredType()->IsUnionType()) {
            checker->LogError(diagnostic::CLASS_COMPOSITE_INVALID_TARGET, {expr->PreferredType()}, expr->Start());
        }
        return checker->GlobalTypeError();
    }

    if (objType->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        return HandleInterfaceType(checker, expr, objType);
    }

    if (IsMapOrRecordBuiltinType(checker, objType)) {
        return HandleRecordOrMapType(checker, expr, objType);
    }

    // If we reach here, objType is a class. It must have a parameterless constructor
    if (!HasParameterlessConstructor(objType, checker, expr)) {
        expr->SetTsType(checker->TypeError(expr, diagnostic::NO_PARAMLESS_CTOR, {objType->Name()}, expr->Start()));
        return expr->TsType();
    }

    CheckObjectExprProps(checker, expr, objType,
                         checker::PropertySearchFlags::SEARCH_INSTANCE_FIELD |
                             checker::PropertySearchFlags::SEARCH_IN_BASE |
                             checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD);
    return objType;
}

static checker::Type *TryFindPublicBaseType(checker::Checker *checker,
                                            const std::vector<checker::ObjectType *> &matchingObjectTypes)
{
    // Note: after we remove the type normalization between Base type and Derived type at the Union creating side, we
    // need to do some modification at type using side. if we got `Father | ... | Son_x` from the context, then just
    // return the base type as the specific type.
    ES2PANDA_ASSERT(matchingObjectTypes.size() > 1);
    Type *candidateBaseType = matchingObjectTypes.front();
    for (auto *tp : matchingObjectTypes) {
        if (checker->Relation()->IsSubtypeOf(candidateBaseType, tp)) {
            candidateBaseType = tp;
        }
    }

    for (auto *tp : matchingObjectTypes) {
        if (!checker->Relation()->IsSubtypeOf(tp, candidateBaseType)) {
            return nullptr;
        }
    }

    return candidateBaseType;
}

static checker::Type *CheckObjectExprBaseOnUnionType(Checker *checker, ir::ObjectExpression *expr,
                                                    checker::UnionType *preferredType)
{
    std::vector<checker::ObjectType *> candidateObjectTypes;
    // Phase 1: Gather all ETSObjectTypes from the union
    for (auto *constituentType : preferredType->ConstituentTypes()) {
        if (constituentType->IsObjectType()) {
            candidateObjectTypes.push_back(constituentType->AsObjectType());
        }
    }

    std::vector<checker::ObjectType *> matchingObjectTypes;
    // Phase 2: Filter candidates using the helper function
    for (auto *potentialObjType : candidateObjectTypes) {
        if (!IsObjectTypeCompatibleWithLiteral(checker, expr, potentialObjType)) {
            continue;
        }

        auto entry = checker->Analyzer().State();
        expr->SetPreferredType(potentialObjType);
        InferMatchContext specificTypeMatchCtx(checker, util::DiagnosticType::SEMANTIC, expr->Range(), false);
        CheckObjectExprBaseOnObjectType(checker, expr, potentialObjType);
        if (IsMapOrRecordBuiltinType(checker, potentialObjType)) {
            checker->CheckRecordType(expr, potentialObjType);
        }

        if (specificTypeMatchCtx.ValidMatchStatus()) {
            matchingObjectTypes.emplace_back(potentialObjType);
        }
        specificTypeMatchCtx.Discard();
        checker->Analyzer().DiscardUnreachableChecks(expr);
        expr->CleanCheckInformation();
        expr->SetPreferredType(preferredType);
        checker->Analyzer().State() = std::move(entry);
    }

    // Phase 3: Decide based on number of matches
    if (matchingObjectTypes.empty()) {
        // No candidate ETSObjectType from the union matched all properties
        checker->LogError(diagnostic::CLASS_COMPOSITE_INVALID_TARGET, {expr->PreferredType()}, expr->Start());
        return checker->GlobalTypeError();
    }

    if (matchingObjectTypes.size() > 1) {
        if (auto *specificType = TryFindPublicBaseType(checker, matchingObjectTypes); specificType != nullptr) {
            expr->SetPreferredType(specificType);
            CheckObjectExprBaseOnObjectType(checker, expr, specificType->AsObjectType());
            return specificType;
        }
        // Ambiguous
        checker->LogError(diagnostic::AMBIGUOUS_REFERENCE, {checker::TypePrinter::ToString(expr->PreferredType())},
                          expr->Start());
        return checker->GlobalTypeError();
    }
    expr->SetPreferredType(matchingObjectTypes.front());
    CheckObjectExprBaseOnObjectType(checker, expr, matchingObjectTypes.front()->AsObjectType());
    return matchingObjectTypes.front();
}

Type *CheckObjectExpression(Checker *checker, ir::ObjectExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    if (expr->PreferredType() == nullptr) {
        checker->LogError(diagnostic::CLASS_COMPOSITE_UNKNOWN_TYPE, {}, expr->Start());
        expr->SetTsType(checker->GlobalTypeError());
        return expr->TsType();
    }
    auto actualPreferredType = expr->PreferredType();
    if (actualPreferredType->IsTypeAliasType()) {
        actualPreferredType = actualPreferredType->AsTypeAliasType()->GetTargetType();
        expr->SetPreferredType(actualPreferredType);
    }

    if (!expr->PreferredType()->IsUnionType() && !ValidatePreferredType(checker, expr)) {
        expr->SetTsType(checker->GlobalTypeError());
        return expr->TsType();
    }

    checker::Type *tsType = nullptr;
    if (actualPreferredType->IsUnionType()) {
        tsType = CheckObjectExprBaseOnUnionType(checker, expr, actualPreferredType->AsUnionType());
    } else {
        tsType = CheckObjectExprBaseOnObjectType(checker, expr, ResolveObjectTypeFromPreferredType(expr));
    }

    expr->SetTsType(tsType);
    return tsType;
}

static void CollectNonOptionalPropertyInterface(checker::Checker *checker, const ObjectType *objType,
                                                std::unordered_map<util::StringView, ObjectType *> &props)
{
    // Note: all the properties of an interface will be lowered as accessor before checker.
    auto const &methodMap = objType->InstanceMethods(checker);
    for (const auto &[propName, var] : methodMap) {
        if (!checker->IsVariableGetterSetter(var)) {
            continue;
        }

        auto propertyType = checker->GetTypeOfVariable(var);
        if (propertyType->IsTypeError()) {
            // Note: error handle later.
            continue;
        }

        if (var->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::OPTIONAL)) {
            // optional properties
            continue;
        }
        props.insert({propName, const_cast<ObjectType *>(objType)});
    }
}

static void CollectLateInitPropertyClass(Checker *checker, const ObjectType *objType,
                                         std::unordered_map<util::StringView, ObjectType *> &props)
{
    auto const &fields = objType->InstanceFields(checker);
    for (const auto &[propName, var] : fields) {
        if (!var->Declaration()->Node()->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
            continue;
        }
        props.insert({propName, const_cast<ObjectType *>(objType)});
    }
}

static void CollectNonOptionalProperty(Checker *checker, const ObjectType *objType,
                                       std::unordered_map<util::StringView, ObjectType *> &props)
{
    if (objType->HasObjectFlag(ObjectFlags::INTERFACE)) {
        CollectNonOptionalPropertyInterface(checker, objType, props);
        for (auto const *superInterface : objType->Interfaces()) {
            CollectNonOptionalProperty(checker, superInterface, props);
        }
    }

    if (objType->HasObjectFlag(ObjectFlags::CLASS)) {
        CollectLateInitPropertyClass(checker, objType, props);
        if (objType->SuperType() != nullptr) {
            CollectNonOptionalProperty(checker, objType->SuperType(), props);
        }
    }
}

static std::optional<util::StringView> GetNameForProperty(Checker *checker, ir::Expression *const propExpr) noexcept
{
    ir::Expression const *const key = propExpr->AsProperty()->Key();
    if (key->IsStringLiteral()) {
        checker->LogDiagnostic(diagnostic::CLASS_COMPOSITE_KEY_USE_STRING, {}, propExpr->Start());
        return std::make_optional(key->AsStringLiteral()->Str());
    }

    if (key->IsIdentifier()) {
        return std::make_optional(key->AsIdentifier()->Name());
    }

    checker->LogError(diagnostic::CLASS_COMPOSITE_INVALID_KEY, {}, propExpr->Start());
    propExpr->SetTsType(checker->GlobalTypeError());

    return std::nullopt;
}

// Checks a method-valued property against its declared overloads.
static bool IsMethodPropertyAssignable(Checker *const checker, std::string_view const propertyName,
                                       Type const *const propertyType, ir::Expression *const value)
{
    ES2PANDA_ASSERT(propertyType->IsMethodType() && !propertyType->AsMethodType()->CallSignatures().empty());

    Type *const valueType = value->TsType();
    if (!valueType->IsArrowType()) {
        checker->LogError(diagnostic::PROP_INCOMPAT, {valueType, propertyType, propertyName}, value->Start());
        return false;
    }

    auto *const relation = checker->Relation();
    auto *const sourceSignature = valueType->AsArrowType()->ArrowSignature();
    std::string methodType {};

    for (auto *const targetSignature : propertyType->AsMethodType()->CallSignatures()) {
        if (propertyName != targetSignature->Function()->Id()->Name().Utf8()) {
            continue;
        }

        if (checker::CheckOverrideTypeParameters(checker, Span<Type const *const>(sourceSignature->TypeParams()),
                                                   Span<Type const *const>(targetSignature->TypeParams()))) {
            auto *const substSignature = checker->AdjustForTypeParameters(sourceSignature, targetSignature);

            if (checker::SignatureCanOverride(relation, substSignature, sourceSignature)) {
                return true;
            }
        }
        methodType += checker::TypePrinter::ToString(targetSignature) + " | ";
    }

    methodType.resize(methodType.size() - 3U);
    checker->LogError(diagnostic::PROP_INCOMPAT,
                      {checker::TypePrinter::ToString(sourceSignature), methodType, propertyName}, value->Start());

    return false;
}

static bool ReportInterfaceAccessorMismatchIfNeeded(Checker *const checker, ir::Expression *const propExpr,
                                                    varbinder::LocalVariable *const lv,
                                                    const util::StringView &propertyName,
                                                    ObjectType const *const objectType)
{
    if (!objectType->HasObjectFlag(ObjectFlags::INTERFACE)) {
        return false;
    }

    if (lv->TsType() == nullptr) {
        checker->GetTypeOfVariable(lv);
    }

    auto *const lvType = lv->TsType();
    if (lvType != nullptr && lvType->IsMethodType() &&
        checker->ReportInterfaceAccessorTypeMismatchIfNeeded(lvType->AsMethodType(), propertyName,
                                                             propExpr->Start())) {
        propExpr->SetTsType(checker->GlobalTypeError());
        return true;
    }

    return false;
}

static bool ReportReadonlyClassPropertyAssignmentIfNeeded(Checker *const checker, ir::Expression *const propExpr,
                                                          varbinder::LocalVariable *const lv,
                                                          ObjectType const *const objectType)
{
    if (objectType->HasObjectFlag(ObjectFlags::INTERFACE)) {
        return false;
    }

    auto *const decl = lv->Declaration();
    if (decl == nullptr || decl->Node() == nullptr || !decl->Node()->IsClassProperty()) {
        return false;
    }

    auto *const classProp = decl->Node()->AsClassProperty();
    if (!classProp->HasAnyModifier(ir::ModifierFlags::READONLY)) {
        return false;
    }

    checker->LogError(diagnostic::FIELD_ASSIGN_TO_READONLY, {lv->Name()}, propExpr->Start());
    propExpr->SetTsType(checker->GlobalTypeError());
    return true;
}

static bool ReportObjectLiteralMethodRedefinitionIfNeeded(Checker *const checker, ir::Expression *const propExpr,
                                                          Type *const propType, ObjectType const *const objectType)
{
    if (!propType->IsMethodType() ||
        objectType->HasObjectFlag(ObjectFlags::INTERFACE | ObjectFlags::ABSTRACT)) {
        return false;
    }

    checker->LogError(diagnostic::OBJECT_LITERAL_METHOD_KEY, {}, propExpr->Start());
    propExpr->SetTsType(checker->GlobalTypeError());
    return true;
}

static bool IsPropertyAssignable(Checker *const checker, ir::Expression *const propExpr,
                                 varbinder::LocalVariable *const lv, const util::StringView &pname,
                                 ObjectType const *const objectType)
{
    if (ReportInterfaceAccessorMismatchIfNeeded(checker, propExpr, lv, pname, objectType)) {
        return false;
    }

    if (ReportReadonlyClassPropertyAssignmentIfNeeded(checker, propExpr, lv, objectType)) {
        return false;
    }

    auto *propType = checker->GetTypeOfVariable(lv);

    if (Checker::IsVariableGetterSetter(lv)) {
        auto *value = propExpr->AsProperty()->Value();
        auto *setter = ResolveOrdinarySetter(checker, lv->TsType()->AsMethodType(), value, propExpr);
        if (setter != nullptr && setter->Params().size() == 1U) {
            propType = setter->Params()[0]->TsType();
        }
    }

    propExpr->SetTsType(propType);

    ir::Expression *key = propExpr->AsProperty()->Key();
    key->SetTsType(propType);

    ir::Expression *value = propExpr->AsProperty()->Value();
    value->SetPreferredType(propType);

    if (ReportObjectLiteralMethodRedefinitionIfNeeded(checker, propExpr, propType, objectType)) {
        return false;
    }

    Type *const valueType = checker->Analyzer().CheckNode(value);
    bool assignable;
    if (!propType->IsMethodType()) {
        assignable = checker::AssignmentContext(checker->Relation(), value, valueType, propType, value->Start(),
                                                {{diagnostic::PROP_INCOMPAT, {valueType, propType, pname}}})
                         // CC-OFFNXT(G.FMT.06-CPP) project code style
                         .IsAssignable();
    } else {
        assignable = IsMethodPropertyAssignable(checker, pname.Utf8(), propType, value);
    }

    if (!assignable) {
        propExpr->SetTsType(checker->GlobalTypeError());
        return false;
    }

    return true;
}

static void CheckObjectExprPropsHelper(Checker *const checker, const ir::ObjectExpression *expr,
                                       checker::ObjectType *objType, checker::PropertySearchFlags const searchFlags,
                                       std::unordered_map<util::StringView, ObjectType *> &properties)
{
    for (ir::Expression *propExpr : expr->Properties()) {
        if (!propExpr->IsProperty()) {
            checker->LogError(diagnostic::OBJECT_LITERAL_NOT_KV, {}, expr->Start());
            propExpr->SetTsType(checker->GlobalTypeError());
            continue;
        }

        std::optional<util::StringView> propertyName = GetNameForProperty(checker, propExpr);
        if (!propertyName.has_value()) {
            continue;
        }

        varbinder::LocalVariable *lv = objType->GetProperty(checker, *propertyName, searchFlags);
        if (lv == nullptr) {
            checker->LogError(diagnostic::UNDEFINED_PROPERTY, {objType->Name(), *propertyName}, propExpr->Start());
            propExpr->SetTsType(checker->GlobalTypeError());
            continue;
        }
        // The property is present in the literal, so it must not be reported as "missing required" later.
        properties.erase(*propertyName);

        if (ir::Expression *key = propExpr->AsProperty()->Key(); key->IsIdentifier()) {
            key->AsIdentifier()->SetVariable(lv);
        }

        checker->ValidatePropertyAccess(lv, objType, propExpr);
        if (IsTypeError(lv->TsType())) {
            propExpr->SetTsType(checker->GlobalTypeError());
            continue;
        }

        if (!IsPropertyAssignable(checker, propExpr, lv, *propertyName, objType)) {
            continue;
        }
    }
}

static void CheckObjectExprProps(Checker *checker, const ir::ObjectExpression *expr,
                                 checker::ObjectType *objectTypeForProperties,
                                 checker::PropertySearchFlags searchFlags)
{
    checker::ObjectType *objType = objectTypeForProperties;
    if (objType->IsGlobalObjectType() && !expr->Properties().empty()) {
        checker->LogError(diagnostic::ERROR_ARKTS_NO_UNTYPED_OBJ_LITERALS, expr->Start());
    }

    std::unordered_map<util::StringView, ObjectType *> propertyWithNonOptionalType;

    CollectNonOptionalProperty(checker, objType, propertyWithNonOptionalType);

    CheckObjectExprPropsHelper(checker, expr, objType, searchFlags, propertyWithNonOptionalType);

    for (const auto &[propName, ownerType] : propertyWithNonOptionalType) {
        if (objType == ownerType) {
            checker->LogError(diagnostic::OBJECT_LITERAL_NON_OPTIONAL_PROP_LOST, {propName, objType}, expr->Start());
        } else {
            checker->LogError(diagnostic::OBJECT_LITERAL_NON_OPTIONAL_PROP_OF_SUPER_LOST,
                              {propName, ownerType, objType}, expr->Start());
        }
    }

    if (objType->IsRequired()) {
        checker->ValidateObjectLiteralForRequiredType(objType, expr);
    }
}

}  // namespace ark::es2panda::checker
