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

#include "compiler/lowering/plugin_phase.h"
#include "parser/parser.h"
#include "util/importPathManager.h"
#include "util/plugin.h"

namespace ark::es2panda::compiler {

bool PluginPhase::Perform()
{
    using public_lib::Stage;
    auto *ctx = Context();
    ctx->state = stage_;
    if (ctx->plugins != nullptr) {
        for (auto const &plugin : *ctx->plugins) {
            auto const &hook = stage_ == Stage::PARSED ? plugin.afterParse : plugin.afterCheck;
            if (hook) {
                hook(ctx);
                if (ctx->state == Stage::FAILED) {
                    return false;
                }
            }
        }
    }
    if (stage_ == Stage::CHECKED) {
        ctx->parser->GetImportPathManager()->CloseAbcFiles();
    }
    // Close registration before binding or typed body construction starts.
    ctx->state = stage_ == Stage::PARSED ? Stage::BINDING : Stage::LOWERING;
    return true;
}

}  // namespace ark::es2panda::compiler
