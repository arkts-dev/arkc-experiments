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
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "checker/types/type.h"
#include "compiler/lowering/util.h"
#include "fixedarrayLowering.h"
#include "ir/astNode.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/expression.h"
#include "ir/opaqueTypeNode.h"
#include "util/helpers.h"

#include <sstream>

namespace ark::es2panda::compiler {

static ir::Expression *EvaluateInitializer(public_lib::Context *ctx, ir::NewClassInstanceExpression *arrayInstance,
                                           int argsSize)
{
    auto *allocator = ctx->GetChecker()->Allocator();
    auto checker = ctx->GetChecker();
    auto *parser = ctx->parser;

    if (argsSize == 1) {
        return parser->CreateFormattedExpression(
            "new @@T1()", checker->AllocNode<ir::OpaqueTypeNode>(arrayInstance->Signature()->Owner(), allocator));
    }
    auto *arg = arrayInstance->GetArguments()[1];
    if (arg->IsArrowFunctionExpression()) {
        ctx->GetChecker()->LogError(diagnostic::LAMBDA_NOT_SUPPORTED, {}, arg->Start());
    }
    return arg;
}
static ir::AstNode *ModifyArguments([[maybe_unused]] public_lib::Context *ctx, ir::AstNode *node)
{
    auto *allocator = ctx->GetChecker()->Allocator();
    auto checker = ctx->GetChecker();
    auto *parser = ctx->parser;
    auto *varbinder = ctx->parserProgram->Binder();
    auto *arrayInstance = node->AsNewClassInstanceExpression();
    auto *size = arrayInstance->GetArguments()[0];
    auto argSize = arrayInstance->GetArguments().size();
    ir::Expression *initializer = nullptr;
    ir::Expression *convertedSize = Gensym(ctx);
    auto nodeParent = node->Parent();
    auto *genSymArray = Gensym(ctx);
    ir::Expression *idx = Gensym(ctx);
    bool isPrimitiveType = arrayInstance->TsType()->AsArrayType()->IsValueArray();

    std::vector<ir::AstNode *> newStmts;
    std::stringstream sourceCode;
    sourceCode << "let @@I1 = (@@E2).toInt();";
    sourceCode << "let @@I3 = @@E4;";
    newStmts.emplace_back(convertedSize);
    newStmts.emplace_back(size);
    newStmts.emplace_back(genSymArray);
    newStmts.emplace_back(CreateUninitializedFixedArray(ctx, convertedSize->Clone(allocator, nullptr)->AsIdentifier(),
                                                        arrayInstance->TsType()));
    // NOTE(klimentievamaria): an attempt to initialize with zeros for primitive types causes an optimizer bug, see
    // #30675
    if (argSize == 1 && (isPrimitiveType || arrayInstance->Signature() == nullptr)) {
        sourceCode << "@@I5;";
        newStmts.emplace_back(genSymArray->Clone(allocator, nullptr));
    } else {
        initializer = EvaluateInitializer(ctx, arrayInstance, argSize);
        sourceCode << "for (let @@I5: int = 0; @@I6 < @@E7; ++@@I8) { @@I9[@@I10] = @@E11}";
        sourceCode << "@@I12;";

        newStmts.emplace_back(idx);
        newStmts.emplace_back(idx->Clone(allocator, nullptr));
        newStmts.emplace_back(convertedSize->Clone(allocator, nullptr));
        newStmts.emplace_back(idx->Clone(allocator, nullptr));
        newStmts.emplace_back(genSymArray->Clone(allocator, nullptr));
        newStmts.emplace_back(idx->Clone(allocator, nullptr));
        newStmts.emplace_back(initializer);
        newStmts.emplace_back(genSymArray->Clone(allocator, nullptr));
    }

    auto *loweringResult = parser->CreateFormattedExpression(sourceCode.str(), newStmts);
    ES2PANDA_ASSERT(loweringResult != nullptr);
    SetSourceRangesRecursively(loweringResult, node->Range());
    loweringResult->SetParent(nodeParent);
    auto *scope = NearestScope(nodeParent);
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, scope);
    CheckLoweredNode(varbinder, checker, loweringResult);
    return loweringResult;
}

static bool IsLoweringCandidate(ir::AstNode *node)
{
    if (!node->IsNewClassInstanceExpression()) {
        return false;
    }
    auto *arrayInstanceType = node->AsNewClassInstanceExpression()->TsType();
    ES2PANDA_ASSERT(arrayInstanceType != nullptr);
    return arrayInstanceType->IsArrayType();
}
bool FixedArrayLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursively(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *node) -> ir::AstNode * {
            if (!IsLoweringCandidate(node)) {
                return node;
            }

            return ModifyArguments(ctx, node);
        });

    return true;
}

}  // namespace ark::es2panda::compiler
