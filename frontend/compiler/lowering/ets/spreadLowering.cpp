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
#include "checker/types/ets/resizableArrayType.h"
#include "checker/types/ets/tupleType.h"
#include "compiler/lowering/ets/iterableSpreadLowering.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/base/spreadElement.h"
#include "ir/expression.h"
#include "ir/expressions/arrayExpression.h"
#include "ir/expressions/blockExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"
#include "ir/statement.h"
#include "ir/statements/variableDeclaration.h"
#include "spreadLowering.h"

#include <algorithm>
#include <string>

namespace ark::es2panda::compiler {

using AstNodePtr = ir::AstNode *;

static ir::BlockExpression *CreateSpreadTuple(public_lib::Context *ctx, ir::ArrayExpression *array,
                                             CheckedInitializers &initializers)
{
    auto *allocator = ctx->allocator;
    auto ref = [allocator](ir::Identifier *id) { return id->CloneReference(allocator, nullptr); };
    ArenaVector<ir::Statement *> statements(allocator->Adapter());
    ArenaVector<ir::Expression *> elements(allocator->Adapter());
    for (auto *element : array->Elements()) {
        if (!element->IsSpreadElement()) {
            elements.push_back(ref(CaptureLoweredInput(ctx, element, statements, initializers)));
            continue;
        }
        auto *input = element->AsSpreadElement()->Argument();
        auto *source = CaptureLoweredInput(ctx, input, statements, initializers);
        auto *type = ctx->GetChecker()->NormalizeSpreadType(input->TsType())->AsTupleType();
        for (size_t i = 0; i < type->GetTupleSize(); ++i) {
            auto *slot = Gensym(ctx);
            statements.push_back(ctx->parser->CreateFormattedStatement(
                "let @@I1 = @@I2[" + std::to_string(i) + "];", slot, ref(source)));
            elements.push_back(ref(slot));
        }
    }
    auto *result = Gensym(ctx);
    auto *literal = ctx->AllocNode<ir::ArrayExpression>(std::move(elements), allocator);
    statements.push_back(ctx->parser->CreateFormattedStatement("let @@I1: @@T2 = @@E3;", result, array->TsType(), literal));
    statements.push_back(ctx->parser->CreateFormattedStatement("@@I1;", ref(result)));
    return ctx->AllocNode<ir::BlockExpression>(std::move(statements));
}

bool SpreadConstructionPhase::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        [ctx = Context()](ir::AstNode *const node) -> AstNodePtr {
            checker::Checker *const checker = ctx->GetChecker();

            if (node->IsArrayExpression() &&
                std::any_of(node->AsArrayExpression()->Elements().begin(), node->AsArrayExpression()->Elements().end(),
                            [](const auto *param) { return param->Type() == ir::AstNodeType::SPREAD_ELEMENT; })) {
                auto scopeCtx = varbinder::LexicalScope<varbinder::Scope>::Enter(checker->Binder(), NearestScope(node));

                auto *array = node->AsArrayExpression();
                const auto *const arrayExprType = array->TsType();
                ir::BlockExpression *blockExpression = nullptr;
                CheckedInitializers initializers;
                if (arrayExprType->IsArrayType() || arrayExprType->IsResizableArrayType()) {
                    blockExpression = CreateSpreadArray(ctx, array->Elements(), array->TsType(), initializers);
                } else {
                    blockExpression = CreateSpreadTuple(ctx, array, initializers);
                }
                blockExpression->SetParent(node->Parent());

                // NOTE: this blockExpression is a kind of formatted-dummy code, which is invisible to users,
                //       so, its source range should be same as the original code([element1, element2, ...spreadExpr])
                blockExpression->SetRange(node->Range());

                CheckLoweredNode(checker->Binder(), checker, blockExpression, initializers);
                for (auto st : blockExpression->Statements()) {
                    SetSourceRangesRecursively(st, node->Range());
                }

                return blockExpression;
            }

            return node;
        });
    return true;
}

}  // namespace ark::es2panda::compiler
