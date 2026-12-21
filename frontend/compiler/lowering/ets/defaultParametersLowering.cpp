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
#include "compiler/lowering/ets/defaultParametersLowering.h"
#include "compiler/lowering/util.h"
#include "generated/tokenType.h"
#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/base/scriptFunction.h"
#include "ir/ets/parameterExpression.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/literals/undefinedLiteral.h"
#include "ir/statements/blockStatement.h"
#include "ir/statements/variableDeclaration.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/typeNode.h"

#include <algorithm>
#include <utility>
#include <vector>

namespace ark::es2panda::compiler {

bool HasDefaultParameters(ir::ScriptFunction const *function)
{
    auto const &parameters = function->Params();
    return std::any_of(parameters.begin(), parameters.end(), [](auto const *node) {
        auto const *parameter = node->AsParameterExpression();
        // Default initialization must precede any installed prologue that
        // observes the parameter. Lowering retains the initializer here.
        auto const *original = parameter->OriginalNode();
        return parameter->Initializer() != nullptr || (original != nullptr && original->IsParameterExpression() &&
                                                       original->AsParameterExpression()->Initializer() != nullptr);
    });
}

static ir::Statement *TransformInitializer(public_lib::Context *ctx, ir::ParameterExpression *param)
{
    auto *allocator = ctx->Allocator();
    // Declaration emission and SDK clients read the original parameter through this link.
    param->SetOriginalNode(param->Clone(allocator, param));

    auto *identifier = param->Ident();
    auto *initializer = param->Initializer();
    auto *annotation = param->TypeAnnotation();
    auto *incoming = Gensym(ctx);
    incoming->SetRange(identifier->Range());
    param->SetIdent(incoming);
    incoming->SetTypeAnnotation(annotation);
    param->SetInitializer(nullptr);
    ES2PANDA_ASSERT(param->IsOptional());

    identifier->SetTypeAnnotation(annotation->Clone(allocator, nullptr));
    auto *test = ctx->AllocNode<ir::BinaryExpression>(ctx->AllocNode<ir::Identifier>(incoming->Name(), allocator),
                                                      ctx->AllocNode<ir::UndefinedLiteral>(),
                                                      lexer::TokenType::PUNCTUATOR_NOT_STRICT_EQUAL);
    auto *providedValue = ctx->AllocNode<ir::Identifier>(incoming->Name(), allocator);
    // The memo plugin recognizes the incoming parameter reference in the consequent.
    auto *value = ctx->AllocNode<ir::ConditionalExpression>(test, providedValue, initializer);
    ArenaVector<ir::VariableDeclarator *> declarators(allocator->Adapter());
    declarators.push_back(ctx->AllocNode<ir::VariableDeclarator>(ir::VariableDeclaratorFlag::LET, identifier, value));
    return ctx->AllocNode<ir::VariableDeclaration>(ir::VariableDeclaration::VariableDeclarationKind::LET, allocator,
                                                   std::move(declarators));
}

static void TransformDefaultParameters(public_lib::Context *ctx, ir::ScriptFunction *function,
                                       const std::vector<ir::ParameterExpression *> &params)
{
    auto validateDefaultParamInDeclare = [ctx, function, &params]() {
        for (auto param : params) {
            ES2PANDA_ASSERT(param->Initializer() != nullptr);
            param->SetInitializer(nullptr);
            if ((function->Flags() & ir::ScriptFunctionFlags::EXTERNAL) != 0U) {
                ctx->GetChecker()->LogError(diagnostic::DEFAULT_PARAM_IN_DECLARE, param->Start());
            }
        }
    };

    if (!function->HasBody()) {  // #23134
        validateDefaultParamInDeclare();
        return;
    }

    auto const body = function->Body()->AsBlockStatement();
    auto &bodyStmt = body->StatementsForUpdates();

    bodyStmt.insert(bodyStmt.begin(), params.size(), nullptr);

    for (std::size_t dfltIdx = 0U; dfltIdx < params.size(); ++dfltIdx) {
        auto *const param = params[dfltIdx];
        auto stmt = TransformInitializer(ctx, param);
        bodyStmt[dfltIdx] = stmt;
        stmt->SetRange(param->Range());
        RefineSourceRanges(stmt);
        stmt->SetParent(body);
    }
}

static void TransformFunction(public_lib::Context *ctx, ir::ScriptFunction *function)
{
    auto const &params = function->Params();
    std::vector<ir::ParameterExpression *> defaultParams;

    for (auto *param : params) {
        if (!param->IsParameterExpression()) {  // #23134
            ES2PANDA_ASSERT(ctx->diagnosticEngine->IsAnyError());
            continue;
        }
        if (param->AsParameterExpression()->Initializer() == nullptr) {
            continue;
        }
        if (param->AsParameterExpression()->TypeAnnotation() == nullptr) {  // #23134
            ES2PANDA_ASSERT(ctx->diagnosticEngine->IsAnyError());
            param->AsParameterExpression()->SetInitializer(nullptr);
            continue;
        }
        defaultParams.emplace_back(param->AsParameterExpression());
    }

    if (defaultParams.empty()) {
        return;
    }

    TransformDefaultParameters(ctx, function, defaultParams);
}

bool DefaultParametersLowering::PerformForProgram(parser::Program *program)
{
    program->Ast()->TransformChildrenRecursivelyPreorder(
        // CC-OFFNXT(G.FMT.14-CPP) project code style
        [ctx = Context()](ir::AstNode *const node) -> ir::AstNode * {
            if (node->IsScriptFunction()) {
                TransformFunction(ctx, node->AsScriptFunction());
            }
            return node;
        });

    return true;
}

bool DefaultParametersLowering::PostconditionForProgram(parser::Program const *program)
{
    return !program->Ast()->IsAnyChild([ctx = Context()](ir::AstNode const *node) {
        if (!node->IsScriptFunction()) {
            return false;
        }
        for (auto p : node->AsScriptFunction()->Params()) {
            if (!p->IsParameterExpression()) {  // #23134
                ES2PANDA_ASSERT(ctx->diagnosticEngine->IsAnyError());
                (void)ctx;
                continue;
            }
            if (p->AsParameterExpression()->Initializer() != nullptr) {
                return true;
            }
        }
        return false;
    });
}

}  // namespace ark::es2panda::compiler
