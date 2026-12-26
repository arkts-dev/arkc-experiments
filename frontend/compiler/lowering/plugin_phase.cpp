/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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
#include "ir/ets/module.h"
#include "parser/program/program.h"
#include "plugin_phase.h"
#include "util/plugin.h"

#include <unordered_set>

namespace ark::es2panda::compiler {

// A public edit may move children between owners in several calls. Verify
// the finished tree before any lowering or binding consumes it.
static bool ValidateParsedEdits(public_lib::Context *ctx)
{
    std::unordered_set<ir::AstNode *> seen;
    ir::AstNode *invalid = nullptr;
    auto visit = [&](auto &self, ir::AstNode *node, ir::AstNode *owner) -> void {
        if (invalid != nullptr) {
            return;
        }
        if (node->Parent() != owner || !seen.insert(node).second) {
            invalid = node;
            return;
        }
        if (owner != nullptr && node->Program() == nullptr) {
            node->SetProgram(owner->Program());
        }
        node->Iterate([&](ir::AstNode *child) { self(self, child, node); });
    };
    using SourcePrograms = ProgramsByKindSelector<util::ModuleKind::MODULE, util::ModuleKind::SOURCE_DECL>;
    SourcePrograms::Apply(ctx, [&](parser::Program *program) {
        if (program->Ast() != nullptr) {
            visit(visit, program->Ast(), nullptr);
        }
    });
    if (invalid != nullptr) {
        ctx->GetChecker()->LogTypeError("A syntax node must have one structural parent.", invalid->Start());
        return false;
    }
    return true;
}

bool PluginPhase::Perform()
{
    Context()->state = contextState_;

    if (Context()->plugins != nullptr) {
        for (auto &plugin : *Context()->plugins) {
            (plugin.*methodCall_)(reinterpret_cast<es2panda_Context *>(Context()));
            if (Context()->state == ES2PANDA_STATE_ERROR) {
                if (!DE()->IsAnyError()) {
                    Context()->GetChecker()->LogTypeError(Context()->errorMessage, Context()->errorPos);
                }
                return false;
            }
        }
    }

    if (contextState_ == ES2PANDA_STATE_PARSED && Context()->validateParsedEdits) {
        return ValidateParsedEdits(Context());
    }
    return true;
}

}  // namespace ark::es2panda::compiler
