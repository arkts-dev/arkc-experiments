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

export enum MemoFunctionKind {
    NONE = 0,
    MEMO = 1,
    MEMO_EXTENSION = 2,
    INTRINSIC = 4,
    INTRINSIC_EXTENSION = 8,
    ENTRY = 16,
    ENTRY_EXTENSION = 32,
}

export function functionIsEntry(kind?: MemoFunctionKind) {
    switch (kind) {
        case MemoFunctionKind.ENTRY:
        case MemoFunctionKind.ENTRY_EXTENSION:
            return true
        default:
            return false
    }
}

export function functionHasFullBodyTransformation(kind?: MemoFunctionKind) {
    switch (kind) {
        case MemoFunctionKind.MEMO:
        case MemoFunctionKind.MEMO_EXTENSION:
            return true
        default:
            return false
    }
}

export function functionIsExtension(kind?: MemoFunctionKind) {
    switch (kind) {
        case MemoFunctionKind.MEMO_EXTENSION:
        case MemoFunctionKind.INTRINSIC_EXTENSION:
        case MemoFunctionKind.ENTRY_EXTENSION:
            return true
        default:
            return false
    }
}

export enum RuntimeNames {
    __CONTEXT = "__context",
    __ID = "__id",
    __KEY = "__key",
    ANNOTATION = "memo",
    BUILDER = "Builder",
    ANNOTATION_ENTRY = "memo_entry",
    ANNOTATION_INTRINSIC = "memo_intrinsic",
    ANNOTATION_SKIP = "memo_skip",
    ANNOTATION_STABLE = "memo_stable",
    ANNOTATION_WRAP = "memo_wrap",
    COMPUTE = "compute",
    CONTENT = "content",
    CONTEXT = "__memo_context",
    CONTEXT_TYPE = "__memo_context_type",
    GENSYM = "gensym%%_",
    HASH = "__hash",
    ID = "__memo_id",
    ID_TYPE = "__memo_id_type",
    INTERNAL_PARAMETER_STATE = "param",
    INTERNAL_SCOPE = "scope",
    INTERNAL_VALUE = "cached",
    INTERNAL_VALUE_NEW = "recache",
    INTERNAL_VALUE_OK = "unchanged",
    LAMBDA_CACHE = "__memo_lambda_cache",
    LAMBDAS = "lambdas",
    PARAMETER = "__memo_parameter",
    SCOPE = "__memo_scope",
    THIS = "this",
    VALUE = "value",
}

export enum DebugNames {
    BANNER_PARAMETER = "[MEMO PARAMETER DEBUG]",
    BANNER_UNCHANGED = "[MEMO UNCHANGED DEBUG]",
    CONSOLE = "console",
    LOG = "log",
}

export function unwrapTsAsExpression(node: arkts.Expression): arkts.Expression {
    if (arkts.isTSAsExpression(node)) {
        return unwrapTsAsExpression(node.expr!)
    }
    return node
}

export function isWrappableByDefault(node: arkts.Expression): boolean {
    const withoutAsExpression = unwrapTsAsExpression(node)
    return arkts.isArrowFunctionExpression(withoutAsExpression) || arkts.isObjectExpression(withoutAsExpression)
}

export function selectTrackableParams(paramsInfo: ParamsInfo) {
    const result: arkts.ETSParameterExpression[] = []
    paramsInfo.flags.forEach((flag, index) => {
        if (flag !== NO_TRACK_FLAG) {
            result.push(paramsInfo.params[index])
        }
    })
    return result
}

export const NO_TRACK_FLAG = 0
export const TRACK_FLAG = 1
export const TRACK_WRAP_FLAG = 2

export type FlagsArray = readonly number[]
export type MemoInferenceInfo = readonly (arkts.ETSFunctionType | undefined)[]
export type ParamsInfo = {
    /**
     * Receiver should be tracked, but is not presented in parameters block
     */
    readonly implicitThis: boolean,
    /**
     * NO_TRACK_FLAG = not tracked, should not wrap
     * TRACK_FLAG = tracked, no memo_wrap annotation
     * TRACK_WRAP_FLAG = tracked, has memo_wrap annotation
     */
    readonly flags: FlagsArray,
    /**
     * Cached result of node.params call
     */
    readonly params: readonly arkts.ETSParameterExpression[]
}
// For memo functions, both params info and inference are stored
export type MemoFunctionDescriptor = {
    readonly kind: MemoFunctionKind
    readonly paramsInfo: ParamsInfo
    lambdaCount: number
    memoInferenceInfo?: MemoInferenceInfo
}
// For non memo function, only inference info is stored
export type FunctionDescriptor = MemoInferenceInfo
// This is used during memo inference, adapter for memo and non-memo descriptors
export type ShortFunctionDescriptor = {
    readonly kind: MemoFunctionKind,
    readonly paramsInfo?: ParamsInfo
    readonly memoInferenceInfo?: MemoInferenceInfo
}

export type ArgumentsToWrapInfo = boolean[]
export type MemoCallsiteDescriptor = {
    readonly kind: MemoFunctionKind
    readonly enclosingKind: MemoFunctionKind
    readonly lambdaRange: number
    readonly argumentsInfo: ArgumentsToWrapInfo
}

export type MemoInternal = RuntimeNames.__CONTEXT | RuntimeNames.__ID | RuntimeNames.__KEY

export class GlobalMemoPluginContext {
    readonly internals = new Map<arkts.KNativePointer, MemoInternal>()
    // Module identity comes from the compiler. Several modules in an ABC can have an empty filename.
    readonly PerProgramContexts = new Map<arkts.KNativePointer, MemoPluginContext>()
    private readonly descriptors = new Map<arkts.KNativePointer, ShortFunctionDescriptor>()

    count(select: (program: MemoPluginContext) => number | undefined): number {
        let total = 0
        for (const program of this.PerProgramContexts.values()) {
            total += select(program) ?? 0
        }
        return total
    }

    getOrCreatePerProgramContext(peer: arkts.KNativePointer): MemoPluginContext {
        let context = this.PerProgramContexts.get(peer)
        if (!context) {
            context = new MemoPluginContext()
            this.PerProgramContexts.set(peer, context)
        }
        return context
    }

    // Publish a complete set between passes. Inference in one module must
    // see the same declarations regardless of module visitation order.
    collectMemoInfoFromPerProgramContexts(): void {
        for (const program of this.PerProgramContexts.values()) {
            for (const entries of [program.ScriptFunctionDescriptors, program.ETSFunctionTypeDescriptors]) {
                entries?.forEach((descriptor, peer) => this.descriptors.set(peer, descriptor))
            }
        }
    }

    collectNonMemoInfoFromPerProgramContexts(): void {
        for (const program of this.PerProgramContexts.values()) {
            for (const entries of [program.NonMemoScriptFunctionDescriptors, program.NonMemoETSFunctionTypeDescriptors]) {
                entries?.forEach((info, peer) => {
                    this.descriptors.set(peer, { kind: MemoFunctionKind.NONE, memoInferenceInfo: info })
                })
            }
        }
    }

    getDescriptor(node: arkts.ScriptFunction | arkts.ETSFunctionType): ShortFunctionDescriptor | undefined {
        return this.descriptors.get(node.peer)
    }
}

export class MemoPluginContext {
    NativeFilteringResult?: arkts.AstNode[]
    ScriptFunctionDescriptors?: Map<arkts.KNativePointer, MemoFunctionDescriptor>
    NonMemoScriptFunctionDescriptors?: Map<arkts.KNativePointer, FunctionDescriptor>
    ETSFunctionTypeDescriptors?: Map<arkts.KNativePointer, MemoFunctionDescriptor>
    NonMemoETSFunctionTypeDescriptors?: Map<arkts.KNativePointer, FunctionDescriptor>
    UnmarkedCallExpressions?: arkts.CallExpression[]
    UnmarkedAssignmentExpressions?: arkts.AssignmentExpression[]
    UnmarkedProperties?: arkts.Property[]
    CallExpressionDescriptors?: Map<arkts.KNativePointer, MemoCallsiteDescriptor>
    internalCalls?: Map<arkts.KNativePointer, MemoInternal>
    ParamRewrites?: Map<arkts.KNativePointer, () => arkts.MemberExpression>

    registerScriptFunction(node: arkts.ScriptFunction, kind: MemoFunctionKind, paramsInfo: ParamsInfo): void {
        if (!kind) {
            return
        }
        (this.ScriptFunctionDescriptors ??= new Map()).set(node.peer, { kind, paramsInfo, lambdaCount: 0 })
    }

    updateScriptFunctionByInferenceInfo(node: arkts.ScriptFunction, memoInferenceInfo?: MemoInferenceInfo): void {
        if (!memoInferenceInfo) {
            return
        }
        const current = this.ScriptFunctionDescriptors?.get(node.peer)
        if (current) {
            current.memoInferenceInfo = memoInferenceInfo
        } else {
            (this.NonMemoScriptFunctionDescriptors ??= new Map()).set(node.peer, memoInferenceInfo)
        }
    }

    registerETSFunctionType(node: arkts.ETSFunctionType, kind: MemoFunctionKind, paramsInfo: ParamsInfo): void {
        if (!kind) {
            return
        }
        (this.ETSFunctionTypeDescriptors ??= new Map()).set(node.peer, { kind, paramsInfo, lambdaCount: 0 })
    }

    updateETSFunctionTypeByInferenceInfo(node: arkts.ETSFunctionType, memoInferenceInfo: MemoInferenceInfo): void {
        if (!memoInferenceInfo) {
            return
        }
        const current = this.ETSFunctionTypeDescriptors?.get(node.peer)
        if (current) {
            current.memoInferenceInfo = memoInferenceInfo
        } else {
            (this.NonMemoETSFunctionTypeDescriptors ??= new Map()).set(node.peer, memoInferenceInfo)
        }
    }

    registerUnmarkedCallExpression(node: arkts.CallExpression): void {
        (this.UnmarkedCallExpressions ??= []).push(node)
    }

    registerUnmarkedAssignmentExpression(node: arkts.AssignmentExpression): void {
        if (!arkts.isArrowFunctionExpression(unwrapTsAsExpression(node.right!))) {
            return
        }
        (this.UnmarkedAssignmentExpressions ??= []).push(node)
    }

    registerUnmarkedProperty(node: arkts.Property): void {
        if (!arkts.isArrowFunctionExpression(unwrapTsAsExpression(node.value!))) {
            return
        }
        (this.UnmarkedProperties ??= []).push(node)
    }

    registerCallExpression(node: arkts.CallExpression, descriptor: MemoCallsiteDescriptor): void {
        (this.CallExpressionDescriptors ??= new Map()).set(node.peer, descriptor)
    }
}

export const MEMO_PLUGIN_CONTEXT_PARAMETER_NAME = "GlobalMemoPluginContext"

export function globalMemoPluginContextFromContext(context: arkts.PluginContext) {
    return context.parameter<GlobalMemoPluginContext>(MEMO_PLUGIN_CONTEXT_PARAMETER_NAME) ??
        arkts.throwError("Invalid memo plugin API usage: no plugin global context to read")
}

export function registerGlobalMemoPluginContext(context: arkts.PluginContext) {
    if (!context.parameter<GlobalMemoPluginContext>(MEMO_PLUGIN_CONTEXT_PARAMETER_NAME)) {
        context.setParameter(MEMO_PLUGIN_CONTEXT_PARAMETER_NAME, new GlobalMemoPluginContext())
    }
}

export interface PluginOptions {
    /**
     * If verbose is true, print some information about plugin application to console
     */
    verbose: boolean
    /**
     * If frawemorkMode is true, disable program skipper
     *
     * In other words, not specifying it results in plugin applied to all programs
     * and specifying it results in plugin applied only to programs for which
     * `pluginContext.parameter("canSkipProgram")?.(program)` returns false
     */
    frameworkMode: boolean,
    /**
     * If skipParsed is true, do not apply parsed state memo plugin
     */
    skipParsed: boolean,
    /**
     * If skipDiagnostics is true, do not run memo plugin diagnostics
     */
    skipDiagnostics: boolean,
    /**
     * The import source of __memo_context_type and similar
     *
     * Default value of import source is 'arkui.incremental.runtime.state'
     *
     * Makes no sense if skipParsed is true
     */
    contextImport: string,
    /**
     * If stableForTests is true, generate __hash("callsite") calls instead
     * of computed hashes
     *
     * Only to be used for golden testing
     */
    stableForTests: boolean,
    /**
     * If keepTransformed is specified, dump test sources after memo transformation
     * to specified directory
     *
     * Only to be used for golden testing
     */
    keepTransformed: string | undefined,
    /**
     * If addLogging is true, generate debugging constructions in memo functions
     */
    addLogging: boolean,
    /**
     * If trackContentParam is true, add parameter named content to the list
     * of trackable parameters even if it is the last parameter of the function
     */
    trackContentParam: boolean,
}

export const MEMO_PLUGIN_OPTIONS_PARAMETER_NAME = "MemoPluginOptions"

export function memoPluginOptionsFromContext(context: arkts.PluginContext) {
    return context.parameter<PluginOptions>(MEMO_PLUGIN_OPTIONS_PARAMETER_NAME) ??
        arkts.throwError("Invalid memo plugin API usage: no plugin options to read")
}

export function registerMemoPluginOptions(context: arkts.PluginContext) {
    if (!context.parameter<PluginOptions>(MEMO_PLUGIN_OPTIONS_PARAMETER_NAME)) {
        context.setParameter(MEMO_PLUGIN_OPTIONS_PARAMETER_NAME, {})
    }
}

export function fillMemoPluginOptionsWithDefaultValues(context: arkts.PluginContext) {
    const pluginOptions = context.parameter<Partial<PluginOptions>>(MEMO_PLUGIN_OPTIONS_PARAMETER_NAME)
    if (!pluginOptions) {
        throw new Error("Invalid memo plugin API usage: no plugin options to fill with default values")
    }
    pluginOptions.verbose ??= true
    pluginOptions.frameworkMode ??= false
    pluginOptions.skipParsed ??= false
    pluginOptions.skipDiagnostics ??= false
    pluginOptions.contextImport ??= DEFAULT_RUNTIME_PACKAGE
    pluginOptions.stableForTests ??= false
    pluginOptions.addLogging ??= false
    pluginOptions.trackContentParam ??= false
}

export const DEFAULT_RUNTIME_PACKAGE = "arkui.incremental.runtime.state"

// LEGACY The SDK has no working primitive type accessor. This only
// recognizes an explicit void annotation.
export function isVoidType(node: arkts.TypeNode) {
    return node.dumpSrc() == "void"
}

export function canSkipProgram(pluginContext: arkts.PluginContext, program: arkts.Program) {
    const pluginOptions = pluginContext.parameter<PluginOptions>(MEMO_PLUGIN_OPTIONS_PARAMETER_NAME)!
    const isFrameworkMode = !!pluginOptions.frameworkMode
    const canSkipProgramFn = pluginContext.parameter<(program: arkts.Program | undefined) => boolean>("canSkipProgram")
    if (!isFrameworkMode && canSkipProgramFn) {
        return canSkipProgramFn(program)
    }
    return false
}
