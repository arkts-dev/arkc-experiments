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

#include <algorithm>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace ark::es2panda::checker {

static bool IsMap(Checker *checker, const ObjectType *type)
{
    return checker->IsTypeIdenticalTo(type->GetOriginalBaseType(),
                                      checker->GetGlobalTypesHolder()->GlobalMapBuiltinType());
}

static bool CheckLiteralConstructor(Checker *checker, ir::ObjectExpression *expr, ObjectType *type)
{
    ArenaVector<ir::Expression *> arguments(checker->Allocator()->Adapter());
    auto selected = checker->MatchOrderSignatures(type->LookupConstructors(checker, expr), arguments, expr, "construct");
    if (!selected || !CheckRestArrayClass(checker, selected->applied, expr)) {
        return false;
    }
    checker->ValidateSignatureAccessibility(type, selected->applied, expr);
    expr->SetConstructorSignature(selected->applied);
    return true;
}

static Signature const *CheckMapLiteralInitializer(Checker *checker, ir::ObjectExpression *expr, ObjectType *type)
{
    if (!CheckLiteralConstructor(checker, expr, type) || expr->Properties().empty()) {
        return nullptr;
    }
    auto *member = type->GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, "set");
    ES2PANDA_ASSERT(member != nullptr && member->TsType()->IsMethodType());
    auto const &signatures = member->TsType()->AsMethodType()->CallSignatures();
    ES2PANDA_ASSERT(signatures.size() == 1 && signatures.front()->ArgCount() == 2 &&
                    !signatures.front()->HasRestParameter());
    auto *signature = signatures.front();
    checker->ValidateSignatureAccessibility(type, signature, expr);
    return BindMethodResult(signature, type);
}

static Signature const *MapSpreadTraversal(Checker *checker, ObjectType *source)
{
    auto *member = source->GetOwnProperty(checker, PropertyType::INSTANCE_METHOD, "forEach");
    ES2PANDA_ASSERT(member != nullptr);
    auto *type = checker->GetTypeOfVariable(member);
    ES2PANDA_ASSERT(type != nullptr && type->IsMethodType());
    auto const &entries = type->AsMethodType()->CallSignatures();
    auto const &arguments = source->TypeArguments();
    auto *relation = checker->Relation();
    // A spread consumes the value and key. The first matching overload
    // can supply additional parameters, as for a contextual lambda.
    auto selected = std::find_if(entries.begin(), entries.end(), [&](auto *entry) {
        if (entry->ArgCount() != 1 || entry->HasRestParameter()) {
            return false;
        }
        auto *callback = entry->Params().front()->TsType();
        if (!callback->IsArrowType()) {
            return false;
        }
        auto *signature = callback->AsArrowType()->ArrowSignature();
        auto *result = signature->ReturnType();
        return !signature->HasRestParameter() && signature->ArgCount() >= 2 &&
               (result->IsVoidType() || result->IsUndefinedType()) &&
               relation->IsIdenticalTo(signature->Params()[0]->TsType(), arguments[1]) &&
               relation->IsIdenticalTo(signature->Params()[1]->TsType(), arguments[0]);
    });
    ES2PANDA_ASSERT(selected != entries.end());
    return *selected;
}

static void CheckMapLiteral(Checker *checker, ir::ObjectExpression *expr, ObjectType *type)
{
    auto *initializer = CheckMapLiteralInitializer(checker, expr, type);
    ArenaVector<Signature const *> traversals(checker->Allocator()->Adapter());
    const auto &args = type->TypeArguments();
    auto *relation = checker->Relation();
    auto checkArgument = [&](ir::Expression *argument, size_t index) {
        auto *target = initializer != nullptr ? initializer->Params()[index]->TsType() : args[index];
        checker->Expect(argument, target);
        Type *source = checker->Analyzer().CheckNode(argument);
        AssignmentContext(relation, argument, source, target, argument->Start(),
                          {{diagnostic::TYPE_MISMATCH_AT_IDX, {source, target, index + 1}}});
    };
    for (auto *entry : expr->Properties()) {
        if (entry->IsProperty()) {
            auto *key = entry->AsProperty()->Key();
            if (!key->IsIdentifier()) {
                checkArgument(key, 0);
            } else if (!key->AsIdentifier()->IsErrorPlaceHolder()) {
                checker->LogError(diagnostic::INVALID_MAP_KEY, key->Start());
            }
            checkArgument(entry->AsProperty()->Value(), 1);
            continue;
        }
        if (!entry->IsSpreadElement()) {
            ES2PANDA_ASSERT(checker->IsAnyError());
            continue;
        }
        Type *source = checker->Analyzer().CheckNode(entry->AsSpreadElement()->Argument());
        if (source->IsTypeError()) {
            continue;
        }
        if (!source->IsObjectType() || !IsMap(checker, source->AsObjectType())) {
            checker->LogError(diagnostic::INVALID_MAP_SPREAD, entry->Start());
            continue;
        }
        traversals.push_back(MapSpreadTraversal(checker, source->AsObjectType()));
        // The generated set call converts each entry, never the source map.
        const auto &from = source->AsObjectType()->TypeArguments();
        for (size_t i = 0; i < args.size(); ++i) {
            if (!relation->IsAssignableTo(from[i], args[i])) {
                checker->LogError(diagnostic::TYPE_MISMATCH_AT_IDX, {from[i], args[i], i + 1}, entry->Start());
            }
        }
    }
    if (initializer != nullptr) {
        expr->SetMapEntries(checker->Allocator()->New<ir::ObjectExpression::MapInitialization>(
            ir::ObjectExpression::MapInitialization {initializer, std::move(traversals)}));
    }
}

static bool HasParameterlessConstructor(ObjectType *objType, Checker *checker, ir::ObjectExpression const *expr)
{
    auto constructors = objType->LookupConstructors(checker, expr);
    return std::any_of(constructors.begin(), constructors.end(),
                       [](Signature const *sig) { return sig->MinArgCount() == 0; });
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
    return potentialObjType->GetProperty(checker, pname, searchFlags, propExpr) != nullptr;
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

static bool IsObjectTypeCompatibleWithLiteral(Checker *checker, ir::ObjectExpression *expr,
                                              checker::ObjectType *potentialObjType)
{
    if (IsMap(checker, potentialObjType)) {
        return true;
    }
    // The candidate trial checks required properties and method implementations.
    if (!potentialObjType->IsInterface() && !HasParameterlessConstructor(potentialObjType, checker, expr)) {
        return false;
    }
    return CheckObjectLiteralCompatibility(checker, expr, potentialObjType);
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

static checker::Type *CheckObjectExprBaseOnObjectType(Checker *checker, ir::ObjectExpression *expr,
                                                     checker::ObjectType *objType)
{
    if (objType->HasObjectFlag(checker::ObjectFlags::INTERFACE)) {
        return HandleInterfaceType(checker, expr, objType);
    }

    if (IsMap(checker, objType)) {
        expr->SetTsType(objType);
        CheckMapLiteral(checker, expr, objType);
        return objType;
    }

    // If we reach here, objType is a class. It must have a parameterless constructor
    if (!HasParameterlessConstructor(objType, checker, expr)) {
        expr->SetTsType(checker->TypeError(expr, diagnostic::NO_PARAMLESS_CTOR, {objType->Name()}, expr->Start()));
        return expr->TsType();
    }

    if (!CheckLiteralConstructor(checker, expr, objType)) {
        return checker->GlobalTypeError();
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
    auto &analyzer = checker->Analyzer();
    std::vector<checker::ObjectType *> matchingObjectTypes;
    for (auto *candidate : preferredType->ConstituentTypes()) {
        if (!candidate->IsObjectType()) {
            continue;
        }
        auto *potentialObjType = candidate->AsObjectType();
        if (!IsObjectTypeCompatibleWithLiteral(checker, expr, potentialObjType)) {
            continue;
        }

        // Each candidate is disposable. The selected object is checked
        // below and supplies its own conversion obligations.
        FlowScope flow(analyzer, analyzer.State().ForkForTrial());
        ArgumentInferenceScope::Trial conversions(analyzer);
        checker->Expect(expr, potentialObjType);
        InferMatchContext specificTypeMatchCtx(checker, expr->Range(), false);
        CheckObjectExprBaseOnObjectType(checker, expr, potentialObjType);

        if (!specificTypeMatchCtx.HasErrors()) {
            matchingObjectTypes.emplace_back(potentialObjType);
        }
        specificTypeMatchCtx.Discard();
        DiscardExpressionTrial(checker, expr);
        checker->Expect(expr, preferredType);
    }

    if (matchingObjectTypes.empty()) {
        checker->LogError(diagnostic::CLASS_COMPOSITE_INVALID_TARGET, {preferredType}, expr->Start());
        return checker->GlobalTypeError();
    }

    if (matchingObjectTypes.size() > 1) {
        if (auto *specificType = TryFindPublicBaseType(checker, matchingObjectTypes); specificType != nullptr) {
            checker->Expect(expr, specificType);
            CheckObjectExprBaseOnObjectType(checker, expr, specificType->AsObjectType());
            return specificType;
        }
        checker->LogError(diagnostic::AMBIGUOUS_REFERENCE, {checker::TypePrinter::ToString(preferredType)},
                          expr->Start());
        return checker->GlobalTypeError();
    }
    checker->Expect(expr, matchingObjectTypes.front());
    CheckObjectExprBaseOnObjectType(checker, expr, matchingObjectTypes.front()->AsObjectType());
    return matchingObjectTypes.front();
}

Type *CheckObjectExpression(Checker *checker, ir::ObjectExpression *expr)
{
    if (expr->TsType() != nullptr) {
        return expr->TsType();
    }

    auto *expected = checker->ExpectedType(expr);
    if (expected == nullptr) {
        checker->LogError(diagnostic::CLASS_COMPOSITE_UNKNOWN_TYPE, {}, expr->Start());
        return expr->SetTsType(checker->GlobalTypeError());
    }
    if (expected->IsTypeAliasType()) {
        expected = expected->AsTypeAliasType()->GetTargetType();
        checker->Expect(expr, expected);
    }
    Type *tsType = checker->GlobalTypeError();
    if (expected != nullptr && expected->IsUnionType()) {
        tsType = CheckObjectExprBaseOnUnionType(checker, expr, expected->AsUnionType());
    } else if (expected != nullptr && expected->IsObjectType()) {
        tsType = CheckObjectExprBaseOnObjectType(checker, expr, expected->AsObjectType());
    } else if (expected != nullptr && !expected->IsTypeError()) {
        checker->LogError(diagnostic::CLASS_COMPOSITE_INVALID_TARGET, {expected}, expr->Start());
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
            continue;
        }
        props.insert({propName, const_cast<ObjectType *>(objType)});
    }
}

static void CollectLateInitPropertyClass(Checker *checker, const ObjectType *objType, ir::ObjectExpression const *expr,
                                         std::unordered_map<util::StringView, ObjectType *> &props)
{
    auto const &fields = objType->InstanceFields(checker);
    for (const auto &[propName, var] : fields) {
        auto *node = var->Declaration()->Node();
        if (!node->IsClassProperty() || !node->AsClassProperty()->Storage()->HasAnyModifier(ir::ModifierFlags::DEFINITE)) {
            continue;
        }
        if (objType->GetProperty(checker, propName, PropertySearchFlags::SEARCH_INSTANCE_FIELD, expr) == nullptr) {
            continue;
        }
        props.insert({propName, const_cast<ObjectType *>(objType)});
    }
}

static void CollectNonOptionalProperty(Checker *checker, const ObjectType *objType, ir::ObjectExpression const *expr,
                                       std::unordered_map<util::StringView, ObjectType *> &props)
{
    if (objType->HasObjectFlag(ObjectFlags::INTERFACE)) {
        CollectNonOptionalPropertyInterface(checker, objType, props);
        for (auto const *superInterface : objType->Interfaces()) {
            CollectNonOptionalProperty(checker, superInterface, expr, props);
        }
    }

    if (objType->HasObjectFlag(ObjectFlags::CLASS)) {
        CollectLateInitPropertyClass(checker, objType, expr, props);
        if (objType->SuperType() != nullptr) {
            CollectNonOptionalProperty(checker, objType->SuperType(), expr, props);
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
    if (ContainsTypeError(valueType) || ContainsTypeError(propertyType)) {
        return false;
    }
    if (!valueType->IsArrowType()) {
        checker->LogError(diagnostic::PROP_INCOMPAT, {valueType, propertyType, propertyName}, value->Start());
        return false;
    }

    auto *const sourceSignature = valueType->AsArrowType()->ArrowSignature();
    std::string methodType {};

    for (auto *const targetSignature : propertyType->AsMethodType()->CallSignatures()) {
        if (propertyName != targetSignature->Function()->Id()->Name().Utf8()) {
            continue;
        }

        if (MethodCanOverride(checker, targetSignature, sourceSignature)) {
            if (!value->IsArrowFunctionExpression()) {
                checker->LogError(diagnostic::OBJECT_LITERAL_METHOD_BODY, {propertyName}, value->Start());
                return false;
            }
            return true;
        }
        if (!methodType.empty()) {
            methodType += " | ";
        }
        methodType += TypePrinter::ToString(targetSignature);
    }
    if (methodType.empty()) {
        methodType = TypePrinter::ToString(propertyType);
    }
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
                                 ObjectType *const objectType)
{
    if (ReportInterfaceAccessorMismatchIfNeeded(checker, propExpr, lv, pname, objectType)) {
        return false;
    }

    if (ReportReadonlyClassPropertyAssignmentIfNeeded(checker, propExpr, lv, objectType)) {
        return false;
    }

    auto *propType = checker->GetTypeOfVariable(lv);
    ir::Property::Initializer target {lv};
    if (Checker::IsVariableGetterSetter(lv)) {
        auto *method = lv->TsType()->AsMethodType();
        if (!method->HasSetter() && !objectType->HasObjectFlag(ObjectFlags::INTERFACE)) {
            checker->LogError(diagnostic::FIELD_ASSIGN_TO_READONLY, {pname}, propExpr->Start());
            propExpr->SetTsType(checker->GlobalTypeError());
            return false;
        }
        auto *value = propExpr->AsProperty()->Value();
        auto *setter = ResolveOrdinarySetter(checker, method, value, propExpr);
        if (setter != nullptr && setter->Params().size() == 1U) {
            checker->ValidateSignatureAccessibility(objectType, setter, propExpr->AsProperty()->Key());
            target = setter;
            propType = setter->Params()[0]->TsType();
        }
    }

    propExpr->SetTsType(propType);

    ir::Expression *key = propExpr->AsProperty()->Key();
    key->SetTsType(propType);

    ir::Expression *value = propExpr->AsProperty()->Value();
    if (value->IsArrowFunctionExpression() && propType->IsMethodType() &&
        propType->AsMethodType()->CallSignatures().size() == 1U &&
        propType->AsMethodType()->CallSignatures().front()->Kind() != nullptr) {
        checker->Expect(value, checker->CreateArrowType(propType->AsMethodType()->CallSignatures().front()));
    } else {
        checker->Expect(value, propType);
    }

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

    if (!objectType->HasObjectFlag(ObjectFlags::INTERFACE) && !propType->IsMethodType()) {
        propExpr->AsProperty()->SetInitTarget(target);
    }
    return true;
}

struct LiteralMethod {
    util::StringView name;
    Signature const *signature;
};

static Signature const *MissingLiteralMethod(Checker *checker, ObjectType *type,
                                             std::vector<LiteralMethod> const &methods)
{
    auto implements = [&](Signature const *required) {
        return std::any_of(methods.begin(), methods.end(), [&](auto const &method) {
            return method.name == required->Function()->Id()->Name() &&
                   MethodCanOverride(checker, ResolveInferredReturnType(checker, required), method.signature);
        });
    };
    if (!type->IsInterface()) {
        for (auto *contract : checker->ValidateOverriding(type, type->GetDeclNode()->Start())) {
            for (auto *required : contract->CallSignatures()) {
                if (!implements(required)) {
                    return required;
                }
            }
        }
        return nullptr;
    }
    auto interfaces = CollectSupertypes(type);
    interfaces.push_back(type);
    for (auto *owner : interfaces) {
        if (!owner->IsInterface()) {
            continue;
        }
        for (auto const &[name, member] : owner->InstanceMethods(checker)) {
            if (member->TsType() == nullptr || !member->TsType()->IsMethodType()) {
                continue;
            }
            for (auto *required : member->TsType()->AsMethodType()->CallSignatures()) {
                // Storage implements accessors. Ordinary methods need a body in
                // the literal or one unambiguous default for this exact overload.
                if (required->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER | SignatureFlags::PRIVATE |
                                               SignatureFlags::STATIC | SignatureFlags::BRIDGE |
                                               SignatureFlags::CONSTRUCTOR) ||
                    required->Owner()->GetDeclNode() != owner->GetDeclNode() || implements(required)) {
                    continue;
                }
                auto defaults = MostSpecificInterfaceMethods(checker, Span<ObjectType const *const>(interfaces),
                                                             owner, required);
                if (defaults.size() != 1 || !IsInterfaceDefaultMethod(defaults.front().signature)) {
                    return required;
                }
            }
        }
    }
    return nullptr;
}

bool CanImplementWithFields(Checker *checker, ObjectType *type)
{
    if (!type->IsInterface()) {
        auto const &constructors = type->ConstructSignatures(checker);
        if (std::none_of(constructors.begin(), constructors.end(), [](auto *sig) { return sig->MinArgCount() == 0; })) {
            return false;
        }
    }
    return MissingLiteralMethod(checker, type, {}) == nullptr;
}

static void CheckObjectExprPropsHelper(Checker *checker, ir::ObjectExpression const *expr, ObjectType *objType,
                                       PropertySearchFlags searchFlags,
                                       std::unordered_map<util::StringView, ObjectType *> &properties,
                                       std::vector<LiteralMethod> &methods)
{
    std::unordered_set<util::StringView> initialized;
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

        varbinder::LocalVariable *lv = objType->GetProperty(checker, *propertyName, searchFlags, propExpr);
        if (lv == nullptr) {
            checker->LogError(diagnostic::UNDEFINED_PROPERTY, {objType->Name(), *propertyName}, propExpr->Start());
            propExpr->SetTsType(checker->GlobalTypeError());
            continue;
        }
        // A method can have several overloads. A field, including a callback
        // field, has only one initializer.
        if (!initialized.insert(*propertyName).second &&
            (!checker->GetTypeOfVariable(lv)->IsMethodType() || lv->TsType()->AsMethodType()->IsAccessor())) {
            checker->LogError(diagnostic::OBJ_LIT_PROPERTY_REDECLARATION, {}, propExpr->Start());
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

        if (!IsPropertyAssignable(checker, propExpr, lv, *propertyName, objType) || !propExpr->TsType()->IsMethodType()) {
            continue;
        }
        auto *body = propExpr->AsProperty()->Value()->TsType()->AsArrowType()->ArrowSignature();
        for (auto const &other : methods) {
            if (other.name != *propertyName) {
                continue;
            }
            if (VisibleParametersIdentical(checker->Relation(), other.signature, body)) {
                checker->LogError(diagnostic::FUNCTION_REDECL_BY_TYPE_SIG, {propertyName->Utf8()}, propExpr->Start());
                break;
            }
            if (other.signature->Kind() == body->Kind() &&
                RuntimeSignatureParametersIdentical(RuntimeSignature(other.signature), RuntimeSignature(body))) {
                checker->LogError(diagnostic::FUNCTION_REDECL_BY_ASM_SIG, {propertyName->Utf8()}, propExpr->Start());
                break;
            }
        }
        methods.push_back({*propertyName, body});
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

    CollectNonOptionalProperty(checker, objType, expr, propertyWithNonOptionalType);

    std::vector<LiteralMethod> methods;
    auto const &errors = checker->DiagnosticEngine().GetDiagnosticStorage(util::DiagnosticType::SEMANTIC);
    auto const before = errors.size();
    CheckObjectExprPropsHelper(checker, expr, objType, searchFlags, propertyWithNonOptionalType, methods);

    if (errors.size() == before && objType->HasObjectFlag(ObjectFlags::INTERFACE | ObjectFlags::ABSTRACT)) {
        if (auto *required = MissingLiteralMethod(checker, objType, methods)) {
            checker->LogError(diagnostic::OBJECT_LITERAL_MISSING_METHOD,
                              {required->Function()->Id()->Name(), required,
                               checker->GetContainingObjectNameFromSignature(required)},
                              expr->Start());
        }
    }

    for (const auto &[propName, ownerType] : propertyWithNonOptionalType) {
        if (objType == ownerType) {
            checker->LogError(diagnostic::OBJECT_LITERAL_NON_OPTIONAL_PROP_LOST, {propName, objType}, expr->Start());
        } else {
            checker->LogError(diagnostic::OBJECT_LITERAL_NON_OPTIONAL_PROP_OF_SUPER_LOST,
                              {propName, ownerType, objType}, expr->Start());
        }
    }
}

}  // namespace ark::es2panda::checker
