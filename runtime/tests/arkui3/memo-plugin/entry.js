/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
 * Modified for the ArkTS compiler integration.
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

// Each SDK driver owns its libarkts instance and compiler context.
const { global } = require("@koalaui/libarkts")

exports.init = function () {
    return {
        name: "memo",
        parsed() {
            const options = this.getProjectConfig()?.memoPluginOptions ?? {}
            const module = options.skipParsed ? "" : options.contextImport ?? "arkui.incremental.runtime.state"
            global.es2panda._MemoHook(global.context, module)
        },
        checked() {
            const options = this.getProjectConfig()?.memoPluginOptions ?? {}
            global.es2panda._MemoHook(global.context, !!options.trackContentParam)
            if (options.verbose ?? true) {
                console.log("Completed native memo lowering")
            }
        },
    }
}
