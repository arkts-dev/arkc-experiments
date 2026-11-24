/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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
#include "checker/typePrinter.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/ets/objectTypeConstants.h"
#include "checker/types/ets/stringType.h"
#include "checker/types/ets/typeParameter.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/globalTypesHolder.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/property.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/objectExpression.h"
#include "ir/opaqueTypeNode.h"  // IWYU pragma: keep; required by CreateOpaqueTypeNode instantiation.
#include "ir/statement.h"
#include "recordLowering.h"

#include <cmath>
#include <limits>

namespace ark::es2panda::compiler {

using KeyType = std::variant<int32_t, int64_t, float, double, util::StringView>;
using KeySetType = std::unordered_set<KeyType>;

static bool IsIntegralKey(KeyType const &key)
{
    return std::holds_alternative<int32_t>(key) || std::holds_alternative<int64_t>(key);
}

static bool IsFloatingKey(KeyType const &key)
{
    return std::holds_alternative<float>(key) || std::holds_alternative<double>(key);
}

static int64_t ToInt64(KeyType const &key)
{
    if (std::holds_alternative<int32_t>(key)) {
        return std::get<int32_t>(key);
    }
    return std::get<int64_t>(key);
}

static double ToDouble(KeyType const &key)
{
    if (std::holds_alternative<float>(key)) {
        return std::get<float>(key);
    }
    if (std::holds_alternative<double>(key)) {
        return std::get<double>(key);
    }
    if (std::holds_alternative<int32_t>(key)) {
        return static_cast<double>(std::get<int32_t>(key));
    }
    return static_cast<double>(std::get<int64_t>(key));
}

static bool NumericKeysEqual(KeyType const &lhs, KeyType const &rhs)
{
    if (IsIntegralKey(lhs) && IsIntegralKey(rhs)) {
        return ToInt64(lhs) == ToInt64(rhs);
    }

    if (IsFloatingKey(lhs) && IsFloatingKey(rhs)) {
        return ToDouble(lhs) == ToDouble(rhs);
    }

    auto const intVal = IsIntegralKey(lhs) ? ToInt64(lhs) : ToInt64(rhs);
    auto const floatVal = IsFloatingKey(lhs) ? ToDouble(lhs) : ToDouble(rhs);
    if (!std::isfinite(floatVal) || std::trunc(floatVal) != floatVal) {
        return false;
    }

    constexpr auto minInt64 = static_cast<double>(std::numeric_limits<int64_t>::min());
    constexpr auto maxInt64 = static_cast<double>(std::numeric_limits<int64_t>::max());
    if (floatVal < minInt64 || floatVal > maxInt64) {
        return false;
    }

    return static_cast<int64_t>(floatVal) == intVal;
}

static bool AreEquivalentKeys(KeyType const &lhs, KeyType const &rhs)
{
    if (std::holds_alternative<util::StringView>(lhs) || std::holds_alternative<util::StringView>(rhs)) {
        return lhs == rhs;
    }

    return NumericKeysEqual(lhs, rhs);
}

static bool ContainsEquivalentKey(KeySetType const &keySet, KeyType const &key)
{
    return std::any_of(keySet.cbegin(), keySet.cend(),
                       [&key](auto const &existing) { return AreEquivalentKeys(existing, key); });
}

static void AddKeyOrReportCollision(KeySetType &keySet, KeyType const &key, ir::ObjectExpression *expr,
                                    public_lib::Context *ctx)
{
    if (ContainsEquivalentKey(keySet, key)) {
        ctx->GetChecker()->LogError(diagnostic::OBJ_LIT_PROP_NAME_COLLISION, {}, expr->Start());
        return;
    }

    keySet.insert(key);
}

static std::optional<util::StringView> ComputeMemberExpressionKey(ir::Expression *key, public_lib::Context *ctx)
{
    auto *memberExpr = key->AsMemberExpression();
    util::UString stableKey(key->TsType()->AsObjectType()->Name(), ctx->Allocator());
    stableKey.Append('.');
    stableKey.Append(memberExpr->Property()->AsIdentifier()->Name());
    return stableKey.View();
}

static ir::Expression *UpdateObjectExpression(ir::ObjectExpression *expr, public_lib::Context *ctx);

bool RecordLowering::PerformForProgram(parser::Program *program)
{
    // Replace Record Object Expressions with Block Expressions
    program->Ast()->TransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *ast) -> ir::AstNode * {
            if (ast->IsObjectExpression()) {
                return UpdateObjectExpression(ast->AsObjectExpression(), ctx);
            }

            return ast;
        });

    return true;
}

static void CheckDuplicateKey(KeySetType &keySet, ir::ObjectExpression *expr, public_lib::Context *ctx)
{
    for (auto *it : expr->Properties()) {
        if (it->IsSpreadElement()) {
            // Skip spread elements - they are handled separately
            continue;
        }

        auto *prop = it->AsProperty();
        switch (prop->Key()->Type()) {
            case ir::AstNodeType::NUMBER_LITERAL: {
                auto number = prop->Key()->AsNumberLiteral()->Number();
                if (number.IsInt()) {
                    AddKeyOrReportCollision(keySet, number.GetInt(), expr, ctx);
                } else if (number.IsLong()) {
                    AddKeyOrReportCollision(keySet, number.GetLong(), expr, ctx);
                } else if (number.IsFloat()) {
                    AddKeyOrReportCollision(keySet, number.GetFloat(), expr, ctx);
                } else if (number.IsDouble()) {
                    AddKeyOrReportCollision(keySet, number.GetDouble(), expr, ctx);
                }
                break;
            }
            case ir::AstNodeType::STRING_LITERAL: {
                AddKeyOrReportCollision(keySet, prop->Key()->AsStringLiteral()->Str(), expr, ctx);
                break;
            }
            case ir::AstNodeType::MEMBER_EXPRESSION: {
                auto enumKey = ComputeMemberExpressionKey(prop->Key(), ctx);
                if (enumKey.has_value() && keySet.insert(enumKey.value()).second) {
                    continue;
                }
                ctx->GetChecker()->LogError(diagnostic::OBJ_LIT_UNKNOWN_PROP, {}, expr->Start());
                break;
            }
            default: {
                ctx->GetChecker()->LogError(diagnostic::OBJ_LIT_UNKNOWN_PROP, {}, expr->Start());
                break;
            }
        }
    }
}

// LEGACY Record-literal initialization policy. This checks literal alternatives
// in a materialized union, but does not supply a uniform total-key contract
// (a singleton literal domain does not pass through this gate). Record.$_get
// still returns V | undefined. No subtype, cast or lookup proof may rely on
// this syntax-shaped diagnostic. Retire it with the wider Record initialization
// policy; meanwhile its input must be the source key domain, not raw syntax.
// In particular String | "required" is String: the redundant literal does not
// introduce a required key. Normalization belongs to the relation query.
static void CheckLegacyLiteralKeyCompleteness(KeySetType const &keySet, ir::ObjectExpression *expr,
                                              public_lib::Context *ctx)
{
    auto const *keyType = ctx->GetChecker()->GetNormalizedType(expr->TsType()->AsObjectType()->TypeArguments().front());
    if (!keyType->IsUnionType()) {
        return;
    }
    for (auto &ct : keyType->AsUnionType()->ConstituentTypes()) {
        if (ct->IsStringLiteralType() && !ContainsEquivalentKey(keySet, ct->AsStringType()->GetValue())) {
            ctx->GetChecker()->LogError(diagnostic::OBJ_LIT_NOT_COVERING_UNION, {}, expr->Start());
        }
    }
}

static void CheckKeyType(checker::Checker *checker, checker::Type const *const keyType,
                         ir::ObjectExpression const *const expr, public_lib::Context *ctx)
{
    if (keyType->IsObjectType()) {
        if (keyType->IsStringType() || keyType->IsBuiltinNumeric() ||
            checker->Relation()->IsIdenticalTo(keyType, checker->GetGlobalTypesHolder()->GlobalNumericBuiltinType()) ||
            checker->Relation()->IsIdenticalTo(keyType, checker->GetGlobalTypesHolder()->GlobalIntegralBuiltinType()) ||
            keyType->AsObjectType()->HasObjectFlag(checker::ObjectFlags::ENUM_OBJECT)) {
            return;
        }
    }
    ctx->GetChecker()->LogError(diagnostic::OBJ_LIT_UNKNOWN_PROP, {}, expr->Start());
}

static ir::Expression *CreateBlockExpression(ir::ObjectExpression *expr, checker::Type *keyType,
                                             checker::Type *valueType, public_lib::Context *ctx);

static ir::Expression *UpdateObjectExpression(ir::ObjectExpression *expr, public_lib::Context *ctx)
{
    auto checker = ctx->GetChecker();

    if (!expr->TsType()->IsObjectType()) {
        // Unexpected preferred type
        return expr;
    }

    // Check if this is actually a Record or Map type using proper type identity checking
    auto *objType = expr->TsType()->AsObjectType();
    auto *originalBaseType = objType->GetOriginalBaseType();
    auto *globalTypes = checker->GetGlobalTypesHolder();

    if (!checker->IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalMapBuiltinType()) &&
        !checker->IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalRecordBuiltinType())) {
        // Only update object expressions for Map/Record types
        return expr;
    }

    // Access type arguments
    [[maybe_unused]] size_t constexpr numArguments = 2;
    auto const &typeArguments = expr->TsType()->AsObjectType()->TypeArguments();
    ES2PANDA_ASSERT(typeArguments.size() == numArguments);

    auto const *keyType = typeArguments[0];
    if (keyType->IsTypeParameter()) {
        keyType = keyType->AsTypeParameter()->GetConstraintType();
    }

    // check keys correctness
    if (keyType->IsUnionType()) {
        for (auto const *const ct : keyType->AsUnionType()->ConstituentTypes()) {
            CheckKeyType(checker, ct, expr, ctx);
        }
    } else {
        CheckKeyType(checker, keyType, expr, ctx);
    }

    KeySetType keySet;
    CheckDuplicateKey(keySet, expr, ctx);
    CheckLegacyLiteralKeyCompleteness(keySet, expr, ctx);

    auto *const scope = NearestScope(expr);
    checker::SavedCheckerContext scc {checker, checker::CheckerStatus::IGNORE_VISIBILITY};
    auto expressionCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);

    // Create Block Expression
    auto block = CreateBlockExpression(expr, typeArguments[0], typeArguments[1], ctx);
    ES2PANDA_ASSERT(block != nullptr);
    block->SetParent(expr->Parent());

    // Run checks
    ScopesInitPhase::RunExternalNode(block, ctx->GetChecker()->Binder());
    checker->Binder()->ResolveReferencesForScope(block, NearestScope(block));
    checker->Analyzer().CheckNode(block);

    // Replace Object Expression with Block Expression
    return block;
}

static ir::Expression *CreateBlockExpression(ir::ObjectExpression *expr, checker::Type *keyType,
                                             checker::Type *valueType, public_lib::Context *ctx)
{
    /* This function will create block expression in the following format
     *
     * let map = new Map<key_type, value_type>();
     * map.set(k1, v1)
     * map.set(k2, v2)
     * ...
     * // For spread elements:
     * let spread_src_ = spread_expr;
     * spread_src_.forEach((value, key) => { map.set(key, value); });
     * map
     */

    auto *allocator = ctx->Allocator();
    auto *parser = ctx->parser;
    auto *checker = ctx->GetChecker();

    // Initialize map with provided type arguments
    auto *ident = Gensym(ctx);

    // Determine container type using proper type checking
    auto *objType = expr->TsType()->AsObjectType();
    auto *originalBaseType = objType->GetOriginalBaseType();
    auto *globalTypes = checker->GetGlobalTypesHolder();

    std::string containerType;
    if (checker->IsTypeIdenticalTo(originalBaseType, globalTypes->GlobalMapBuiltinType())) {
        containerType = "Map";
    } else {
        containerType = "Record";
    }

    ArenaVector<ir::Statement *> statements(ctx->allocator->Adapter());
    auto &properties = expr->Properties();

    const std::string createSrc =
        "let @@I1 = new " + containerType + "<" + checker::TypePrinter::ToString(keyType) + "," + "@@T2" + ">()";
    statements.push_back(ctx->parser->CreateFormattedStatements(createSrc, ident, valueType).front());

    // Build statements from properties
    for (const auto &property : properties) {
        if (property->IsSpreadElement()) {
            auto *spreadArg = property->AsSpreadElement()->Argument();
            const auto tempSource = Gensym(ctx);

            statements.push_back(parser->CreateFormattedStatement("let @@I1 = @@E2;", tempSource, spreadArg));

            std::vector<ir::AstNode *> forEachArgs;
            std::stringstream forEachStream;

            forEachStream << "@@I1.forEach((value, key) => { @@I2.set(key, value); });";
            forEachArgs.push_back(tempSource->Clone(allocator, nullptr));
            forEachArgs.push_back(ident->Clone(allocator, nullptr));

            statements.push_back(parser->CreateFormattedStatement(forEachStream.str(), forEachArgs));
        } else {
            // Handle regular properties
            statements.push_back(
                parser->CreateFormattedStatement("@@I1.set(@@E2, @@E3)", ident->Clone(ctx->allocator, nullptr),
                                                 property->AsProperty()->Key(), property->AsProperty()->Value()));
        }
    }
    statements.push_back(parser->CreateFormattedStatement("@@I1", ident->Clone(ctx->allocator, nullptr)));

    // Create Block Expression
    auto block = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    return block;
}

}  // namespace ark::es2panda::compiler
