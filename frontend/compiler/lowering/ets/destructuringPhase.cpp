/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
#include "compiler/lowering/ets/destructuringPhase.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/ets/destructuring.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "ir/statement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "util/helpers.h"

namespace ark::es2panda::compiler {

static ir::AstNode *ProcessAssignmentExpression(public_lib::Context *ctx, ir::AssignmentExpression *assignmentExpr)
{
    auto *allocator = ctx->allocator;
    auto checker = ctx->GetChecker();
    auto *parser = ctx->parser;
    auto varBinder = checker->Binder();

    if (!assignmentExpr->Left()->IsDestructuring()) {
        return assignmentExpr;
    }

    auto blockStmt = ArenaVector<ir::Statement *>(allocator->Adapter());
    auto *rhsArrayExp = Gensym(ctx);
    auto *temporary =
        ctx->AllocNode<ir::VariableDeclarator>(ir::VariableDeclaratorFlag::LET, rhsArrayExp->Clone(allocator, nullptr));
    ArenaVector<ir::VariableDeclarator *> declarators(allocator->Adapter());
    declarators.push_back(temporary);
    blockStmt.push_back(ctx->AllocNode<ir::VariableDeclaration>(ir::VariableDeclaration::VariableDeclarationKind::LET,
                                                                allocator, std::move(declarators)));
    // Capture the RHS value once. Re-reading an identifier after a target setter
    // has replaced that binding would destructure a different object.

    const auto &elements = assignmentExpr->Left()->AsDestructuring()->Elements();
    size_t i = 0;
    for (auto e : elements) {
        ES2PANDA_ASSERT(!e->IsRestElement() && !e->IsAssignmentPattern());
        if (e->IsOmittedExpression()) {
            i++;
            continue;
        }
        const std::string copyStr = "@@E1 = @@I2[" + std::to_string(i++) + "];";
        blockStmt.push_back(parser->CreateFormattedStatement(copyStr, e->Clone(allocator, nullptr),
                                                             rhsArrayExp->Clone(allocator, nullptr)));
    }
    blockStmt.push_back(parser->CreateFormattedStatement("@@I1", rhsArrayExp->Clone(allocator, nullptr)));

    auto *blockExpr = util::NodeAllocator::ForceSetParent<ir::BlockExpression>(allocator, std::move(blockStmt));
    blockExpr->SetParent(assignmentExpr->Parent());

    // Keep the checked source initializer outside the binding traversal.
    auto bindingScope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, NearestScope(blockExpr->Parent()));
    CheckedInitializers initializers;
    initializers.emplace_back(temporary, assignmentExpr->Right());
    CheckLoweredNode(varBinder, checker, blockExpr, initializers);

    return blockExpr;
}

static void ProcessVariableDeclarator(public_lib::Context *ctx, ir::VariableDeclarator *varDecl,
                                      ArenaVector<ir::VariableDeclarator *> *varDeclarators)
{
    auto *allocator = ctx->allocator;

    // Other cases must be catched in the checker
    auto *dstr = varDecl->Id();
    auto *init = varDecl->Init();
    ES2PANDA_ASSERT(dstr->IsDestructuring() && init != nullptr);

    auto checker = ctx->GetChecker();

    auto *tmpVar = Gensym(ctx);
    auto *tmpDeclarator = ctx->AllocNode<ir::VariableDeclarator>(varDecl->Flag(), tmpVar);

    tmpDeclarator->SetParent(varDecl->Parent());
    varDeclarators->emplace_back(tmpDeclarator);
    auto varBinder = checker->Binder();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(varBinder, NearestScope(tmpDeclarator));
    // Bind only the new declaration; the initializer already owns checked scopes and types.
    BindLoweredNode(varBinder, tmpDeclarator, {{tmpDeclarator, init}});

    uint32_t i = 0U;
    for (auto *elem : dstr->AsDestructuring()->Elements()) {
        if (elem->IsOmittedExpression()) {
            i++;
            continue;
        }

        auto *number = allocator->New<ir::NumberLiteral>(lexer::Number(i++));
        auto *clone = tmpVar->Clone(allocator, nullptr);
        ir::Expression *newInit =
            ctx->AllocNode<ir::MemberExpression>(clone, number, ir::MemberExpressionKind::ELEMENT_ACCESS, true, false);
        auto *newDeclarator = ctx->AllocNode<ir::VariableDeclarator>(varDecl->Flag(), elem, newInit);

        newDeclarator->SetParent(varDecl->Parent());
        checker->Analyzer().CheckNode(newDeclarator);
        varDeclarators->emplace_back(newDeclarator);
    }
}

static ir::AstNode *ProcessVariableDeclaration(public_lib::Context *ctx, ir::VariableDeclaration *varDecl)
{
    auto *allocator = ctx->allocator;

    ArenaVector<ir::VariableDeclarator *> declarators(allocator->Adapter());
    for (auto *it : varDecl->Declarators()) {
        if (!it->Id()->IsDestructuring()) {
            declarators.emplace_back(it);
            continue;
        }

        ProcessVariableDeclarator(ctx, it, &declarators);
    }

    varDecl->SetDeclarators(std::move(declarators));

    return varDecl;
}

bool DestructuringPhase::PerformForProgram(parser::Program *program)
{
    // LEGACY: bodies still awaiting AST closure conversion must expose
    // destructuring stores here. Capture boxing currently detects an
    // ordinary assignment, so leaving [x] = rhs in those bodies would let
    // an existing closure silently retain the old value of x.
    program->Ast()->TransformChildrenRecursivelyPreorder([ctx = Context()](ir::AstNode *node) {
        if (node->IsAssignmentExpression()) {
            return ProcessAssignmentExpression(ctx, node->AsAssignmentExpression());
        }
        if (node->IsVariableDeclaration()) {
            return ProcessVariableDeclaration(ctx, node->AsVariableDeclaration());
        }
        return node;
    });

    return true;
}

}  // namespace ark::es2panda::compiler
