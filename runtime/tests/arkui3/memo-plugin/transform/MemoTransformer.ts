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

import * as arkts from "@koalaui/libarkts"
import { BodiesTransformer, noneBodiesTransfomerOptions } from "./BodiesTransformer"
import { rewriteCallExpression, rewriteETSFunctionTypes, rewriteScriptFunctions } from "./FunctionTransformer"
import { dumpAstToFile, PositionalIdTracker } from "./utils"
import { globalMemoPluginContextFromContext, memoPluginOptionsFromContext } from "../common"
import * as path from "node:path"

export function checkedRewriteTransformer() {
    return (program: arkts.Program, options: arkts.CompilationOptions, context: arkts.PluginContext) => {
        const globalMemoPluginContext = globalMemoPluginContextFromContext(context)
        const memoPluginContext = globalMemoPluginContext.getOrCreatePerProgramContext(program.peer)
        const pluginOptions = memoPluginOptionsFromContext(context)

        const positionalIdTracker = new PositionalIdTracker(path.basename(program.relativeFilePath), pluginOptions.stableForTests)

        const node = program.getAstCasted()
        const bodiesTransformer = new BodiesTransformer(memoPluginContext, positionalIdTracker)

        const result = bodiesTransformer.process(node, noneBodiesTransfomerOptions)
        rewriteETSFunctionTypes(memoPluginContext)
        rewriteScriptFunctions(memoPluginContext, positionalIdTracker, pluginOptions.addLogging)
        rewriteCallExpression(memoPluginContext, positionalIdTracker)
        if (pluginOptions.keepTransformed && options.isProgramForCodegeneration) {
            dumpAstToFile(result, pluginOptions.keepTransformed, pluginOptions.stableForTests ?? false)
        }
    }
}
