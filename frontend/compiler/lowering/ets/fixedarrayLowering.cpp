/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
#include "checker/types/ets/arrayType.h"
#include "compiler/lowering/ets/fixedarrayLowering.h"
#include "compiler/lowering/util.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/opaqueTypeNode.h"

namespace ark::es2panda::compiler {

static ir::Expression *LowerArrayCreation(public_lib::Context *ctx, ir::NewClassInstanceExpression *expr)
{
    auto *parser = ctx->parser;
    auto *checker = ctx->GetChecker();
    auto *type = expr->TsType()->AsArrayType();
    auto const &args = expr->GetArguments();
    auto *length = parser->CreateFormattedExpression("(@@E1).toInt()", args.front());
    ir::Expression *result;
    if (args.size() == 1U) {
        result = CreateUninitializedFixedArray(ctx, length, type);
    } else {
        auto ref = [ctx](ir::Identifier *id) { return id->Clone(ctx->Allocator(), nullptr); };
        auto *size = Gensym(ctx);
        auto *value = Gensym(ctx);
        auto *array = Gensym(ctx);
        auto *index = Gensym(ctx);
        auto *storage = CreateUninitializedFixedArray(ctx, ref(size), type);
        result = parser->CreateFormattedExpression(
            "const @@I1 = @@E2; const @@I3: @@T4 = @@E5; const @@I6 = @@E7;"
            "for (let @@I8: int = 0; @@I9 < @@I10; ++@@I11) { @@I12[@@I13] = @@I14; } @@I15;",
            size, length, value, type->ElementType(), args[1], array, storage, index, ref(index), ref(size),
            ref(index), ref(array), ref(index), ref(value), ref(array));
    }
    result->SetParent(expr->Parent());
    result->SetRange(expr->Range());
    RefineSourceRanges(result);
    auto *binder = ctx->parserProgram->Binder();
    auto scope = varbinder::LexicalScope<varbinder::Scope>::Enter(binder, NearestScope(expr->Parent()));
    CheckLoweredNode(binder, checker, result);
    return result;
}

bool FixedArrayLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively([ctx = Context()](ir::AstNode *node) -> ir::AstNode * {
        if (node->IsNewClassInstanceExpression() && node->AsNewClassInstanceExpression()->TsType()->IsArrayType()) {
            return LowerArrayCreation(ctx, node->AsNewClassInstanceExpression());
        }
        return node;
    });
    return true;
}

}  // namespace ark::es2panda::compiler
