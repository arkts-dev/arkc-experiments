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

#include "compiler/lowering/ets/setJumpTarget.h"
#include "ir/astNode.h"
#include "ir/statements/breakStatement.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/loopStatement.h"
#include "varbinder/binder.h"

namespace ark::es2panda::compiler {

static void LogError(const public_lib::Context *ctx, const diagnostic::DiagnosticKind &diagnostic,
                     const util::DiagnosticMessageParams &diagnosticParams, const lexer::SourcePosition &pos)
{
    ctx->diagnosticEngine->LogDiagnostic(diagnostic, diagnosticParams, pos);
}

static void SetTarget(ir::AstNode *const node, ir::AstNode const *const target)
{
    if (node->IsContinueStatement()) {
        node->AsContinueStatement()->SetTarget(target);
    } else {
        ES2PANDA_ASSERT(node->IsBreakStatement());
        node->AsBreakStatement()->SetTarget(target);
    }
}

void ResolveJumpTarget(varbinder::Binder *binder, ir::AstNode *node)
{
    auto *context = binder->GetContext();
    // Look for label
    bool isContinue = node->IsContinueStatement();
    auto label = isContinue ? node->AsContinueStatement()->Ident() : node->AsBreakStatement()->Ident();
    if (label != nullptr) {
        // Label names belong to control syntax, independently of local variables.
        // Keep an out-of-function target for the ordinary checker diagnostic.
        for (auto *parent = node->Parent(); parent != nullptr; parent = parent->Parent()) {
            if (!parent->IsLabelledStatement()) {
                continue;
            }
            auto *statement = parent->AsLabelledStatement();
            if (statement->Ident()->Name() != label->Name()) {
                continue;
            }
            if (isContinue) {
                auto *target = statement->ContinueTarget();
                if (target == nullptr) {
                    LogError(context, diagnostic::ILLEGALE_CONTINUE, {}, node->Start());
                }
                SetTarget(node, target);
            } else {
                SetTarget(node, statement);
            }
            return;
        }
        if (!label->IsErrorPlaceHolder()) {
            LogError(context, diagnostic::UNRESOLVED_REF, {label->Name()}, label->Start());
        }
        SetTarget(node, nullptr);
        return;
    }

    // No label, find the nearest loop or switch statement
    auto *target = node->Parent();
    while (target != nullptr) {
        switch (target->Type()) {
            case ir::AstNodeType::SWITCH_STATEMENT: {
                if (isContinue) {
                    break;
                }
                [[fallthrough]];
            }
            case ir::AstNodeType::DO_WHILE_STATEMENT:
            case ir::AstNodeType::WHILE_STATEMENT:
            case ir::AstNodeType::FOR_UPDATE_STATEMENT:
            case ir::AstNodeType::FOR_OF_STATEMENT: {
                SetTarget(node, target);
                return;
            }
            default: {
                break;
            }
        }

        target = target->Parent();
    }

    LogError(context, diagnostic::FLOW_REDIRECTION_INVALID_CTX, {}, node->Start());
    SetTarget(node, nullptr);
}

template <typename Callback>
static void ForEachJump(ir::AstNode *root, Callback const &callback)
{
    auto visit = [&](ir::AstNode *node) {
        if (node->IsBreakStatement() || node->IsContinueStatement()) {
            callback(node);
        }
    };
    root->IterateRecursivelyPostorder(visit);
    visit(root);
}

void RetargetLoopJumps(ir::LoopStatement *source, ir::LoopStatement const *replacement, ir::AstNode *body)
{
    auto *sourceLabel = source->Parent() != nullptr && source->Parent()->IsLabelledStatement()
                            ? source->Parent()->AsLabelledStatement()
                            : nullptr;
    if (sourceLabel != nullptr) {
        ES2PANDA_ASSERT(sourceLabel->ContinueTarget() == source);
        sourceLabel->SetContinueTarget(replacement);
    }
    // Transferred checked jumps refer to source control nodes, independently of
    // scope rebinding. New jumps acquire targets during ordinary checking.
    ForEachJump(body, [=](ir::AstNode *jump) {
        auto *target =
            jump->IsContinueStatement() ? jump->AsContinueStatement()->Target() : jump->AsBreakStatement()->Target();
        if (target == source) {
            SetTarget(jump, replacement);
        }
    });
}

bool SetJumpTargetPhase::PerformForProgram(parser::Program *program)
{
    ForEachJump(program->Ast(), [binder = program->Binder()](auto *jump) { ResolveJumpTarget(binder, jump); });
    return true;
}

}  // namespace ark::es2panda::compiler
