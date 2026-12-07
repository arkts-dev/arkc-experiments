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
#include "checker/types/typeRelation.h"
#include "compiler/lowering/ets/switchLowering.h"
#include "compiler/lowering/util.h"
#include "ir/ets/intrinsicNode.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/booleanLiteral.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/expressionStatement.h"
#include "ir/statements/switchCaseStatement.h"
#include "ir/statements/switchStatement.h"
#include "parser/parser.h"
#include "varbinder/scope.h"

#include <algorithm>
#include <utility>

namespace ark::es2panda::compiler {

static ir::Expression *MakeCaseTest(public_lib::Context *ctx, ir::SwitchCaseStatement *clause,
                                    ir::Identifier *tag)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), NearestScope(clause));
    auto *test = clause->Test();
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    CheckedInitializers initializers;
    auto *value = CaptureLoweredInput(ctx, test, statements, initializers);
    auto *tagRef = tag->CloneReference(allocator, nullptr);
    auto *valueRef = value->CloneReference(allocator, nullptr);
    auto *equal = ctx->parser->CreateFormattedExpression("@@I1 == @@I2", tagRef, valueRef);
    statements.push_back(ctx->parser->CreateFormattedStatement("@@E1;", equal));
    auto *result = ctx->AllocNode<ir::BlockExpression>(std::move(statements));
    result->SetParent(clause);
    result->SetRange(test->Range());
    CheckLoweredNode(checker->Binder(), checker, result, initializers);
    return result;
}

static ir::Statement *LowerSwitch(public_lib::Context *ctx, ir::SwitchStatement *statement)
{
    auto *allocator = ctx->Allocator();
    auto *checker = ctx->GetChecker();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), NearestScope(statement->Parent()));
    auto *discriminant = statement->Discriminant();
    if (checker->Relation()->IsSubtypeOf(discriminant->TsType(), checker->GlobalNeverType())) {
        return statement;  // No value reaches the search.
    }
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    CheckedInitializers initializers;
    auto *tag = CaptureLoweredInput(ctx, discriminant, statements, initializers);
    auto *block = ctx->AllocNode<ir::BlockStatement>(allocator, std::move(statements));
    block->SetParent(statement->Parent());
    block->SetRange(statement->Range());
    CheckLoweredNode(checker->Binder(), checker, block, initializers);

    // Each search predicate uses ordinary checked equality. Retain the source
    // switch and case bodies: their scopes, fallthrough and resolved jump
    // targets stay intact. Evaluate the captured discriminant only once.
    statement->Scope()->SetParent(block->Scope());
    block->AddStatement(statement);
    auto *match = ctx->AllocNode<ir::BooleanLiteral>(true);
    statement->SetDiscriminant(match);
    CheckLoweredNode(checker->Binder(), checker, match);
    for (auto *clause : statement->Cases()) {
        if (clause->Test() != nullptr &&
            !checker->Relation()->IsSubtypeOf(clause->Test()->TsType(), checker->GlobalNeverType())) {
            clause->SetTest(MakeCaseTest(ctx, clause, tag));
        }
    }
    auto &cases = statement->Cases();
    if (statement->IsExhaustive() &&
        std::none_of(cases.begin(), cases.end(), [](auto *clause) { return clause->Test() == nullptr; })) {
        // After rewriting to switch (true), the original domain is gone. Keep
        // its unmatched edge in the tree so copying a lambda preserves it.
        // Putting default first keeps source fallthrough out of the guard.
        auto *unreachable = ctx->AllocNode<ir::IntrinsicNode>("unreachable",
                                                              ArenaVector<ir::Expression *> {allocator->Adapter()});
        ArenaVector<ir::Statement *> body {allocator->Adapter()};
        body.push_back(ctx->AllocNode<ir::ExpressionStatement>(unreachable));
        auto *fallback = ctx->AllocNode<ir::SwitchCaseStatement>(nullptr, std::move(body));
        fallback->SetRange(statement->Range());
        fallback->SetParent(statement);
        cases.insert(cases.begin(), fallback);
        CheckLoweredNode(checker->Binder(), checker, fallback->Consequent().front());
    }
    return block;
}

bool SwitchLoweringPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPostorder([this](ir::AstNode *node) -> ir::AstNode * {
        return node->IsSwitchStatement() ? LowerSwitch(Context(), node->AsSwitchStatement()) : node;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
