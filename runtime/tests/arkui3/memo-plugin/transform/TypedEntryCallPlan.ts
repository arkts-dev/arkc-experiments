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
    MemoFunctionDescriptor,
    MemoInferenceInfo,
    MemoFunctionKind,
    memoPluginOptionsFromContext,
    RuntimeNames,
    selectTrackableParams,
} from '../common'
import { memoInternalCall } from './BodiesTransformer'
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

type PendingRecipe = RecipeOwner | MemoCall | MemoEntryCall
export type MemoEntryCallRecipe = PendingRecipe & {readonly position: number}

interface ImportedSignatures {
    readonly changed: arkts.KNativePointer[]
    readonly references: arkts.KNativePointer[]
    readonly consumers: [arkts.KNativePointer, number[]][]
}

export interface MemoEntryCallAdapter {
    _ApplyMemoReferences?(context: arkts.KNativePointer, imports: ImportedSignatures): boolean
    // False means no checked syntax or compiler-owned body was changed.
    _ApplyMemoEntryCalls?(context: arkts.KNativePointer, recipes: readonly MemoEntryCallRecipe[]): boolean
}

interface Entry {
    readonly contextParameter: arkts.KNativePointer
    readonly idParameter: arkts.KNativePointer
}

interface ProgramPlan {
    readonly filename: string
    readonly recipes: PendingRecipe[]
}

function needsMemoBodyRewrite(node: arkts.AstNode): boolean {
    return memoInternalCall(node) !== undefined ||
        node.getChildren().some(needsMemoBodyRewrite)
}

function checkedEntry(peer: arkts.KNativePointer, descriptor: MemoFunctionDescriptor): Entry | undefined {
    if (descriptor.kind !== MemoFunctionKind.ENTRY || descriptor.paramsInfo.implicitThis ||
        descriptor.memoInferenceInfo?.some(Boolean) || descriptor.lambdaCount !== 0) {
        return undefined
    }
    const fn = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
    const body = fn.body
    if (!arkts.isBlockStatement(body) || needsMemoBodyRewrite(body)) {
        return undefined
    }
    const context = descriptor.paramsInfo.params.filter(it => it.name === RuntimeNames.CONTEXT)
    const id = descriptor.paramsInfo.params.filter(it => it.name === RuntimeNames.ID)
    if (context.length !== 1 || id.length !== 1) {
        return undefined
    }
    return {contextParameter: context[0].peer, idParameter: id[0].peer}
}

function canPlanDeclaration(fn: arkts.ScriptFunction, descriptor: MemoFunctionDescriptor): boolean {
    const parent = fn.parent
    const method = arkts.isFunctionExpression(parent) ? parent.parent : undefined
    const owner = method?.parent
    const body = fn.body
    return arkts.isMethodDefinition(method) && method.isStatic &&
        arkts.isClassDefinition(owner) &&
        fn.returnTypeAnnotation !== undefined && arkts.isBlockStatement(body) &&
        !descriptor.paramsInfo.params.some(parameter => parameter.isOptional || parameter.initializer !== undefined ||
            parameter.isRestParameter) && !needsMemoBodyRewrite(body)
}

function callerOf(call: arkts.CallExpression): arkts.KNativePointer | undefined {
    for (let parent = call.parent; parent !== undefined; parent = parent.parent) {
        if (arkts.isScriptFunction(parent)) {
            return parent.peer
        }
    }
    return undefined
}

function planTypedEntries(context: arkts.PluginContext, visits: readonly CheckedProgramVisit[]): ProgramPlan[] | undefined {
    const contexts = globalMemoPluginContextFromContext(context).PerProgramContexts
    const plans: ProgramPlan[] = []
    const visited = new Set<arkts.KNativePointer>()
    for (const {program, owned} of visits) {
        if (visited.has(program.peer)) {
            return undefined
        }
        visited.add(program.peer)
        const info = contexts.get(program.peer)
        if (!info) {
            continue
        }
        if (!owned) {
            // A dependency with executable memo work may allocate IDs or change
            // behavior before an owned program. The supported provider is ABC-only.
            if (info.CallExpressionDescriptors?.size || [...info.ScriptFunctionDescriptors?.keys() ?? []].some(peer =>
                new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION).body)) {
                return undefined
            }
            continue
        }
        if (info.ETSFunctionTypeDescriptors?.size ||
            info.NonMemoScriptFunctionDescriptors?.size || info.NonMemoETSFunctionTypeDescriptors?.size) {
            return undefined
        }
        const entries = new Map<arkts.KNativePointer, Entry>()
        // The function pass allocates every memo scope in declaration descriptor order.
        // A callback's call recipe fills its slot once we reach the call pass.
        const scopes = new Map<arkts.KNativePointer, PendingRecipe | undefined>()
        const parameters = new Set(info.ParamRewrites?.keys())
        for (const [peer, descriptor] of info.ScriptFunctionDescriptors ?? []) {
            if (descriptor.kind === MemoFunctionKind.MEMO && !descriptor.paramsInfo.implicitThis &&
                !descriptor.lambdaCount && !descriptor.memoInferenceInfo?.some(Boolean)) {
                const tracked = selectTrackableParams(descriptor.paramsInfo)
                if (tracked.length !== descriptor.paramsInfo.params.length ||
                    !tracked.every(parameter => parameters.delete(parameter.originalPeer))) {
                    return undefined
                }
                const fn = new arkts.ScriptFunction(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_SCRIPT_FUNCTION)
                if (arkts.isArrowFunctionExpression(fn.parent)) {
                    scopes.set(peer, undefined)
                } else if (canPlanDeclaration(fn, descriptor)) {
                    scopes.set(peer, {program: program.peer, caller: peer})
                } else {
                    return undefined
                }
                continue
            }
            const entry = checkedEntry(peer, descriptor)
            if (!entry) {
                return undefined
            }
            entries.set(peer, entry)
        }
        const calls: MemoCall[] = []
        for (const [peer, descriptor] of info.CallExpressionDescriptors ?? []) {
            if (descriptor.argumentsInfo.some(Boolean)) {
                return undefined
            }
            const call = new arkts.CallExpression(peer, arkts.Es2pandaAstNodeType.AST_NODE_TYPE_CALL_EXPRESSION)
            const caller = callerOf(call)
            if (caller === undefined) {
                return undefined
            }
            const site = {program: program.peer, caller, call: peer}
            const entry = entries.get(caller)
            const nested = descriptor.enclosingKind === MemoFunctionKind.MEMO && scopes.has(caller)
            if (!nested && (descriptor.enclosingKind !== MemoFunctionKind.ENTRY || !entry)) {
                return undefined
            }
            // A nested call reads the leading parameters of its physical entry.
            // At a source entry they belong to the explicit parameter list.
            if (descriptor.kind === MemoFunctionKind.INTRINSIC || descriptor.kind === MemoFunctionKind.MEMO) {
                calls.push(nested ? site : {...site, ...entry})
                continue
            }
            if (!entry || descriptor.kind !== MemoFunctionKind.ENTRY) {
                return undefined
            }
            const recipe = {...site, ...entry}
            const arrows = call.arguments.filter(arkts.isArrowFunctionExpression)
            if (arrows.length !== 1) {
                return undefined
            }
            const callback = arrows[0]
            const callbackPeer = callback.function.peer
            if (!scopes.has(callbackPeer) || scopes.get(callbackPeer) !== undefined) {
                return undefined
            }
            scopes.set(callbackPeer, {...recipe, callback: callback.peer})
        }
        const frames = [...scopes.values()].filter((recipe): recipe is PendingRecipe => recipe !== undefined)
        if (frames.length !== scopes.size || parameters.size) {
            return undefined
        }
        if (frames.length || calls.length) {
            plans.push({filename: path.basename(program.relativeFilePath), recipes: [...frames, ...calls]})
        }
    }
    return plans.length > 0 && [...contexts.keys()].every(peer => visited.has(peer)) ? plans : undefined
}

// A source-only dependency can describe a callback differently from its
// runtime entry. Even a client with no memo annotations can pass a method
// reference to that entry. Supply declaration identities, never method names.
function importedSignatures(context: arkts.PluginContext, visits: readonly CheckedProgramVisit[]): ImportedSignatures | undefined {
    const contexts = globalMemoPluginContextFromContext(context).PerProgramContexts
    const external = new Set(visits.filter(it => !it.owned).map(it => it.program.peer))
    if (visits.some(it => it.owned && external.has(it.program.peer))) return undefined
    const types = new Set<arkts.KNativePointer>()
    for (const [peer, info] of contexts) {
        if (!external.has(peer) &&
            (info.ScriptFunctionDescriptors?.size || info.ETSFunctionTypeDescriptors?.size ||
             info.CallExpressionDescriptors?.size || info.ParamRewrites?.size ||
             info.NonMemoScriptFunctionDescriptors?.size || info.NonMemoETSFunctionTypeDescriptors?.size)) {
            return undefined
        }
        for (const [type, desc] of info.ETSFunctionTypeDescriptors ?? []) {
            if (!functionIsEntry(desc.kind)) types.add(type)
        }
    }
    const result: ImportedSignatures = {changed: [...types], references: [], consumers: []}
    function consumer(fn: arkts.KNativePointer, parameters: MemoInferenceInfo) {
        const slots = parameters.flatMap((type, i) => type && types.has(type.peer) ? [i] : [])
        if (slots.length) {
            result.changed.push(fn)
            result.consumers.push([fn, slots])
        }
    }
    for (const info of contexts.values()) {
        for (const [fn, desc] of info.ScriptFunctionDescriptors ?? []) {
            if (functionIsEntry(desc.kind)) {
                consumer(fn, desc.memoInferenceInfo ?? [])
            } else {
                result.changed.push(fn)
                if (desc.kind === MemoFunctionKind.MEMO && !desc.memoInferenceInfo?.some(Boolean)) {
                    result.references.push(fn)
                }
            }
        }
        for (const [fn, parameters] of info.NonMemoScriptFunctionDescriptors ?? []) {
            consumer(fn, parameters)
        }
    }
    return result
}

export function tryRewriteTypedEntries(
    context: arkts.PluginContext,
    visits: readonly CheckedProgramVisit[],
    adapter: MemoEntryCallAdapter,
): boolean {
    const opts = memoPluginOptionsFromContext(context)
    if (opts.stableForTests || opts.addLogging || opts.keepTransformed || opts.skipDiagnostics) {
        return false
    }
    const plans = planTypedEntries(context, visits)
    if (!plans && adapter._ApplyMemoReferences) {
        const imports = importedSignatures(context, visits)
        return imports !== undefined && adapter._ApplyMemoReferences(arkts.global.context, imports)
    }
    if (!plans || !adapter._ApplyMemoEntryCalls) {
        return false
    }

    // The body pass allocates scope IDs before the normal and intrinsic call IDs
    // within each program. Preflight excludes other work that consumes IDs.
    const firstId = PositionalIdTracker.callCount
    let installed = false
    try {
        const recipes = plans.flatMap(({filename, recipes}) => {
            const tracker = new PositionalIdTracker(filename)
            return recipes.map(recipe => ({...recipe, position: tracker.numericId()}))
        })
        installed = adapter._ApplyMemoEntryCalls(arkts.global.context, recipes)
        return installed
    } finally {
        if (!installed) {
            PositionalIdTracker.callCount = firstId
        }
    }
}
