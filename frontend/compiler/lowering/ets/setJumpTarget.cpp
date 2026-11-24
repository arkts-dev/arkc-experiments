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
#include "checker/types/globalTypesHolder.h"
#include "compiler/lowering/ets/setJumpTarget.h"
#include "compiler/lowering/util.h"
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
        if (auto var = label->Variable(); var == nullptr) {
            varbinder::LetDecl *decl;
            std::tie(decl, var) = binder->NewVarDecl<varbinder::LetDecl>(
                label->Start(),
                !label->IsErrorPlaceHolder() ? label->Name() : compiler::GenName(context).View());
            var->SetScope(binder->GetScope());
            label->SetVariable(var);
            decl->BindNode(label);
            label->SetTsType(var->SetTsType(context->GetChecker()->GetGlobalTypesHolder()->GlobalTypeError()));
        } else if (var->Declaration()->IsLabelDecl()) {
            SetTarget(node, var->Declaration()->Node());
            return;
        }

        // Failed to resolve variable for label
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

void RebindLoweredLoopJumps(varbinder::Binder *binder, ir::LoopStatement const *source,
                            ir::LoopStatement const *replacement, ir::AstNode *body)
{
    auto *sourceLabel = source->Parent() != nullptr && source->Parent()->IsLabelledStatement()
                            ? source->Parent()->AsLabelledStatement()
                            : nullptr;
    ForEachJump(body, [=](ir::AstNode *jump) {
        auto *label = jump->IsContinueStatement() ? jump->AsContinueStatement()->Ident()
                                                 : jump->AsBreakStatement()->Ident();
        if (label == nullptr) {
            ResolveJumpTarget(binder, jump);
        } else if (jump->IsContinueStatement() && sourceLabel != nullptr &&
                   jump->AsContinueStatement()->Target() == sourceLabel) {
            // During checking, the enclosing label still owns the original
            // for-of subtree. Continue resumes the replacement loop's test or
            // update, not that obsolete subtree. Break still exits the label.
            // Retain the declaration/name for the final emission target pass.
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
