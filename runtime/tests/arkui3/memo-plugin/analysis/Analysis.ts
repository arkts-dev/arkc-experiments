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

import * as arkts from "@koalaui/libarkts";
import {
    canSkipProgram,
    GlobalMemoPluginContext,
    globalMemoPluginContextFromContext,
    MemoInferenceInfo,
    RuntimeNames,
} from "../common";
import { resolveType } from "./utils";

function buildMemoInferenceInfo(
    globalMemoPluginContext: GlobalMemoPluginContext,
    params: readonly arkts.ETSParameterExpression[]
): MemoInferenceInfo {
    // LEGACY If multiple callable types disagree, inference takes the first
    // annotated one. The bindings do not expose the selected parameter type.
    return params.map(param => resolveType(param.typeAnnotation!).find(type =>
        globalMemoPluginContext.getDescriptor(type)?.kind
    ))
}

export function checkedAnalysis(): arkts.ProgramTransformer {
    return (program: arkts.Program, options: arkts.CompilationOptions, context: arkts.PluginContext) => {
        if (canSkipProgram(context, program)) {
            return
        }

        const globalMemoPluginContext = globalMemoPluginContextFromContext(context)
        const memoPluginContext = globalMemoPluginContext.getOrCreatePerProgramContext(program.peer)

        const internals = program.moduleName === "arkui.incremental.runtime.internals"
        memoPluginContext.NativeFilteringResult?.forEach((node) => {
            if (arkts.isCallExpression(node)) {
                memoPluginContext.registerUnmarkedCallExpression(node)
            }
            if (arkts.isAssignmentExpression(node)) {
                memoPluginContext.registerUnmarkedAssignmentExpression(node)
            }
            if (arkts.isProperty(node)) {
                memoPluginContext.registerUnmarkedProperty(node)
            }
            if (arkts.isETSFunctionType(node)) {
                const memoInferenceInfo = buildMemoInferenceInfo(globalMemoPluginContext, node.getParamsCasted())
                if (memoInferenceInfo.some(it => it != undefined)) {
                    memoPluginContext.updateETSFunctionTypeByInferenceInfo(node, memoInferenceInfo)
                }
            }
            if (arkts.isScriptFunction(node)) {
                if (internals) {
                    const name = node.id?.name
                    const method = node.parent?.parent
                    if ((name === RuntimeNames.__CONTEXT || name === RuntimeNames.__ID || name === RuntimeNames.__KEY) &&
                        arkts.isMethodDefinition(method) && method.isStatic && node.getParamsCasted().length === 0) {
                        globalMemoPluginContext.internals.set(method.peer, name)
                    }
                }
                const memoInferenceInfo = buildMemoInferenceInfo(globalMemoPluginContext, node.getParamsCasted())
                if (memoInferenceInfo.some(it => it != undefined)) {
                    memoPluginContext.updateScriptFunctionByInferenceInfo(node, memoInferenceInfo)
                }
            }
        })
    }
}
