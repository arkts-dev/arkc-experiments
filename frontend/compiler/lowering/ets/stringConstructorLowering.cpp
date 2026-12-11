/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
#include "checker/types/ets/arrayType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/stringConstructorLowering.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expression.h"
#include "ir/expressions/literals/stringLiteral.h"
#include "ir/opaqueTypeNode.h"
#include "parser/parser.h"
#include "varbinder/binder.h"
#include "varbinder/scope.h"

namespace ark::es2panda::compiler {

// NOLINTBEGIN(modernize-avoid-c-arrays)
static constexpr char const FORMAT_CHECK_NULL_EXPRESSION[] =
    "let @@I1 = (@@E2);"
    "(@@I3 === null ? \"null\" : (@@I4 as Object).toString())";

static constexpr char const FORMAT_CHECK_UNDEFINED_EXPRESSION[] =
    "let @@I1 = (@@E2);"
    "(@@I3 === undefined ? \"undefined\" : (@@I4 as Object).toString())";

static constexpr char const FORMAT_CHECK_NULLISH_EXPRESSION[] =
    "let @@I1 = (@@E2);"
    "(@@I3 instanceof null ? \"null\" : (@@I4 instanceof undefined ? \"undefined\" : (@@I5 as Object).toString()))";

static constexpr char const FORMAT_TO_STRING_EXPRESSION[] = "((@@E1 as Object).toString())";

static constexpr char const FORMAT_TO_STRING_PRIMITIVE_EXPRESSION[] = "@@E1.toString(@@E2)";
// NOLINTEND(modernize-avoid-c-arrays)

static bool IsBuiltinStringConstruction(public_lib::Context *const ctx,
                                        const ir::NewClassInstanceExpression *newClassInstExpr)
{
    auto *checker = ctx->GetChecker();
    auto *constructedType = newClassInstExpr->GetTypeRef()->TsType();
    return constructedType != nullptr &&
           checker->Relation()->IsIdenticalTo(constructedType, checker->GlobalBuiltinStringType());
}

static bool IsBuiltinStringCopyConstructor(public_lib::Context *const ctx, checker::Signature const *signature)
{
    ES2PANDA_ASSERT(signature != nullptr);
    auto *checker = ctx->GetChecker();
    return signature->Params().size() == 1 &&
           checker->Relation()->IsIdenticalTo(signature->Params()[0]->TsType(), checker->GlobalBuiltinStringType());
}

static bool IsBuiltinStringCharArrayConstructor(checker::Signature const *signature, bool valueArray)
{
    ES2PANDA_ASSERT(signature != nullptr);
    if (signature->Params().size() != 1) {
        return false;
    }

    auto *paramType = signature->Params()[0]->TsType();
    if (!paramType->IsArrayType()) {
        return false;
    }
    if (!paramType->AsArrayType()->ElementType()->IsBoxedCharType()) {
        return false;
    }
    return paramType->AsArrayType()->IsValueArray() == valueArray;
}

static bool IsBuiltinStringCharValueArrayConstructor(checker::Signature const *signature)
{
    return IsBuiltinStringCharArrayConstructor(signature, true);
}

static bool IsBuiltinStringCharFixedArrayConstructor(checker::Signature const *signature)
{
    return IsBuiltinStringCharArrayConstructor(signature, false);
}

static ir::Expression *ReplaceConstructorNullish(public_lib::Context *const ctx,
                                                 ir::NewClassInstanceExpression *newClassInstExpr)
{
    auto *checker = ctx->GetChecker();
    auto *parser = ctx->parser;

    auto *arg = newClassInstExpr->GetArguments()[0];
    auto *argType = arg->TsType();

    // For the case when the constructor parameter is "null" or "undefined"
    if (argType->IsNullType() || argType->IsUndefinedType()) {
        auto *literal = argType->IsNullType() ? ctx->AllocNode<ir::StringLiteral>("null")
                                              : ctx->AllocNode<ir::StringLiteral>("undefined");
        ES2PANDA_ASSERT(literal != nullptr);
        literal->SetParent(newClassInstExpr->Parent());

        // Run checker
        checker->Analyzer().CheckNode(literal);
        return literal;
    }

    // Enter to the old scope
    auto *scope = NearestScope(newClassInstExpr);
    auto exprCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);

    // Generate temporary variable
    auto const tmpIdentName = GenName(ctx);

    // Create BlockExpression
    ir::Expression *blockExpr = nullptr;
    if (argType->IsObjectType() && argType->AsObjectType()->IsBoxedPrimitive()) {
        blockExpr = parser->CreateFormattedExpression(FORMAT_TO_STRING_PRIMITIVE_EXPRESSION,
                                                      checker::TypePrinter::ToString(argType), arg);
    } else if (!checker->Relation()->IsDisjointFromNull(argType) &&
               checker->Relation()->IsDisjointFromUndefined(argType)) {
        blockExpr = parser->CreateFormattedExpression(FORMAT_CHECK_NULL_EXPRESSION, tmpIdentName, arg, tmpIdentName,
                                                      tmpIdentName);
    } else if (!checker->Relation()->IsDisjointFromUndefined(argType) &&
               checker->Relation()->IsDisjointFromNull(argType)) {
        blockExpr = parser->CreateFormattedExpression(FORMAT_CHECK_UNDEFINED_EXPRESSION, tmpIdentName, arg,
                                                      tmpIdentName, tmpIdentName);
    } else if (!checker->Relation()->IsDisjointFromNullish(argType)) {
        blockExpr = parser->CreateFormattedExpression(FORMAT_CHECK_NULLISH_EXPRESSION, tmpIdentName, arg, tmpIdentName,
                                                      tmpIdentName, tmpIdentName);
    } else {
        blockExpr = parser->CreateFormattedExpression(FORMAT_TO_STRING_EXPRESSION, arg);
    }

    blockExpr->SetParent(newClassInstExpr->Parent());

    // Run Binder for new BlockExpression
    ScopesInitPhase::RunExternalNode(blockExpr, checker->Binder());
    checker->Binder()->ResolveReferencesForScope(blockExpr, NearestScope(blockExpr));

    // Run checker
    checker->Analyzer().CheckNode(blockExpr);
    return blockExpr;
}

static ir::Expression *ReplaceConstructorFixedArray(public_lib::Context *const ctx,
                                                    ir::NewClassInstanceExpression *newClassInstExpr)
{
    auto *checker = ctx->GetChecker();
    auto *parser = ctx->parser;

    auto *arg = newClassInstExpr->GetArguments()[0];
    auto *allocator = checker->Allocator();
    auto *argTypeNode = checker->AllocNode<ir::OpaqueTypeNode>(arg->TsType(), allocator);
    auto *convertedArg = parser->CreateFormattedExpression(
        "@@I1.toValueArray(@@E2 as @@T3)", ArkruntimeImportName("stub", allocator), arg, argTypeNode);
    auto *newExpr = parser->CreateFormattedExpression("new String(@@E1)", convertedArg);
    newExpr->SetParent(newClassInstExpr->Parent());
    auto *scope = NearestScope(newClassInstExpr);
    auto exprCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), scope);
    ScopesInitPhase::RunExternalNode(newExpr, checker->Binder());
    checker->Binder()->ResolveReferencesForScope(newExpr, NearestScope(newExpr));
    checker->Analyzer().CheckNode(newExpr);
    return newExpr;
}

static ir::Expression *ReplaceStringConstructor(public_lib::Context *const ctx,
                                                ir::NewClassInstanceExpression *newClassInstExpr)
{
    // Skip non-string constructors and invalid signatures.
    const auto *signature = newClassInstExpr->Signature();
    if (!IsBuiltinStringConstruction(ctx, newClassInstExpr) || signature == nullptr) {
        return newClassInstExpr;
    }

    if (IsBuiltinStringCopyConstructor(ctx, signature)) {
        auto *arg = newClassInstExpr->GetArguments()[0];
        arg->SetParent(newClassInstExpr->Parent());
        return arg;
    }

    if (IsBuiltinStringCharFixedArrayConstructor(signature)) {
        return ReplaceConstructorFixedArray(ctx, newClassInstExpr);
    }

    if (IsBuiltinStringCharValueArrayConstructor(signature)) {
        return newClassInstExpr;
    }

    if (signature->Params().size() == 1) {
        return ReplaceConstructorNullish(ctx, newClassInstExpr);
    }

    return newClassInstExpr;
}

bool StringConstructorLowering::PerformForProgram(parser::Program *const program)
{
    program->Ast()->TransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *ast) -> ir::AstNode * {
            if (ast->IsNewClassInstanceExpression()) {
                return ReplaceStringConstructor(ctx, ast->AsNewClassInstanceExpression());
            }

            return ast;
        });

    return true;
}

}  // namespace ark::es2panda::compiler
