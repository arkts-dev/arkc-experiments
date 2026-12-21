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
#include "checker/semanticAnalyzerHelpers.h"
#include "compiler/lowering/scopesInit/scopesInitPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/callExpression.h"
#include "ir/expressions/chainExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsNonNullExpression.h"
#include "optionalLowering.h"
#include "parser/parser.h"
#include "util/plugin.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

std::string_view OptionalLowering::Name() const
{
    return "OptionalLowering";
}

static ir::AstNode *LowerOptionalExpr(public_lib::Context *ctx, ir::Expression *const expr,
                                      ir::ChainExpression *const chain)
{
    ES2PANDA_ASSERT(expr->IsMemberExpression() || expr->IsCallExpression());

    auto *const allocator = ctx->allocator;
    auto *const parser = ctx->parser;
    auto *const varbinder = ctx->parserProgram->Binder();

    auto expressionCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, NearestScope(expr));

    auto *ident = Gensym(ctx);
    ir::Expression *source =
        expr->IsMemberExpression() ? expr->AsMemberExpression()->Object() : expr->AsCallExpression()->Callee();

    auto *sequenceExpr = parser->CreateFormattedExpression("let @@I1 = 0; @@I2 == null ? undefined : 0", ident,
                                                           ident->Clone(allocator, nullptr));

    sequenceExpr->SetParent(chain->Parent());
    SetSourceRangesRecursively(sequenceExpr, chain->Range());
    auto const &stmts = sequenceExpr->AsBlockExpression()->Statements();
    // Only generated syntax inherits the chain's range. Diagnostics inside
    // the receiver and selector must point to the original operand.
    stmts[0]->AsVariableDeclaration()->Declarators().front()->SetInit(source);
    ScopesInitPhase::RunExternalNode(sequenceExpr, varbinder);
    stmts[1]->AsExpressionStatement()->GetExpression()->AsConditionalExpression()->SetAlternate(chain);

    auto *identClone = ident->Clone(allocator, nullptr);
    expr->IsMemberExpression() ? expr->AsMemberExpression()->SetObject(identClone)
                               : expr->AsCallExpression()->SetCallee(identClone);

    return sequenceExpr;
}

static ir::Expression *FindOptionalInChain(ir::Expression *expr)
{
    if (expr->IsMemberExpression()) {
        auto typed = expr->AsMemberExpression();
        return typed->IsOptional() ? typed : FindOptionalInChain(typed->Object());
    }
    if (expr->IsCallExpression()) {
        auto typed = expr->AsCallExpression();
        return typed->IsOptional() ? typed : FindOptionalInChain(typed->Callee());
    }
    if (expr->IsTSNonNullExpression()) {
        return FindOptionalInChain(expr->AsTSNonNullExpression()->Expr());
    }
    ES2PANDA_UNREACHABLE();
}

static ir::AstNode *LowerChain(public_lib::Context *ctx, ir::ChainExpression *const chain)
{
    auto *optional = FindOptionalInChain(chain->GetExpression());
    if (optional->IsMemberExpression()) {
        auto *expr = optional->AsMemberExpression();
        ES2PANDA_ASSERT(expr->IsOptional());
        expr->ClearOptional();
        return LowerOptionalExpr(ctx, expr, chain);
    }

    if (optional->IsCallExpression()) {
        auto *expr = optional->AsCallExpression();
        ES2PANDA_ASSERT(expr->IsOptional());
        expr->ClearOptional();
        return LowerOptionalExpr(ctx, expr, chain);
    }

    ES2PANDA_UNREACHABLE();
}

bool OptionalLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *const node) -> ir::AstNode * {
            if (node->IsChainExpression()) {
                return RefineSourceRanges(LowerChain(ctx, node->AsChainExpression()));
            }
            return node;
        });

    return true;
}

bool OptionalLowering::PostconditionForProgram(const parser::Program *program)
{
    return !program->Ast()->IsAnyChild([](const ir::AstNode *node) {
        return (node->IsMemberExpression() && node->AsMemberExpression()->IsOptional()) ||
               (node->IsCallExpression() && node->AsCallExpression()->IsOptional());
    });
}

bool LowerCheckedOptionalChains::PerformForProgram(parser::Program *program)
{
    // LEGACY: the checked AST exposed to native clients contains bound
    // selectors only. Plugin-free compiler invocations consume the checked
    // chain directly when building typed bodies.
    auto const *plugins = Context()->plugins;
    if (plugins != nullptr && plugins->empty()) {
        return true;
    }
    auto *checker = Context()->GetChecker();
    program->Ast()->TransformChildrenRecursivelyPreorder([checker](ir::AstNode *node) -> ir::AstNode * {
        if (!node->IsConditionalExpression()) {
            return node;
        }
        auto *conditional = node->AsConditionalExpression();
        if (!conditional->Alternate()->IsChainExpression()) {
            return node;
        }
        auto *chain = conditional->Alternate()->AsChainExpression();
        // A chain with no receiver was never bound to a member or call signature.
        // The enclosing temporary still evaluates its initializer exactly once.
        if (checker::TryResolveConditionalTestValue(checker, conditional->Test()) == true) {
            auto *result = conditional->Consequent();
            result->SetParent(conditional->Parent());
            return result;
        }
        conditional->SetAlternate(chain->GetExpression());
        return conditional;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
