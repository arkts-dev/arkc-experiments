/*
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

import * as arkts from '@koalaui/libarkts'
import * as path from 'node:path'
import {
    functionIsEntry,
    globalMemoPluginContextFromContext,
    MemoCallsiteDescriptor,
    MemoFunctionDescriptor,
    MemoInferenceInfo,
    MemoInternal,
    MemoFunctionKind,
    MemoPluginContext,
    memoPluginOptionsFromContext,
    RuntimeNames,
    selectTrackableParams,
} from '../common'
import { closestMemo } from '../analysis/utils'
import { PositionalIdTracker } from './utils'

export interface CheckedProgramVisit {
    readonly program: arkts.Program
    readonly owned: boolean
}

interface RecipeOwner {
    readonly program: arkts.KNativePointer
    readonly caller: arkts.KNativePointer
}

// The native consumer resolves and validates the checked call and all its slots.
interface MemoCall extends RecipeOwner {
    readonly call: arkts.KNativePointer
}

interface MemoEntryCall extends MemoCall {
    readonly contextParameter: arkts.KNativePointer
    readonly idParameter: arkts.KNativePointer
    readonly callback?: arkts.KNativePointer
}

interface MemoCallbackCall extends MemoCall {
    readonly callback: arkts.KNativePointer
}

interface PendingArgument {
    readonly index: number
    readonly slot: number
    readonly compute: boolean
}

type ArgumentWrap = readonly [index: number, slot: number, position?: number]
type FrameSite = RecipeOwner | MemoEntryCall | MemoCallbackCall
type RecipeSite = MemoCall | MemoEntryCall | (FrameSite & FrameParameters)
type PendingRecipe = RecipeSite & {
    readonly wrapped?: PendingArgument[]
    readonly reads?: [arkts.KNativePointer, MemoInternal][]
}
export type MemoEntryCallRecipe = RecipeSite & {
    readonly wrapped: ArgumentWrap[]
    readonly reads?: [call: arkts.KNativePointer, key?: number][]
    readonly position?: number
}

interface MemoSignatures {
    readonly changed: arkts.KNativePointer[]
    readonly references: arkts.KNativePointer[]
    readonly consumers: [declaration: arkts.KNativePointer, slots: number[], hasMemoPrefix: boolean][]
}

export interface MemoEntryCallAdapter {
    // False means no checked syntax or compiler-owned body was changed.
    _ApplyMemoPlan?(
        context: arkts.KNativePointer, recipes: readonly MemoEntryCallRecipe[], signatures: MemoSignatures,
    ): boolean
}

interface Entry {
    readonly contextParameter: arkts.KNativePointer
    readonly idParameter: arkts.KNativePointer
}

interface ProgramPlan {
    readonly visit: number
    readonly filename: string
    readonly recipes: PendingRecipe[]
}

interface FrameParameters {
    readonly intrinsic?: boolean
    readonly lambdaCount: number
    readonly tracked: boolean[]
}

interface FramePlan extends FrameParameters {
    site: FrameSite | undefined
    reads?: [arkts.KNativePointer, MemoInternal][]
}

function checkedEntry(peer: arkts.KNativePointer, descriptor: MemoFunctionDescriptor): Entry | undefined {
    if (descriptor.kind !== MemoFunctionKind.ENTRY || descriptor.paramsInfo.implicitThis ||
        descriptor.memoInferenceInfo?.some(Boolean) || descriptor.lambdaCount !== 0) {
        return undefined
    }
    const fn = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
    const body = fn.body
    if (!arkts.isBlockStatement(body)) {
        return undefined
    }
    const context = descriptor.paramsInfo.params.filter(it => it.name === RuntimeNames.CONTEXT)
    const id = descriptor.paramsInfo.params.filter(it => it.name === RuntimeNames.ID)
    if (context.length !== 1 || id.length !== 1) {
        return undefined
    }
    return {contextParameter: context[0].peer, idParameter: id[0].peer}
}

function canPlanDeclaration(fn: arkts.ScriptFunction): boolean {
    const parent = fn.parent
    const method = arkts.isFunctionExpression(parent) ? parent.parent : undefined
    const owner = method?.parent
    const body = fn.body
    return arkts.isMethodDefinition(method) && method.isStatic &&
        arkts.isClassDefinition(owner) &&
        arkts.isBlockStatement(body)
}

function callerOf(call: arkts.CallExpression): arkts.KNativePointer | undefined {
    for (let parent = call.parent; parent !== undefined; parent = parent.parent) {
        if (arkts.isScriptFunction(parent)) {
            return parent.peer
        }
    }
    return undefined
}

function directCallback(
    program: arkts.KNativePointer, arrow: arkts.ArrowFunctionExpression, info: MemoPluginContext,
): MemoCallbackCall | undefined {
    const call = arrow.parent
    if (!arkts.isCallExpression(call)) {
        return undefined
    }
    const descriptor = info.CallExpressionDescriptors?.get(call.peer)
    if (descriptor && descriptor.kind !== MemoFunctionKind.MEMO && descriptor.kind !== MemoFunctionKind.INTRINSIC) {
        return undefined
    }
    if (!call.arguments.some(arg => arg.peer === arrow.peer)) {
        return undefined
    }
    const caller = callerOf(call)
    // The adapter checks the selected overload and its callback slot against imports.
    return caller === undefined ? undefined : {program, caller, call: call.peer, callback: arrow.peer}
}

function mayAllocateIds(info: MemoPluginContext): boolean {
    // A memo body can use __memo_key before frame and call IDs are assigned.
    return [...info.CallExpressionDescriptors?.values() ?? []].some(descriptor => !functionIsEntry(descriptor.kind)) ||
        [...info.ScriptFunctionDescriptors?.keys() ?? []].some(peer => {
            const fn = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
            return arkts.isBlockStatement(fn.body)
        })
}

function argumentWraps(
    call: arkts.CallExpression, descriptor: MemoCallsiteDescriptor, frame?: FramePlan,
): PendingArgument[] | undefined {
    const wrapped: PendingArgument[] = []
    let slot = descriptor.lambdaRange
    const args = call.arguments
    for (const [index, wrap] of descriptor.argumentsInfo.entries()) {
        if (!wrap) continue
        const arg = args[index]
        if (!frame || arg === undefined) {
            return undefined
        }
        // The legacy rewrite reserves descending slots for all wraps.
        --slot
        if (!arkts.isArrowFunctionExpression(arg)) {
            wrapped.push({index, slot, compute: true})
            continue
        }
        const fn = arg.function
        // createLambdaCacheExpression also leaves an arrow in place when
        // deduceArrowWrapperType has no return type for its cast.
        if (!fn.returnTypeAnnotation && !fn.getPreferredReturnTypePointer()) {
            return undefined
        }
        wrapped.push({index, slot, compute: false})
    }
    return wrapped
}

function planTypedEntries(
    contexts: ReadonlyMap<arkts.KNativePointer, MemoPluginContext>, visits: readonly CheckedProgramVisit[],
): ProgramPlan[] | undefined {
    const plans: ProgramPlan[] = []
    for (const [index, {program, owned}] of visits.entries()) {
        const info = contexts.get(program.peer)
        if (!owned || !info) {
            continue
        }
        if (info.NonMemoScriptFunctionDescriptors?.size || info.NonMemoETSFunctionTypeDescriptors?.size) {
            return undefined
        }
        const entries = new Map<arkts.KNativePointer, Entry>()
        // The function pass allocates every memo scope in declaration descriptor order.
        // Explicit entry calls supply their callback's site in the call pass.
        const scopes = new Map<arkts.KNativePointer, FramePlan>()
        const parameters = new Set(info.ParamRewrites?.keys())
        const projectedTypes = new Set<arkts.KNativePointer>()
        for (const [peer, descriptor] of info.ScriptFunctionDescriptors ?? []) {
            if (descriptor.kind === MemoFunctionKind.MEMO && !descriptor.paramsInfo.implicitThis) {
                const tracked = new Set(selectTrackableParams(descriptor.paramsInfo).map(p => p.originalPeer))
                for (const parameter of tracked) {
                    if (!parameters.delete(parameter)) {
                        return undefined
                    }
                }
                const fn = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
                const arrow = fn.parent
                for (const [i, type] of (descriptor.memoInferenceInfo ?? []).entries()) {
                    if (!type) continue
                    const param = descriptor.paramsInfo.params[i]
                    // Changing a shared alias would also require adapting its other uses.
                    if (arkts.isArrowFunctionExpression(arrow) || param?.typeAnnotation?.peer !== type.peer ||
                        info.ETSFunctionTypeDescriptors?.get(type.peer)?.kind !== MemoFunctionKind.MEMO) {
                        return undefined
                    }
                    projectedTypes.add(type.peer)
                }
                let site: FrameSite | undefined
                if (arkts.isArrowFunctionExpression(arrow)) {
                    if (!arkts.isBlockStatement(fn.body)) {
                        return undefined
                    }
                    site = directCallback(program.peer, arrow, info)
                } else if (canPlanDeclaration(fn)) {
                    site = {program: program.peer, caller: peer}
                } else {
                    return undefined
                }
                scopes.set(peer, {
                    lambdaCount: descriptor.lambdaCount,
                    tracked: descriptor.paramsInfo.params.map(parameter => tracked.has(parameter.originalPeer)),
                    site,
                })
                continue
            }
            if (descriptor.kind === MemoFunctionKind.INTRINSIC && !descriptor.paramsInfo.implicitThis &&
                !descriptor.memoInferenceInfo?.some(Boolean) && descriptor.lambdaCount === 0) {
                const fn = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
                if (!canPlanDeclaration(fn)) {
                    return undefined
                }
                scopes.set(peer, {site: {program: program.peer, caller: peer}, intrinsic: true, lambdaCount: 0, tracked: []})
                continue
            }
            const entry = checkedEntry(peer, descriptor)
            if (!entry) {
                return undefined
            }
            entries.set(peer, entry)
        }
        for (const [peer, internal] of info.internalCalls ?? []) {
            const call = new arkts.CallExpression(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_CALL_EXPRESSION)
            const caller = callerOf(call)
            const frame = caller === undefined ? undefined : scopes.get(caller)
            if (!frame) {
                return undefined
            }
            (frame.reads ??= []).push([peer, internal])
        }
        const calls: PendingRecipe[] = []
        for (const [peer, descriptor] of info.CallExpressionDescriptors ?? []) {
            const call = new arkts.CallExpression(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_CALL_EXPRESSION)
            // Calls to entries already supply their own context and ID.
            // Only a callback with a memo body needs an implementation here.
            if (functionIsEntry(descriptor.kind) && !call.arguments.some(arg =>
                arkts.isArrowFunctionExpression(arg) && scopes.has(arg.function.peer))) {
                continue
            }
            const caller = closestMemo(info, call)?.peer
            if (caller === undefined) {
                return undefined
            }
            const site = {program: program.peer, caller, call: peer}
            const entry = entries.get(caller)
            const frame = scopes.get(caller)
            if (!frame && (descriptor.enclosingKind !== MemoFunctionKind.ENTRY || !entry)) {
                return undefined
            }
            // A nested call reads the leading parameters of its physical entry.
            // At a source entry they belong to the explicit parameter list.
            if (descriptor.kind === MemoFunctionKind.INTRINSIC || descriptor.kind === MemoFunctionKind.MEMO) {
                const wraps = argumentWraps(call, descriptor, frame?.intrinsic ? undefined : frame)
                if (!wraps) {
                    return undefined
                }
                const recipe = frame ? site : {...site, ...entry}
                calls.push({...recipe, wrapped: wraps})
                continue
            }
            if (!entry || descriptor.kind !== MemoFunctionKind.ENTRY || descriptor.argumentsInfo.some(Boolean)) {
                return undefined
            }
            const recipe = {...site, ...entry}
            const arrows = call.arguments.filter(arkts.isArrowFunctionExpression)
            if (arrows.length !== 1) {
                return undefined
            }
            const callback = arrows[0]
            const callbackFrame = scopes.get(callback.function.peer)
            if (!callbackFrame || callbackFrame.site !== undefined) {
                return undefined
            }
            callbackFrame.site = {...recipe, callback: callback.peer}
        }
        if (parameters.size || [...info.ETSFunctionTypeDescriptors?.keys() ?? []].some(peer => !projectedTypes.has(peer))) {
            return undefined
        }
        const frames: PendingRecipe[] = []
        for (const {site, ...parameters} of scopes.values()) {
            if (!site) {
                return undefined
            }
            frames.push({...site, ...parameters})
        }
        if (frames.length || calls.length) {
            plans.push({visit: index, filename: path.basename(program.relativeFilePath), recipes: [...frames, ...calls]})
        }
    }
    return plans
}

// A source-only dependency can describe a callback differently from its
// runtime entry. Even a client with no memo annotations can pass a method
// reference to that entry. Supply declaration identities, never method names.
function memoSignatures(
    contexts: ReadonlyMap<arkts.KNativePointer, MemoPluginContext>,
): MemoSignatures {
    const types = new Set<arkts.KNativePointer>()
    for (const info of contexts.values()) {
        for (const [type, desc] of info.ETSFunctionTypeDescriptors ?? []) {
            if (!functionIsEntry(desc.kind)) types.add(type)
        }
    }
    const changed = new Set(types)
    const references: arkts.KNativePointer[] = []
    const consumers: MemoSignatures['consumers'] = []
    function consumer(fn: arkts.KNativePointer, parameters: MemoInferenceInfo, hasMemoPrefix = false) {
        const slots = parameters.flatMap((type, i) => type && types.has(type.peer) ? [i] : [])
        if (slots.length) {
            changed.add(fn)
            consumers.push([fn, slots, hasMemoPrefix])
        }
    }
    for (const info of contexts.values()) {
        for (const [fn, desc] of info.ScriptFunctionDescriptors ?? []) {
            if (functionIsEntry(desc.kind)) {
                consumer(fn, desc.memoInferenceInfo ?? [])
            } else {
                changed.add(fn)
                if (desc.kind === MemoFunctionKind.MEMO || desc.kind === MemoFunctionKind.INTRINSIC) {
                    if (desc.memoInferenceInfo?.some(Boolean)) {
                        consumer(fn, desc.memoInferenceInfo, true)
                    } else {
                        references.push(fn)
                    }
                }
            }
        }
        for (const [fn, parameters] of info.NonMemoScriptFunctionDescriptors ?? []) {
            consumer(fn, parameters)
        }
    }
    return {changed: [...changed], references, consumers}
}

export function tryRewriteTypedEntries(
    context: arkts.PluginContext,
    visits: readonly CheckedProgramVisit[],
    adapter: MemoEntryCallAdapter,
): boolean {
    const opts = memoPluginOptionsFromContext(context)
    if (!adapter._ApplyMemoPlan || opts.stableForTests || opts.addLogging ||
        opts.keepTransformed || opts.skipDiagnostics) {
        return false
    }
    const contexts = globalMemoPluginContextFromContext(context).PerProgramContexts
    const owned = new Map(visits.map(({program, owned}) => [program.peer, owned]))
    if (owned.size !== visits.length || [...contexts.keys()].some(peer => !owned.has(peer))) {
        return false
    }
    const plans = planTypedEntries(contexts, visits)
    if (!plans) {
        return false
    }

    // Only the single-group SDK invocation can omit dependency IDs after the
    // last owned recipe. Other hosts may compile another group in this process.
    const config = context.getProjectConfig() as (arkts.ProjectConfig & {simultaneous?: boolean}) | undefined
    const end = config?.simultaneous === true ? plans[plans.length - 1]?.visit ?? 0 : visits.length
    if (visits.slice(0, end).some(({program, owned}) => {
        const info = contexts.get(program.peer)
        return !owned && info !== undefined && mayAllocateIds(info)
    })) {
        return false
    }

    const signatures = memoSignatures(contexts)
    // Body reads of __key precede scope IDs. Intrinsics have no cache scope.
    // Each compute ID precedes the enclosing call ID.
    const firstId = PositionalIdTracker.callCount
    let installed = false
    try {
        const recipes = plans.flatMap(({filename, recipes}) => {
            const tracker = new PositionalIdTracker(filename)
            const bodies = recipes.map(({reads, ...site}) => ({
                ...site,
                reads: (reads ?? []).map<[arkts.KNativePointer, number?]>(([call, name]) =>
                    name === RuntimeNames.__KEY ? [call, tracker.numericId(name)] : [call]),
            }))
            return bodies.map(({wrapped = [], ...site}) => ({
                ...site,
                wrapped: wrapped.map<ArgumentWrap>(({index, slot, compute}) =>
                    compute ? [index, slot, tracker.numericId()] : [index, slot]),
                position: "intrinsic" in site && site.intrinsic ? undefined : tracker.numericId(),
            }))
        })
        installed = adapter._ApplyMemoPlan(arkts.global.context, recipes, signatures)
        return installed
    } finally {
        if (!installed) {
            PositionalIdTracker.callCount = firstId
        }
    }
}
