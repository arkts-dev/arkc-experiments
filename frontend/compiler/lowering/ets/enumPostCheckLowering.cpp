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

#include "ir/expressions/literals/numberLiteral.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/astNodeFlags.h"
#include "ir/ets/typeReference.h"
#include "ir/ets/typeReferencePart.h"
#include "ir/expression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statement.h"
#include "ir/statements/switchStatement.h"
#include "enumPostCheckLowering.h"
#include <functional>
#include <sstream>
#include <string>
#include "checker/checker.h"
#include "checker/typeCreation.h"
#include "checker/types/type.h"
#include "checker/types/ets/enumType.h"
#include "checker/types/ets/functionType.h"
#include "checker/types/signature.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/expressions/identifier.h"
#include "ir/statements/ifStatement.h"
#include "ir/ts/tsAsExpression.h"
#include "libarkbase/macros.h"
#include "parser/parser.h"
#include "util.h"
#include "util/ustring.h"
#include "varbinder/binder.h"
#include "varbinder/variable.h"

namespace ark::es2panda::compiler {

static std::string TypeToString(checker::Type *type)
{
    std::stringstream ss;
    type->ToString(ss);
    return ss.str();
}

static util::StringView TypeAnnotationToString(ir::TypeReference *typeAnnotation, public_lib::Context *ctx)
{
    std::stringstream ss;
    std::function<void(ir::AstNode *)> typeAnnoToStringImpl = [&ss, &typeAnnoToStringImpl](ir::AstNode *node) -> void {
        if (node->IsIdentifier()) {
            ss << node->AsIdentifier()->ToString() << ".";
        }
        node->Iterate(typeAnnoToStringImpl);
    };
    typeAnnotation->Iterate(typeAnnoToStringImpl);
    std::string res = ss.str();
    res.erase(res.size() - 1);
    return util::UString {res, ctx->Allocator()}.View();
}

static bool IsValidEnumCasting(checker::Type *type, EnumCastType castType)
{
    switch (castType) {
        case EnumCastType::NONE: {
            return false;
        }
        case EnumCastType::CAST_TO_STRING: {
            return type->IsStringEnumType();
        }
        case EnumCastType::CAST_TO_INT:
        case EnumCastType::CAST_TO_LONG:
        case EnumCastType::CAST_TO_DOUBLE:
        case EnumCastType::CAST_TO_FLOAT:
        case EnumCastType::CAST_TO_BYTE:
        case EnumCastType::CAST_TO_SHORT: {
            return type->IsNumericEnumType();
        }
        case EnumCastType::CAST_TO_NUMERIC_ENUM:
        case EnumCastType::CAST_TO_STRING_ENUM: {
            return true;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

static EnumCastType NeedHandleEnumCasting(ir::TSAsExpression *node)
{
    auto type = node->TsType();
    EnumCastType castType = EnumCastType::NONE;
    if (type == nullptr) {
        return castType;
    }
    if (type->IsStringType()) {
        castType = EnumCastType::CAST_TO_STRING;
    } else if (type->HasTypeFlag(checker::TypeFlag::NUMERIC) || type->IsBuiltinNumeric()) {
        castType = EnumCastType::CAST_TO_INT;
    } else if (type->IsEnumType()) {
        castType = type->IsNumericEnumType() ? EnumCastType::CAST_TO_NUMERIC_ENUM : EnumCastType::CAST_TO_STRING_ENUM;
    } else {
        return castType;
    }
    auto expr = node->Expr();
    if (expr->TsType()->IsUnionType()) {
        for (auto *ct : expr->TsType()->AsUnionType()->ConstituentTypes()) {
            if (ct->IsEnumType() && IsValidEnumCasting(ct, castType)) {
                return castType;
            }
        }
    }
    return IsValidEnumCasting(expr->TsType(), castType) ? castType : EnumCastType::NONE;
}

static ir::CallExpression *CallStaticEnumMethod(public_lib::Context *ctx, parser::Parser *parser,
                                                std::string_view className, std::string_view methodName,
                                                ir::Expression *argument)
{
    auto classId = parser->CreateExpression(className);
    auto methodId = ctx->AllocNode<ir::Identifier>(methodName, ctx->Allocator());
    auto callee = ctx->AllocNode<ir::MemberExpression>(classId, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                       false, false);
    ArenaVector<ir::Expression *> callArguments({argument}, ctx->Allocator()->Adapter());
    return ctx->AllocNode<ir::CallExpression>(callee, std::move(callArguments), nullptr, false);
}

static ir::CallExpression *CallInstanceEnumMethod(public_lib::Context *ctx, std::string_view methodName,
                                                  ir::Expression *thisArg)
{
    auto methodId = ctx->AllocNode<ir::Identifier>(methodName, ctx->Allocator());
    auto callee = ctx->AllocNode<ir::MemberExpression>(thisArg, methodId, ir::MemberExpressionKind::PROPERTY_ACCESS,
                                                       false, false);

    ArenaVector<ir::Expression *> callArguments({}, ctx->Allocator()->Adapter());
    auto callExpr = ctx->AllocNode<ir::CallExpression>(callee, std::move(callArguments), nullptr, false);
    callExpr->SetRange(thisArg->Range());
    return callExpr;
}

static ir::CallExpression *CreateCallInstanceEnumExpression(public_lib::Context *ctx, ir::AstNode *const node,
                                                            std::string_view methodName)
{
    ES2PANDA_ASSERT(node->IsExpression());
    auto expr = node->AsExpression();
    auto parent = expr->Parent();

    auto *callExpr = CallInstanceEnumMethod(ctx, methodName, expr);
    callExpr->SetParent(parent);

    auto *enumType = expr->TsType()->AsEnumType();
    auto *methodVar = enumType->GetProperty(ctx->GetChecker(), util::StringView(methodName),
                                            checker::PropertySearchFlags::SEARCH_INSTANCE_METHOD |
                                                checker::PropertySearchFlags::SEARCH_IN_BASE |
                                                checker::PropertySearchFlags::DISALLOW_SYNTHETIC_METHOD_CREATION);
    ES2PANDA_ASSERT(methodVar != nullptr);
    auto *methodType = methodVar->TsType()->AsFunctionType();
    ES2PANDA_ASSERT(methodType->CallSignatures().size() == 1);
    auto *signature = methodType->CallSignatures().front();
    ES2PANDA_ASSERT(signature->Params().empty() && signature->RestVar() == nullptr);

    auto *callee = callExpr->Callee()->AsMemberExpression();
    callee->SetPropVar(methodVar);
    callee->SetTsType(methodType);
    callee->SetObjectType(enumType);
    callExpr->SetSignature(signature);
    callExpr->SetTsType(signature->ReturnType());
    callExpr->SetUncheckedType(ctx->GetChecker()->GuaranteedTypeForUncheckedCallReturn(signature));
    return callExpr;
}

[[nodiscard]] static ir::TypeReference *MakeTypeReference(public_lib::Context *ctx, const std::string &name)
{
    auto allocator = ctx->Allocator();
    auto *const ident = ctx->AllocNode<ir::Identifier>(util::UString(name, allocator).View(), allocator);
    auto *const referencePart = ctx->AllocNode<ir::TypeReferencePart>(ident, allocator);
    return ctx->AllocNode<ir::TypeReference>(referencePart, allocator);
}

static ir::IfStatement *CreateEnumIfStatement(public_lib::Context *ctx, ir::Identifier *ident,
                                              const std::string &enumName, ir::Statement *consequent)
{
    auto enumType = MakeTypeReference(ctx, enumName);
    auto clonedIdent = ident->Clone(ctx->Allocator(), nullptr);
    auto ifTestExpr = ctx->AllocNode<ir::BinaryExpression>(clonedIdent, enumType, lexer::TokenType::KEYW_INSTANCEOF);
    return ctx->AllocNode<ir::IfStatement>(ifTestExpr, consequent, nullptr);
}

ir::Statement *EnumPostCheckLoweringPhase::CreateStatement(const std::string &src, ir::Expression *ident,
                                                           ir::Expression *init)
{
    std::vector<ir::AstNode *> nodes;
    if (ident != nullptr) {
        nodes.push_back(ident->Clone(Context()->Allocator(), nullptr));
    }

    if (init != nullptr) {
        nodes.push_back(init->Clone(Context()->Allocator(), nullptr));
    }

    auto statements = parser_->CreateFormattedStatements(src, nodes);
    if (!statements.empty()) {
        return *statements.begin();
    }

    return nullptr;
}

ir::Expression *EnumPostCheckLoweringPhase::HandleEnumTypeCasting(checker::Type *type, ir::Expression *expr,
                                                                  ir::TSAsExpression *tsAsExpr)
{
    ir::Expression *transformedExpr = nullptr;
    // Generate fromValue call;
    if (type->IsEnumType()) {
        auto exprType = expr->TsType();
        if (exprType->IsEnumType() || exprType->IsAnyType() ||
            (exprType->IsObjectType() && exprType->AsObjectType()->IsGlobalObjectType())) {
            return expr;
        }
        auto name = TypeAnnotationToString(tsAsExpr->TypeAnnotation()->AsTypeReference(), Context());
        transformedExpr = GenerateFromValueCall(expr, name);
    } else {
        transformedExpr = CallInstanceEnumMethod(Context(), checker::EnumType::VALUE_OF_METHOD_NAME, expr);
    }
    transformedExpr->SetRange(expr->Range());
    transformedExpr->SetParent(expr->Parent());
    return transformedExpr;
}

// CC-OFFNXT(huge_method,G.FUD.05)
void EnumPostCheckLoweringPhase::CreateStatementForUnionConstituentType(EnumCastType castType, ir::Identifier *ident,
                                                                        checker::Type *type,
                                                                        ir::TSAsExpression *tsAsExpr,
                                                                        ArenaVector<ir::Statement *> &statements)
{
    auto createInstanceOfStatement = [this, &statements, &ident, &type](ir::Expression *callExpr) {
        auto consequent = CreateStatement("@@I1 = @@E2;", ident, callExpr);
        auto ifStatement = CreateEnumIfStatement(Context(), ident, TypeToString(type), consequent);
        auto prevStatement = statements.back();
        if (prevStatement != nullptr && prevStatement->IsIfStatement()) {
            prevStatement->AsIfStatement()->SetAlternate(ifStatement);
        }
        statements.push_back(ifStatement);
    };
    switch (castType) {
        case EnumCastType::CAST_TO_STRING: {
            if (type->IsStringEnumType()) {
                auto callExpr = CallInstanceEnumMethod(Context(), checker::EnumType::VALUE_OF_METHOD_NAME,
                                                       ident->Clone(Context()->Allocator(), nullptr)->AsExpression());
                callExpr->SetRange(tsAsExpr->Expr()->Range());
                createInstanceOfStatement(callExpr);
            }
            break;
        }
        case EnumCastType::CAST_TO_INT: {
            if (type->IsNumericEnumType()) {
                auto callExpr = CallInstanceEnumMethod(Context(), checker::EnumType::VALUE_OF_METHOD_NAME,
                                                       ident->Clone(Context()->Allocator(), nullptr)->AsExpression());
                callExpr->SetRange(tsAsExpr->Expr()->Range());
                createInstanceOfStatement(callExpr);
            }
            break;
        }
        case EnumCastType::CAST_TO_NUMERIC_ENUM: {
            // int and Boxed Int can be casted to int enum
            if (type->IsIntType() ||
                (type->IsObjectType() && type->AsObjectType()->HasObjectFlag(checker::ObjectFlags::BUILTIN_INT))) {
                auto name = TypeAnnotationToString(tsAsExpr->TypeAnnotation()->AsTypeReference(), Context());
                auto callExpr =
                    GenerateFromValueCall(ident->Clone(Context()->Allocator(), nullptr)->AsExpression(), name);
                callExpr->SetRange(tsAsExpr->Expr()->Range());
                createInstanceOfStatement(callExpr);
            }
            break;
        }
        case EnumCastType::CAST_TO_STRING_ENUM: {
            if (type->IsStringType()) {
                auto name = TypeAnnotationToString(tsAsExpr->TypeAnnotation()->AsTypeReference(), Context());
                auto callExpr =
                    GenerateFromValueCall(ident->Clone(Context()->Allocator(), nullptr)->AsExpression(), name);
                callExpr->SetRange(tsAsExpr->Expr()->Range());
                createInstanceOfStatement(callExpr);
            }
            break;
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

ir::Expression *EnumPostCheckLoweringPhase::HandleUnionTypeForCalls(checker::UnionType *unionType, ir::Expression *expr,
                                                                    ir::TSAsExpression *tsAsExpr, EnumCastType castType)
{
    /*
     * For given union type:  number | string | Enum | otherTypes, this method generate instanceof trees to ensuring
     * all union constituent types are handled correctly with enum related casting.
     */
    auto *const allocator = Context()->Allocator();
    auto *genSymIdent = Gensym(Context());
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    const std::string createSrc = "let @@I1 = @@E2";
    statements.push_back(CreateStatement(createSrc, genSymIdent, expr));
    for (auto type : unionType->ConstituentTypes()) {
        CreateStatementForUnionConstituentType(castType, genSymIdent, type, tsAsExpr, statements);
    }
    statements.push_back(CreateStatement("@@I1", genSymIdent, nullptr));
    auto block = Context()->AllocNode<ir::BlockExpression>(std::move(statements));
    return block;
}

ir::AstNode *EnumPostCheckLoweringPhase::GenerateEnumCasting(ir::TSAsExpression *node, EnumCastType castType)
{
    auto expr = node->Expr();
    if (expr->TsType()->IsUnionType()) {
        auto newExpr = HandleUnionTypeForCalls(expr->TsType()->AsUnionType(), node->Expr(), node, castType);
        node->SetExpr(newExpr);
    } else {
        auto newExpr = HandleEnumTypeCasting(node->TsType(), node->Expr(), node);
        node->SetExpr(newExpr);
    }
    node->SetTsType(nullptr);
    auto *scope = NearestScope(node);
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder_, scope);
    CheckLoweredNode(varbinder_, checker_, node);
    return node;
}

static auto *InlineValueOf(ir::MemberExpression *enumMemberRef, ArenaAllocator *allocator)
{
    auto key = enumMemberRef->Property()->AsIdentifier()->Name().Utf8();
    auto enumType = enumMemberRef->TsType()->AsEnumType();
    auto ord = enumType->GetOrdinalFromMemberName(key);
    auto origLiteral = enumType->GetValueLiteralFromOrdinal(ord);
    auto literal = origLiteral->Clone(allocator, enumMemberRef->Parent())->AsExpression();
    literal->SetTsType(enumType->Underlying());
    literal->SetRange(enumMemberRef->Range());
    if (literal->IsNumberLiteral()) {
        literal->AsNumberLiteral()->SetNarrowingBlocked();
    }
    return literal;
}

static void UpdateConditionalValueType(checker::Checker *checker, ir::AstNode *parent, checker::Type *source,
                                       checker::Type *target)
{
    if (!parent->IsConditionalExpression()) {
        return;
    }
    auto *conditional = parent->AsConditionalExpression();
    auto *type = conditional->TsType();
    if (type == source) {
        conditional->SetTsType(target);
        conditional->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    } else if (type->IsUnionType()) {
        std::vector<checker::Type *> constituents;
        for (auto *part : type->AsUnionType()->ConstituentTypes()) {
            constituents.push_back(part == source ? target : part);
        }
        conditional->SetTsType(checker::CreateUnionType(checker, std::move(constituents)));
    }
}

ir::AstNode *EnumPostCheckLoweringPhase::GenerateValueOfCall(ir::AstNode *const node)
{
    node->RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    if (!node->IsExpression()) {
        return node;
    }
    // NOTE: temporary workaround
    // Need to find out why ParameterExpression has GENERATE_VALUE_OF flag
    // Need to be refactored after complete rework on overload resolution
    if (node->IsParameterExpression()) {
        return node;
    }
    if (node->AsExpression()->TsType()->IsTypeError()) {
        return node;
    }
    auto *enumNode = node->AsExpression()->TsType()->AsEnumType();

    auto *parent = node->Parent();
    ir::Expression *value =
        enumNode->NodeIsEnumLiteral(node->AsExpression()) && enumNode->EnumAnnotedType() == nullptr
            ? InlineValueOf(node->AsMemberExpression(), Context()->Allocator())
            : CreateCallInstanceEnumExpression(Context(), node, checker::EnumType::VALUE_OF_METHOD_NAME);
    UpdateConditionalValueType(checker_, parent, enumNode, value->TsType());
    return value;
}

ir::Expression *EnumPostCheckLoweringPhase::GenerateFromValueCall(ir::Expression *const node, util::StringView name)
{
    auto *callExpr =
        CallStaticEnumMethod(Context(), parser_, name.Utf8(), checker::EnumType::FROM_VALUE_METHOD_NAME, node);
    callExpr->SetRange(node->Range());
    return callExpr;
}

ir::SwitchStatement *EnumPostCheckLoweringPhase::GenerateGetOrdinalCallForSwitch(ir::SwitchStatement *const node)
{
    auto *discrminant =
        CreateCallInstanceEnumExpression(Context(), node->Discriminant(), checker::EnumType::GET_ORDINAL_METHOD_NAME);
    node->SetDiscriminant(discrminant);

    for (auto *ele : node->Cases()) {
        // Default case will not handle.
        if (ele->Test() == nullptr) {
            continue;
        }
        auto *newTest =
            CreateCallInstanceEnumExpression(Context(), ele->Test(), checker::EnumType::GET_ORDINAL_METHOD_NAME);
        ele->SetTest(newTest);
    }
    return node;
}

ir::AstNode *EnumPostCheckLoweringPhase::BuildEnumCasting(ir::AstNode *const node)
{
    auto castFlag = NeedHandleEnumCasting(node->AsTSAsExpression());
    if (castFlag == EnumCastType::NONE) {
        return node;
    }
    return GenerateEnumCasting(node->AsTSAsExpression(), castFlag);
};

bool EnumPostCheckLoweringPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder(
        // clang-format off
        [this](ir::AstNode *const node) -> ir::AstNode* {
            if (node->HasAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF)) {
                auto newNode = node;
                if (node->IsTSAsExpression()) {
                    newNode = BuildEnumCasting(newNode);
                }
                return GenerateValueOfCall(newNode);
            }
            if (node->IsTSAsExpression()) {
                return BuildEnumCasting(node);
            }
            if (node->IsSwitchStatement() && (node->AsSwitchStatement()->Discriminant()->TsType() != nullptr) &&
                node->AsSwitchStatement()->Discriminant()->TsType()->IsEnumType()) {
                return GenerateGetOrdinalCallForSwitch(node->AsSwitchStatement());
            }
            return node;
        });
    // clang-format on
    return true;
}

}  // namespace ark::es2panda::compiler
