/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { Disposable } from './common/Disposable'
import { CallsiteID, IncrementalNode } from './tree/IncrementalNode'

export { __context, __id, __key, __hash } from './internals'

/**
 * Individual state, wrapping a value of type `Value`.
 */
export interface ReadableState<Value> extends Disposable {
    /**
     * Returns `true` if the state has changed since the last UI computation.
     */
    readonly modified: boolean
    /**
     * Returns the current value of the state
     * and adds the dependency to the current incremental scope.
     */
    readonly value: Value
}

/**
 * Individual computable state that provides recomputable value of type `Value`.
 */
export interface ComputableState<Value> extends ReadableState<Value> {
    /**
     * Returns `true` if the state value will be recomputed on access.
     */
    readonly recomputeNeeded: boolean
    /**
     * Forces recursive invalidation of all scopes down the hierarchy.
     * @experimental
     */
    forceCompleteRerender(): void
}

/**
 * Individual mutable state that wraps a value of type `Value`.
 */
export interface MutableState<Value> extends ReadableState<Value> {
    /**
     * The current value of the state is mutable.
     * You should not change this value within the memo-context.
     */
    value: Value
}

/**
 * Individual mutable state that wraps an array of elements of type `Item`.
 */
export interface ArrayState<Item> extends ReadableState<ReadonlyArray<Item>> {
    length: int
    at(index: int): Item
    get(index: int): Item
    set(index: int, item: Item): void
    copyWithin(target: int, start: int, end?: int): Array<Item>
    fill(value: Item, start?: int, end?: int): Array<Item>
    pop(): Item | undefined
    push(...items: Item[]): int
    reverse(): Array<Item>
    shift(): Item | undefined
    sort(comparator?: (a: Item, b: Item) => int): Array<Item>
    splice(start: int, deleteCount: int | undefined, ...items: Item[]): Array<Item>
    unshift(...items: Item[]): int
}

/**
 * Specifies a custom comparator for two different objects of the same type.
 * Returns `true` if the corresponding state (or parameter) should not be modified.
 */
export type Equivalent<Value> = (oldV: Value, newV: Value) => boolean

/**
 * The interface allows to track the values assigned to a state.
 */
export interface ValueTracker<Value> {
    /**
     * Tracks the state creation.
     * @param value - initial state value
     * @returns the same value or a modified one
     */
    onCreate(value: Value): Value
    /**
     * Tracks the state updates.
     * @param value - new value to set to the state
     * @returns the same value or a modified one
     */
    onUpdate(value: Value): Value
}

/**
 * Represents a nested scope corresponding to a memo-function.
 */
export interface IncrementalScope<Content> {
    /**
     * Returns `true` if the cached content does not require recomputation.
     */
    readonly unchanged: boolean
    /**
     * Returns the cached content if it is unchanged.
     */
    readonly cached: Content
    /**
     * Caches a computed content.
     * @returns the cached content
     */
    recache(newValue?: Content): Content
    /**
     * @param index - index of the trackable parameter
     * @param value - value of the parameter, specified by index
     * @returns internal state for the corresponding parameter
     */
    param<Value>(index: int, value: Value): ReadableState<Value>
    /**
     * @param index - index of the trackable parameter
     * @param value - value of the parameter, specified by index
     * @param equivalent - optional value comparator
     * @param name - optional parameter name
     * @param contextLocal - allows to find this state within a memo-context by name if it is defined
     * @returns internal state for the corresponding parameter
     */
    paramEx<Value>(
        index: int,
        value: Value,
        equivalent?: Equivalent<Value>,
        name?: string,
        contextLocal?: boolean): ReadableState<Value>
    /**
     * Forces recursive invalidation of all scopes down the hierarchy.
     * @experimental
     */
    forceCompleteRerender(): void
    lambdas: FixedArray<Object | undefined> | undefined
}

/**
 * An extension of the incremental scope for ArkUI.
 */
export interface IncrementalScopeEx {
    /**
     * Returns an identifier of the incremental scope.
     */
    readonly id: CallsiteID
    /**
     * Returns a parent incremental scope if it exists.
     */
    readonly parent: IncrementalScopeEx | undefined
    /**
     * Returns the corresponding incremental node if it exists.
     */
    readonly nodeRef: IncrementalNode | undefined
    /**
     * Forces recursive invalidation of all incremental scopes down the hierarchy.
     */
    forceCompleteRerender(): void
}

/**
 * Represents a user-controlled scope that can be used out of memo-context.
 * @experimental
 */
export interface ControlledScope extends Disposable {
    /**
     * It must be called to enter the controlled scope.
     */
    enter(): void
    /**
     * It must be called to leave the controlled scope.
     */
    leave(): void
}

export interface StateContext {
    readonly node: IncrementalNode | undefined // defined for all scopes within the scope that creates a node
    attach<Node extends IncrementalNode>(
        id: CallsiteID,
        create: () => Node,
        update: () => void,
        cleanup?: () => void
    ): void
    compute<Value>(
        id: CallsiteID,
        compute: () => Value,
        cleanup?: (value: Value | undefined) => void,
        once?: boolean
    ): Value
    computableState<Value>(
        compute: (context: StateContext) => Value,
        cleanup?: (value: Value | undefined) => void
    ): ComputableState<Value>
    mutableState<Value>(
        initial: Value,
        global?: boolean,
        equivalent?: Equivalent<Value>,
        tracker?: ValueTracker<Value>
    ): MutableState<Value>
    arrayState<Value>(
        initial?: ReadonlyArray<Value>,
        global?: boolean,
        equivalent?: Equivalent<Value>
    ): ArrayState<Value>
    namedState<Value>(
        name: string,
        create: () => Value,
        global?: boolean,
        equivalent?: Equivalent<Value>,
        tracker?: ValueTracker<Value>
    ): MutableState<Value>
    stateBy<Value>(name: string, global?: boolean): MutableState<Value> | undefined
    valueBy<Value>(name: string, global?: boolean): Value
    scope<Value>(id: CallsiteID, paramCount: int, lambdaCount: int): IncrementalScope<Value>
    /**
     * This method creates a scope that will be computed only once, when it is added to the scope tree.
     * @param id - the corresponding callsite identifier based on the position in the code
     * @param cleanup - optional function to call, when the scope is removed from the scope tree.
     */
    scopeOnce<Value>(id: CallsiteID, cleanup?: (value: Value | undefined) => void): IncrementalScope<Value>
    /** @internal */
    scopeEx<Value>(
        id: CallsiteID,
        paramCount: int,
        lambdaCount: int,
        create?: () => IncrementalNode,
        compute?: () => Value,
        cleanup?: (value: Value | undefined) => void,
        once?: boolean,
        reuseKey?: string
    ): IncrementalScope<Value>
    controlledScope(id: CallsiteID, invalidate: () => void): ControlledScope
    /** @experimental can be removed after migration to multi-threaded implementation */
    fork(): StateContext
    /** @experimental can be removed after migration to multi-threaded implementation */
    merge<Value>(main: StateContext, rootNode: ComputableState<Value>): void
    /** @experimental can be removed after migration to multi-threaded implementation */
    terminate<Value>(rootScope: ComputableState<Value>): void
}

export interface StateManager extends StateContext {
    currentScope: IncrementalScopeEx | undefined
    /** @experimental can be removed after migration to multi-threaded implementation */
    contextData: object | undefined
    /** @experimental can be removed after migration to multi-threaded implementation */
    isDebugMode: boolean
    /** @experimental can be removed after migration to multi-threaded implementation */
    setThreadChecker(callback: () => boolean): void

    syncChanges(): void
    isUpdateNeeded(): boolean
    updateSnapshot(): int
    getInvalidScopes(): int
    updatableNode<Node extends IncrementalNode>(node: Node, update: (context: StateContext) => void, cleanup?: () => void): ComputableState<Node>
    updatableNodeEx<Node extends IncrementalNode>(node: Node, update: (context: StateContext) => void, cleanup?: () => void): ComputableState<Node>
    scheduleCallback(callback: () => void): void
    callCallbacks(): void
    frozen: boolean
    reset(): void
}

// The following types are used for hidden parameters inserted by the plugin.
// These should only be used when inserted by the compiler. Do not use them directly.

/**
 * Represents the incremental context of the current state manager.
 * This is the first memo-parameter added by the compiler plugin.
 * This interface is intended to prevent the compiler plugin from creating additional lambdas.
 *
 * Example of a memo-function:
 * ```
 * function f(p1: number, p2: number): number {
 *     return p1 + p2
 * }
 * ```
 * Example of its transformation:
 * ```
 * function f(__c: __memo_context_type, __id: __memo_id_type, p1: number, p2: number): number {
 *     const __s = __c.scope<number>(id, 2, 0)
 *     const __p1 = __s.param(0, p1)
 *     const __p2 = __s.param(1, p2)
 *     if (__s.unchanged) {
 *         return __s.cached
 *     } else {
 *         return __s.recache(__p1.value + __p2.value)
 *     }
 * }
 * ```
 */
export type __memo_context_type = StateContext

/**
 * Represents the type of the callsite identifier.
 * This is the second memo parameter added by the compiler plugin.
 */
export type __memo_id_type = CallsiteID
