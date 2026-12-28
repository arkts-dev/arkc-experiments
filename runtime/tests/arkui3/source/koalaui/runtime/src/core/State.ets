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

import { Type } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";

import { Dependency, Dependent, ScopeToStates, StateToScopes } from '../common/Dependency'
import { Disposable } from '../common/Disposable'
import { Changes, Journal } from '../common/Journal'
import { Logger } from '../common/Logger'
import { markableQueue } from '../common/MarkableQueue'
import { Observable, ObservableHandler } from '../common/Observable'
import { RuntimeProfiler } from '../common/RuntimeProfiler'
import { CallsiteID, IncrementalNode } from '../tree/IncrementalNode'
import { ReadonlyTreeNode, toNodeHierarchy } from '../tree/ReadonlyTreeNode'
import {
    ArrayState,
    ComputableState,
    ControlledScope,
    Equivalent,
    IncrementalScope,
    IncrementalScopeEx,
    MutableState,
    ReadableState,
    StateContext,
    StateManager,
    ValueTracker,
} from '../state'

let managers = 0 // amount of created state managers

/**
 * Create new instance of state manager.
 * @returns an instance of the state manager
 */
export function createStateManager(): StateManager {
    const logger = 0 < managers++ ? Logger.shared : undefined
    // @SuppressWarnings("implicit-truthiness")
    if (logger && logger.isLoggable(Logger.Warning)) {
        logger.warning('createStateManager ' + managers + ' & worker id=' + CoroutineExtras.getWorkerId(), true)
    }
    return new StateManagerImpl()
}

interface ManagedState extends Disposable, Dependent {
    readonly modified: boolean
    updateStateSnapshot(changes?: Changes): void
}

interface ManagedScope extends IncrementalScopeEx, Disposable, Dependent, Dependency, ReadonlyTreeNode {
    readonly id: CallsiteID
    readonly disabledStateUpdates: boolean
    readonly node: IncrementalNode | undefined
    readonly nodeRef: IncrementalNode | undefined
    readonly once: boolean
    readonly modified: boolean
    readonly parent: ManagedScope | undefined
    readonly reuseKey: string | undefined
    next: ManagedScope | undefined
    recomputeNeeded: boolean
    /**
     * Binds the specified disposable object to this managed scope.
     * When this scope is disposed, all bound disposable objects
     * will be automatically disposed as well.
     * @param local - the disposable object to bind to this managed scope
     */
    bindDisposable(local: Disposable): void
    getNamedState<Value>(name: string): MutableState<Value> | undefined
    setNamedState(name: string, state: Disposable): void
    /**
     * @param reuseKey to categorize different templates of reusable nodes
     */
    getChildScope<Value>(
        id: CallsiteID,
        paramCount: int,
        lambdaCount: int,
        create?: () => IncrementalNode,
        compute?: () => Value,
        cleanup?: (value: Value | undefined) => void,
        once?: boolean,
        reuseKey?: string
    ): ScopeImpl<Value>
    increment(count: int, skip: boolean): void
    invalidateRecursively(predicate?: (scope: ManagedScope) => boolean): void
    invalidate(): void
    getCascadeParent(): ManagedScope | undefined
}

abstract class StateStorage<Value> implements Observable, ManagedState {
    protected manager: StateManagerImpl | undefined = undefined
    private dependencies: StateToScopes | undefined = undefined
    protected snapshot: Value
    protected myModified: boolean = false
    protected myUpdated: boolean = true
    private readonly global: boolean
    protected equivalent: Equivalent<Value> | undefined = undefined
    private tracker: ValueTracker<Value> | undefined = undefined
    private name: string | undefined = undefined

    /**
     * @param manager - current state manager to register with
     * @param initial - initial state value
     * @param global - type of the state
     * @param name - name defined for named states only
     * @see StateManagerImpl.namedState
     */
    constructor(manager: StateManagerImpl, initial: Value, owner?: ManagedScope, equivalent?: Equivalent<Value>, tracker?: ValueTracker<Value>, name?: string) {
        // @SuppressWarnings("implicit-truthiness")
        if (tracker) { initial = tracker.onCreate(initial) }
        this.global = owner === undefined
        this.equivalent = equivalent
        this.tracker = tracker
        this.name = name
        this.manager = manager
        this.dependencies = new StateToScopes()
        RuntimeProfiler.instance?.stateCreated(owner === undefined)
        this.snapshot = initial
        ObservableHandler.attach<Value>(initial, this)
        owner?.bindDisposable(this)
    }

    get modified(): boolean {
        this.onAccess()
        return this.myModified
    }

    get storedValue(): Value {
        this.onAccess()
        const manager = this.manager
        // @SuppressWarnings("implicit-truthiness")
        if (!manager || manager.frozen || manager.node) { return this.snapshot }
        return this.current(manager.journal)
    }

    set storedValue(value: Value) {
        this.checkSetProhibited()
        const tracker = this.tracker
        // @SuppressWarnings("implicit-truthiness")
        if (tracker) { value = tracker.onUpdate(value) }
        const manager = this.manager
        if (manager) {
            manager.addDirtyState(this)
            manager.journal.addChange(this, value)
            this.myUpdated = false
        } else {
            this.applyStateSnapshot(value)
        }
    }

    onAccess(): void {
        this.dependencies?.register(this.manager?.dependency)
    }

    onModify(): void {
        const manager = this.manager
        if (manager) {
            manager.addDirtyState(this)
            this.myUpdated = false
        } else {
            this.applyStateSnapshot(this.snapshot)
        }
    }

    checkSetProhibited(): void {
        const manager = this.manager
        if (!manager) { return } // already disposed
        if (!manager.onValidWorker) { return } // on the other worker
        if (this.dependencies?.empty !== false) { return } // no dependencies
        manager.checkThread() // compatibility with arkui_ace_engine
        const scope = manager.current
        // @SuppressWarnings("implicit-truthiness")
        if (!scope) { return } // outside the incremental update
        if (scope.node === undefined && scope.parent === undefined) { return } // during animation
        throw new Error('prohibited to modify a state when updating a call tree')
    }

    private current(changes?: Changes): Value {
        const change = changes?.getChange<Value>(this)
        return change ? change.load() : this.snapshot
    }

    updateStateSnapshot(changes?: Changes): void {
        if (this.myUpdated) {
            this.myModified = false
            this.manager?.removeDirtyState(this)
        } else {
            this.applyStateSnapshot(this.current(changes))
            this.myUpdated = true
        }
        const dependencies = this.dependencies
        // @SuppressWarnings("implicit-truthiness")
        if (this.myModified && dependencies) {
            dependencies.invalidate()
        }
    }

    protected applyStateSnapshot(newValue: Value): void {
        const oldValue = this.snapshot
        const isModified = ObservableHandler.dropModified(oldValue)
        if (oldValue === newValue) {
            this.myModified = isModified
        } else {
            ObservableHandler.detach<Value>(oldValue, this)
            ObservableHandler.attach<Value>(newValue, this)
            this.snapshot = newValue
            this.myModified = isModified || (this.equivalent?.(oldValue, newValue) !== true)
        }
    }

    get disposed(): boolean {
        return this.manager === undefined
    }

    dispose(): void {
        const manager = this.manager
        if (manager === undefined) { return } // already disposed
        manager.checkForStateDisposing()
        this.manager = undefined
        this.tracker = undefined
        RuntimeProfiler.instance?.stateDisposed(this.global)
        this.dependencies?.clear()
        this.dependencies = undefined
        manager.removeCreatedState(this, this.global, this.name)
    }

    hasDependencies(): boolean {
        return this.dependencies?.empty === false
    }

    toString(): string {
        let str = this.global ? 'GlobalState' : 'LocalState'
        if (this.name !== undefined) { str += '(' + this.name + ')' }
        if (this.disposed) { str += ',disposed' }
        if (this.myModified) { str += ',modified' }
        if (this.manager?.frozen === true) { str += ',frozen' }
        return str + '=' + this.storedValue
    }
}

class StateImpl<Value> extends StateStorage<Value> implements MutableState<Value> {
    constructor(manager: StateManagerImpl, initial: Value, owner?: ManagedScope, equivalent?: Equivalent<Value>, tracker?: ValueTracker<Value>, name?: string) {
        super(manager, initial, owner, equivalent, tracker, name)
    }

    get value(): Value {
        return this.storedValue
    }

    set value(value: Value) {
        this.storedValue = value
    }
}

class ArrayStateImpl<Item> extends StateStorage<Array<Item>> implements ArrayState<Item> {
    constructor(manager: StateManagerImpl, initial: Array<Item>, owner?: ManagedScope, equivalent?: Equivalent<Item>) {
        super(manager, initial, owner, (oldArray: Array<Item>, newArray: Array<Item>): boolean => {
            let i: int = oldArray.length
            if (i !== newArray.length) { return false }
            while (0 < i--) {
                if (isModified<Item>(oldArray[i], newArray[i], equivalent)) { return false }
            }
            return true
        })
    }

    protected override applyStateSnapshot(newValue: Array<Item>): void {
        const modified = isModified<Array<Item>>(this.snapshot, newValue, this.equivalent)
        if (modified) { this.snapshot = newValue }
        this.myModified = modified
    }

    get value(): ReadonlyArray<Item> {
        return this.storedValue
    }

    get length(): int {
        return this.value.length
    }

    set length(value: int) {
        this.mutable.length = value
    }

    at(index: int): Item {
        const array = this.value
        return array[index < 0 ? array.length + index : index]
    }

    get(index: int): Item {
        return this.value[index]
    }

    set(index: int, item: Item): void {
        this.mutable[index] = item
    }

    copyWithin(target: int, start: int, end?: int): Array<Item> {
        return this.mutable.copyWithin(target, start, end)
    }

    fill(value: Item, start?: int, end?: int): Array<Item> {
        return this.mutable.fill(value, start, end)
    }

    pop(): Item | undefined {
        return this.mutable.pop()
    }

    push(...items: Item[]): int {
        return this.mutable.push(...items)
    }

    reverse(): Array<Item> {
        return this.mutable.reverse()
    }

    shift(): Item | undefined {
        return this.mutable.shift()
    }

    sort(comparator?: (a: Item, b: Item) => int): Array<Item> {
        return this.mutable.sort(comparator)
    }

    splice(start: int, deleteCount: int | undefined, ...items: Item[]): Array<Item> {
        const array = this.mutable
        return array.splice(start, deleteCount ?? array.length, ...items)
    }

    unshift(...items: Item[]): int {
        return this.mutable.unshift(...items)
    }

    private get mutable(): Array<Item> {
        super.checkSetProhibited()
        const manager = this.manager
        if (manager) {
            manager.addDirtyState(this)
            this.myUpdated = false
            return manager.journal.getCachedArray<Item>(this, this.snapshot)
        } else {
            this.myModified = true
            return this.snapshot
        }
    }
}

class ParameterImpl<Value> implements Dependent, MutableState<Value> {
    private manager: StateManagerImpl | undefined = undefined
    private dependencies: StateToScopes | undefined = undefined
    private name: string | undefined = undefined
    private _value: Value
    private _modified: boolean = false

    /**
     * @param manager - current state manager to register with
     * @param value - initial state value
     * @param name - name defined for named states only
     */
    constructor(manager: StateManagerImpl, value: Value, name?: string) {
        this.manager = manager
        this.dependencies = new StateToScopes()
        RuntimeProfiler.instance?.parameterCreated()
        this.name = name
        this._value = value
    }

    get modified(): boolean {
        this.dependencies?.register(this.manager?.dependency)
        return this._modified
    }

    get value(): Value {
        this.dependencies?.register(this.manager?.dependency)
        return this._value
    }

    set value(value: Value) {
        this.update(value)
    }

    update(value: Value, equivalent?: Equivalent<Value>): void {
        const isModified = ObservableHandler.dropModified(this._value)
        if (this._value === value) {
            this._modified = isModified
        } else {
            this._modified = isModified || (equivalent?.(this._value, value) !== true)
            this._value = value
        }
        if (this._modified) { this.dependencies?.invalidate() }
    }

    get disposed(): boolean {
        return this.manager === undefined
    }

    dispose(): void {
        const manager = this.manager
        if (manager === undefined) { return } // already disposed
        manager.checkForStateDisposing()
        this.manager = undefined
        RuntimeProfiler.instance?.parameterDisposed()
        this.dependencies?.clear()
        this.dependencies = undefined
    }

    hasDependencies(): boolean {
        return this.dependencies?.empty === false
    }

    toString(): string {
        let str = 'Parameter'
        if (this.name !== undefined) { str += '(' + this.name + ')' }
        if (this.disposed) { str += ',disposed' }
        if (this._modified) { str += ',modified' }
        return str + '=' + this._value
    }
}

class StateManagerImpl implements StateManager {
    private workerId = CoroutineExtras.getWorkerId()
    private stateCreating: string | undefined = undefined
    private readonly stateMutex = new Mutex()
    private readonly namedStates: Map<string, Disposable> = new Map<string, Disposable>()
    private readonly dirtyStates: Set<ManagedState> = new Set<ManagedState>()
    private readonly dirtyScopes: Set<ManagedScope> = new Set<ManagedScope>()
    private invalidScopesCount: int = 0
    current: ManagedScope | undefined = undefined
    external: Dependency | undefined = undefined
    frozen: boolean = false
    private readonly callbacks = markableQueue()
    readonly journal: Journal = new Journal()

    contextData: object | undefined = undefined
    isDebugMode: boolean = false
    private threadCheckerCallback?: () => boolean
    private childManager: Array<StateManagerImpl> = new Array<StateManagerImpl>()
    private parentManager: StateManagerImpl | undefined = undefined

    constructor() {
        RuntimeProfiler.instance?.stateManagerCreated()
    }

    get onValidWorker(): boolean {
        return this.workerId === CoroutineExtras.getWorkerId()
    }

    get currentScope(): IncrementalScopeEx | undefined {
        return this.onValidWorker ? this.current : undefined
    }

    set currentScope(scope: IncrementalScopeEx | undefined) {
        if (!this.onValidWorker) { throw new Error('current scope changing from an invalid worker') }
        if (scope === undefined) {
            this.current = undefined
        } else if (scope instanceof ScopeImpl) {
            this.current = scope
        } else {
            throw new Error('Wrong use of Internal API: unexpected implementation of IncrementalScopeEx')
        }
    }

    reset(): void {
        let disposables: Array<Disposable> | undefined = undefined
        this.stateMutex.lock()
        try {
            if (this.namedStates.size > 0) {
                disposables = Array.from<Disposable>(this.namedStates.values())
                this.namedStates.clear()
            }
            this.dirtyStates.clear()
            this.dirtyScopes.clear()
            this.callbacks.clear()
            this.journal.clear()
            this.frozen = false
        } finally {
            this.stateMutex.unlock()
            if (disposables) {
                let i = disposables.length
                while (0 < i--) {
                    disposables[i].dispose()
                }
            }
        }
    }

    toString(): string {
        const scope = this.onValidWorker ? this.current : undefined
        // @SuppressWarnings("implicit-truthiness")
        return scope ? scope.toHierarchy() : ''
    }

    syncChanges(): void {
        this.childManager.forEach((manager: StateManagerImpl) => {
            manager.syncChanges()
        })
        this.journal.setMarker()
    }

    isUpdateNeeded(): boolean {
        return this.dirtyStates.size > 0
    }

    getInvalidScopes(): int {
        return this.invalidScopesCount
    }

    addInvalidScopes(count: int): void {
        this.invalidScopesCount += count
    }

    updateSnapshot(): int {
        if (!this.onValidWorker) { throw new Error('updateSnapshot called from an invalid worker') }
        this.invalidScopesCount = 0 // reset counter
        this.childManager.forEach((manager: StateManagerImpl) => {
            manager.updateSnapshot()
            this.invalidScopesCount += manager.getInvalidScopes()
        })
        RuntimeProfiler.instance?.updateSnapshotEnter()
        this.checkForStateComputing()
        // optimization: all states are valid and not modified
        if (!this.isUpdateNeeded()) { return 0 }
        let modified: int = 0
        const changes = this.journal.getChanges()
        const states = this.getDirtyStates()
        // @SuppressWarnings("implicit-truthiness")
        if (states) {
            const length = states.length
            for (let i = 0; i < length; i++) {
                states[i].updateStateSnapshot(changes)
                if (states[i].modified) { modified++ }
            }
        }
        changes?.clear()
        RuntimeProfiler.instance?.updateSnapshot(modified, 0)
        // recompute dirty scopes only
        while (this.dirtyScopes.size > 0) {
            const scopes = Array.from<ManagedScope>(this.dirtyScopes)
            this.dirtyScopes.clear()
            const length = scopes.length
            for (let i = 0; i < length; i++) {
                if (scopes[i].modified) { modified++ }
            }
        }
        RuntimeProfiler.instance?.updateSnapshot(modified)
        RuntimeProfiler.instance?.updateSnapshotExit()
        return modified
    }

    updatableNode<Node extends IncrementalNode>(node: Node, update: (context: StateContext) => void, cleanup?: () => void): ComputableState<Node> {
        this.checkForStateComputing()
        return this.updatableNodeEx(node, update, cleanup)
    }

    updatableNodeEx<Node extends IncrementalNode>(node: Node, update: (context: StateContext) => void, cleanup?: () => void): ComputableState<Node> {
        const scope = ScopeImpl.create<Node>(0, 0, 0, (): Node => {
            update(this)
            return node
        }, cleanup === undefined ? undefined : (value: Node | undefined): void => {
            cleanup?.()
        })
        scope.manager = this
        scope.node = node
        scope.nodeRef = node
        scope.dependencies = new StateToScopes()
        RuntimeProfiler.instance?.rootScopeCreated()
        return scope
    }

    computableState<Value>(
        compute: (context: StateContext) => Value,
        cleanup?: (value: Value | undefined) => void
    ): ComputableState<Value> {
        const owner = this.rememberScope('computable state')
        this.checkForStateCreating(owner)
        const scope = ScopeImpl.create<Value>(0, 0, 0, (): Value => compute(this), cleanup)
        scope.manager = this
        scope.dependencies = new StateToScopes()
        RuntimeProfiler.instance?.rootScopeCreated()
        owner?.bindDisposable(scope)
        return scope
    }

    scheduleCallback(callback: () => void): void {
        this.callbacks.addCallback(callback)
    }

    callCallbacks(): void {
        this.callbacks.setMarker()
        this.callbacks.callCallbacks()
    }

    private memoScope(name: string, global?: boolean): ManagedScope | undefined {
        if (global === true) { return undefined } // allow to create global state everywhere
        const scope = this.onValidWorker ? this.current : undefined
        if (global === false && scope === undefined) { throw new Error(`cannot create local ${name} in global context`) }
        return scope
    }

    private rememberScope(name: string, global?: boolean): ManagedScope | undefined {
        const scope = this.memoScope(name, global)
        if (scope?.once === false) { throw new Error(`cannot create local ${name} in memo-context without remember`) }
        return scope
    }

    mutableState<Value>(initial: Value, global?: boolean, equivalent?: Equivalent<Value>, tracker?: ValueTracker<Value>): MutableState<Value> {
        return new StateImpl<Value>(this, initial, this.rememberScope('state', global), equivalent, tracker)
    }

    arrayState<Value>(initial?: ReadonlyArray<Value>, global?: boolean, equivalent?: Equivalent<Value>): ArrayState<Value> {
        return new ArrayStateImpl<Value>(this, initial === undefined ? new Array<Value>() : Array.from<Value>(initial), this.rememberScope('array state', global), equivalent)
    }

    get node(): IncrementalNode | undefined {
        return this.onValidWorker ? this.current?.nodeRef : undefined
    }

    /**
     * Returns the current context scope if it can be invalidated later.
     * This method must have maximal performance,
     * as it is called for each access to a state value.
     * An externally controlled scope takes precedence over the current scope,
     * except for computable scopes used for animation.
     */
    get dependency(): Dependency | undefined {
        if (!this.onValidWorker) { return undefined }
        if (this.stateCreating === undefined) {
            const scope = this.current
            if (scope?.once === false && (scope?.nodeRef === undefined || this.external === undefined)) {
                return scope
            }
        }
        return this.external
    }

    scope<Value>(id: CallsiteID, paramCount: int, lambdaCount: int): IncrementalScope<Value> {
        return this.scopeEx<Value>(id, paramCount, lambdaCount)
    }

    scopeOnce<Value>(id: CallsiteID, cleanup?: (value: Value | undefined) => void): IncrementalScope<Value> {
        return this.scopeEx<Value>(id, 0, 0, undefined, undefined, cleanup, true)
    }

    scopeEx<Value>(
        id: CallsiteID,
        paramCount: int,
        lambdaCount: int,
        create?: () => IncrementalNode,
        compute?: () => Value,
        cleanup?: (value: Value | undefined) => void,
        once?: boolean,
        reuseKey?: string
    ): IncrementalScope<Value> {
        const counters = RuntimeProfiler.instance
        if (counters) {
            create ? counters.build() : counters.compute()
        }
        if (!this.onValidWorker) { throw new Error('prohibited to create scope(' + id.toString(16) + ') from an invalid worker') }
        const scope = this.current
        // @SuppressWarnings("implicit-truthiness")
        if (!scope) { throw new Error('prohibited to create scope(' + id.toString(16) + ') for the top level') }
        return scope.getChildScope<Value>(id, paramCount, lambdaCount, create, compute, cleanup, once, reuseKey)
    }

    controlledScope(id: CallsiteID, invalidate: () => void): ControlledScope {
        return new ControlledScopeImpl(this, invalidate, this.rememberScope('controlled scope'))
    }

    attach<Node extends IncrementalNode>(id: CallsiteID, create: () => Node, update: () => void, cleanup?: () => void): void {
        const scope = this.scopeEx<undefined>(id, 0, 0, create, undefined, cleanup === undefined ? undefined : (value: undefined): void => {
            cleanup?.()
        })
        if (scope.unchanged) {
            scope.cached
        } else {
            update()
            scope.recache(undefined)
        }
    }

    compute<Value>(id: CallsiteID, compute: () => Value, cleanup?: (value: Value | undefined) => void, once?: boolean): Value {
        const scope = this.scopeEx<Value>(id, 0, 0, undefined, undefined, cleanup, once)
        return scope.unchanged ? scope.cached : scope.recache(compute())
    }

    /**
     * @param name - unique state name for this context
     * @param create - the factory to create the initial state value
     * @returns
     */
    namedState<Value>(name: string, create: () => Value, global?: boolean,
        equivalent?: Equivalent<Value>, tracker?: ValueTracker<Value>
    ): MutableState<Value> {
        const owner = this.memoScope('named state', global)
        // @SuppressWarnings("implicit-truthiness")
        let state = owner ? owner.getNamedState<Value>(name) : this.getNamedState<Value>(name)
        // @SuppressWarnings("implicit-truthiness")
        if (state) { return state } // named state is already exist
        this.checkForStateCreating(owner)
        if (this.onValidWorker) { this.stateCreating = name }
        let initial = create()
        if (this.onValidWorker) { this.stateCreating = undefined }
        state = new StateImpl<Value>(this, initial, owner, equivalent, tracker, name)
        // @SuppressWarnings("implicit-truthiness")
        if (owner) {
            owner.setNamedState(name, state)
        } else {
            this.setNamedState(name, state)
        }
        return state
    }

    stateBy<Value>(name: string, global?: boolean): MutableState<Value> | undefined {
        if (global === true) { return this.getNamedState<Value>(name) }
        if (this.onValidWorker) {
            // @SuppressWarnings("implicit-truthiness")
            for (let scope = this.current; scope; scope = scope?.parent) {
                const state = scope?.getNamedState<Value>(name)
                // @SuppressWarnings("implicit-truthiness")
                if (state) { return state }
            }
        }
        return (global === false) ? undefined : this.getNamedState<Value>(name)
    }

    valueBy<Value>(name: string, global?: boolean): Value {
        const state = this.stateBy<Value>(name, global)
        // @SuppressWarnings("implicit-truthiness")
        if (state) { return state.value }
        const scope = this.onValidWorker ? this.current : undefined
        // @SuppressWarnings("implicit-truthiness")
        throw new Error(scope
            ? ('state(' + name + ') is not defined in scope(' + scope.id.toString(16) + ')')
            : ('global state(' + name + ') is not defined'))
    }

    addDirtyScope(state: ManagedScope): void {
        this.dirtyScopes.add(state)
    }

    getDirtyStates(): ReadonlyArray<ManagedState> | undefined {
        this.stateMutex.lock()
        try {
            return this.dirtyStates.size > 0
                ? Array.from<ManagedState>(this.dirtyStates)
                : undefined
        } finally {
            this.stateMutex.unlock()
        }
    }

    addDirtyState(state: ManagedState): void {
        this.stateMutex.lock()
        try {
            this.dirtyStates.add(state)
        } finally {
            this.stateMutex.unlock()
        }
    }

    removeDirtyState(state: ManagedState): void {
        this.stateMutex.lock()
        try {
            this.dirtyStates.delete(state)
        } finally {
            this.stateMutex.unlock()
        }
    }

    removeCreatedState(state: ManagedState, global: boolean, name?: string): void {
        this.stateMutex.lock()
        try {
            if (global && name !== undefined) { this.namedStates.delete(name) }
            this.dirtyStates.delete(state)
        } finally {
            this.stateMutex.unlock()
        }
    }

    setNamedState(name: string, state: Disposable): void {
        this.stateMutex.lock()
        try {
            this.namedStates.set(name, state)
        } finally {
            this.stateMutex.unlock()
        }
    }

    getNamedState<T>(name: string): MutableState<T> | undefined {
        this.stateMutex.lock()
        try {
            const state = this.namedStates.get(name)
            // @SuppressWarnings("unchecked-cast", "implicit-truthiness")
            return state ? state as MutableState<T> : undefined
        } finally {
            this.stateMutex.unlock()
        }
    }

    checkForStateDisposing(): void {
        const scope = this.onValidWorker ? this.current : undefined
        scope?.disposed === false
            ? this.checkForStateComputing()
            : this.checkForStateCreating(scope)
    }

    checkForStateCreating(scope?: ManagedScope): void {
        const name = this.onValidWorker ? this.stateCreating : undefined
        if (name === undefined) { return }
        // @SuppressWarnings("implicit-truthiness")
        throw new Error(scope
            ? ('prohibited when creating state(' + name + ') in scope(' + scope.id.toString(16) + ')')
            : ('prohibited when creating global state(' + name + ')'))
    }

    private checkForStateComputing(): void {
        const scope = this.onValidWorker ? this.current : undefined
        this.checkForStateCreating(scope)
        // @SuppressWarnings("implicit-truthiness")
        if (scope) {
            throw new Error('prohibited when computing scope(' + scope.id.toString(16) + ')')
        }
    }

    setThreadChecker(callback: () => boolean): void {
        this.threadCheckerCallback = callback
    }

    checkThread(): void {
        if (this.isDebugMode) {
            let isUIThread = this.threadCheckerCallback!()
            if (isUIThread !== true) {
                throw new Error('prohibited to modify a state when not in UI thread')
            }
        }
    }

    addChild(child: StateManagerImpl): void {
        this.childManager.push(child)
    }

    removeChild(child: StateManagerImpl): void {
        this.childManager = this.childManager.filter(item => item !== child)
    }

    fork(): StateContext {
        let context = new StateManagerImpl()
        context.parentManager = this
        context.contextData = this.contextData
        return context
    }

    merge<Value>(main: StateContext, rootScope: ComputableState<Value>): void {
        // @SuppressWarnings("unchecked-cast")
        const current = rootScope as ScopeImpl<Value>
        const mainContext = main as StateManagerImpl
        const scope = mainContext.scopeEx<undefined>(9999, 0, 0, () => {
            mainContext.childManager.push(this)
            return current.nodeRef!
        })
        if (scope.unchanged) {
            scope.cached
            return
        }
        current.cascadeParent = scope as ManagedScope
        scope.recache()
    }

    terminate<Value>(rootScope: ComputableState<Value>): void {
        RuntimeProfiler.startTrace(`sub manager terminate`)
        // @SuppressWarnings("unchecked-cast")
        const root = rootScope as ScopeImpl<Value>
        // @SuppressWarnings("unchecked-cast")
        const cascadeScope = root.cascadeParent as ScopeImpl<void>
        cascadeScope.node = undefined
        cascadeScope.nodeRef = undefined
        root.dispose();
        this.parentManager?.removeChild(this);
        this.parentManager = undefined;
        RuntimeProfiler.endTrace()
    }
}

class ScopeImpl<Value> implements ManagedScope, IncrementalScope<Value>, ComputableState<Value> {
    recomputeNeeded: boolean = true
    manager: StateManagerImpl | undefined = undefined
    dependencies: StateToScopes | undefined = undefined
    private _states: ScopeToStates | undefined

    private myCompute: (() => Value) | undefined = undefined
    private myCleanup: ((value: Value | undefined) => void) | undefined = undefined
    private myValue: Value | undefined = undefined
    private myError: Throwable | undefined = undefined
    private myModified: boolean = false
    private myComputed: boolean = false

    private params: FixedArray<Disposable | undefined> | undefined = undefined
    lambdas: FixedArray<Object | undefined> | undefined = undefined
    private statesNamed: Map<string, Disposable> | undefined = undefined
    private disposables: Array<Disposable> | undefined = undefined

    private scopeInternal: ManagedScope | undefined = undefined
    private incremental: ManagedScope | undefined = undefined
    private child: ManagedScope | undefined = undefined

    parentScope: ManagedScope | undefined = undefined
    next: ManagedScope | undefined = undefined

    private _id: CallsiteID = -1
    private _once: boolean = false
    private _node: IncrementalNode | undefined = undefined
    private _nodeRef: IncrementalNode | undefined = undefined
    private _reuseKey?: string  /** need to store on Scope because not obtainable in every @method recache */
    nodeCount: int = 0
    cascadeParent: ManagedScope | undefined = undefined

    // Constructor with (compute?: () => Value, cleanup?: (value: Value | undefined) => void)
    // signature causes es2panda recheck crash, so I have introduced a create
    private constructor() {
        this._states = new ScopeToStates(() => { this.invalidate() })
    }

    get states(): ScopeToStates | undefined {
        return this._states
    }

    static create<V>(id: CallsiteID, paramCount: int, lambdaCount: int, compute?: () => V, cleanup?: (value: V | undefined) => void, reuseKey?: string): ScopeImpl<V> {
        const instance = new ScopeImpl<V>()
        instance._id = id // special type to distinguish scopes
        instance.params = paramCount > 0 ? new FixedArray<Disposable | undefined>(paramCount) : undefined
        instance.lambdas = lambdaCount > 0 ? new FixedArray<Object | undefined>(lambdaCount) : undefined
        instance.myCompute = compute
        instance.myCleanup = cleanup
        instance._reuseKey = reuseKey
        RuntimeProfiler.instance?.scopeCreated()
        return instance
    }

    get id(): CallsiteID {
        return this._id
    }

    get disabledStateUpdates(): boolean {
        const node = this.node
        if (!node) { return false } // enabled for all computable states
        // @SuppressWarnings("implicit-truthiness")
        if (!this.parentScope && !this.myValue) { return false } // enabled for all uninitialized updattable nodes
        const manager = this.manager
        if (!manager) { return false } // disposed
        const scope = manager.current
        manager.current = this
        const disabled = node.disabledStateUpdates
        manager.current = scope
        return disabled
    }

    get node(): IncrementalNode | undefined {
        return this._node
    }

    set node(value: IncrementalNode | undefined) {
        this._node = value
    }

    get nodeRef(): IncrementalNode | undefined {
        return this._nodeRef
    }

    set nodeRef(value: IncrementalNode | undefined) {
        this._nodeRef = value
    }

    public get once(): boolean {
        return this._once
    }

    get parent(): ManagedScope | undefined {
        return this.parentScope
    }

    get firstChild(): ManagedScope | undefined {
        return this.child
    }

    get nextSibling(): ManagedScope | undefined {
        return this.next
    }

    get reuseKey(): string | undefined {
        return this._reuseKey
    }

    invalidateRecursively(predicate?: (scope: ManagedScope) => boolean): void {
        this.recomputeNeeded = true
        // @SuppressWarnings("implicit-truthiness")
        for (let child = this.child; child; child = child?.next) {
            // @SuppressWarnings("implicit-truthiness")
            if (predicate && !predicate(child)) { break }
            if (!child.once) { child.invalidateRecursively(predicate) }
        }
    }

    forceCompleteRerender(): void {
        if (this.manager?.onValidWorker === false) { throw new Error('forceCompleteRerender called from an invalid worker') }
        this.invalidateRecursively()
    }

    bindDisposable(local: Disposable): void {
        let disposables = this.disposables
        if (disposables === undefined) {
            disposables = new Array<Disposable>()
            this.disposables = disposables
        }
        disposables.push(local)
    }

    setNamedState(name: string, state: Disposable): void {
        let statesNamed = this.statesNamed
        if (statesNamed === undefined) {
            statesNamed = new Map<string, Disposable>()
            this.statesNamed = statesNamed
        }
        statesNamed.set(name, state)
    }

    getNamedState<T>(name: string): MutableState<T> | undefined {
        const state = this.statesNamed?.get(name)
        // @SuppressWarnings("unchecked-cast", "implicit-truthiness")
        return state ? state as MutableState<T> : undefined
    }

    getChildScope<Value>(id: CallsiteID, paramCount: int, lambdaCount: int,
        create?: () => IncrementalNode, compute?: () => Value, cleanup?: (value: Value | undefined) => void,
        once?: boolean, reuseKey?: string
    ): ScopeImpl<Value> {
        const manager = this.manager
        if (manager === undefined) {
            throw new Error('prohibited to create scope(' + id.toString(16) + ') within the disposed scope(' + this.id.toString(16) + ')')
        }
        manager.checkForStateCreating()
        const inc = this.incremental
        // @SuppressWarnings("implicit-truthiness")
        const next = inc ? inc.next : this.child
        // @SuppressWarnings("implicit-truthiness")
        for (let child = next; child; child = child.next) {
            if (child.id === id) {
                this.detachChildScopes(child)
                this.incremental = child
                // @SuppressWarnings("unchecked-cast")
                return child as ScopeImpl<Value>
            }
        }
        if (once !== true && this.once) {
            throw new Error('prohibited to create scope(' + id.toString(16) + ') within the remember scope(' + this.id.toString(16) + ')')
        }
        // @SuppressWarnings("implicit-truthiness")
        let reused = reuseKey ? this.nodeRef?.reuse(reuseKey, id) : undefined
        // @SuppressWarnings("unchecked-cast", "implicit-truthiness")
        const scope = reused ? reused as ScopeImpl<Value> : ScopeImpl.create<Value>(id, paramCount, lambdaCount, compute, cleanup, reuseKey)
        scope.manager = manager
        // @SuppressWarnings("implicit-truthiness")
        if (reused) {
            scope._id = id // children scope IDs are independent from Reusable parent
            scope.invalidateRecursively(noIncrementalNode)
        } else if (create) {
            // create node within a scope
            scope._once = true
            manager.current = scope
            if (this.nodeRef === undefined) {
                throw new Error('prohibited to add nodes into computable state')
            }
            scope.node = create()
            manager.current = this
        }
        scope.nodeRef = scope.node ?? this.nodeRef
        scope._once = once === true
        scope.parentScope = this
        scope.next = next
        // @SuppressWarnings("implicit-truthiness")
        if (inc) {
            inc.next = scope
        } else {
            this.child = scope
        }
        this.incremental = scope
        return scope
    }

    private detachChildScopes(last?: ManagedScope): void {
        const inc = this.incremental
        // @SuppressWarnings("implicit-truthiness")
        let child = inc ? inc.next : this.child
        if (child === last) { return }
        // @SuppressWarnings("implicit-truthiness")
        if (inc) {
            inc.next = last
        } else {
            this.child = last
        }
        const manager = this.manager
        if (manager === undefined) { throw new Error('unexpected') }
        const scope = manager.current
        manager.current = undefined // allow to dispose children during recomputation
        while (child !== last) {
            if (child === undefined) { throw new Error('unexpected') }
            this.recycleOrDispose(child)
            child = child.next
        }
        manager.current = scope
    }

    increment(count: int, skip: boolean): void {
        if (count > 0) {
            this.nodeCount += count
            if (skip) { this.nodeRef!.incrementalUpdateSkip(count) }
        }
    }

    get value(): Value {
        if (this.unchanged) { return this.cached }
        let value = this.myValue
        try {
            const compute = this.myCompute
            if (compute === undefined) { throw new Error('Wrong use of Internal API') }
            value = compute()
            this.myError = undefined
        } catch (e) {
            this.myError = e
        // @SuppressWarnings("non-completing-finally")
        } finally {
            return this.recache(value)
        }
    }

    get unchanged(): boolean {
        // @SuppressWarnings("implicit-truthiness")
        if (!this.parentScope) {
            if (this.manager?.onValidWorker === false) { return true }
            this.dependencies?.register(this.manager?.dependency)
        }
        if (this.recomputeNeeded && !this.disabledStateUpdates) {
            this.incremental = undefined
            this.nodeCount = 0
            const manager = this.manager
            if (manager) {
                this.scopeInternal = manager.current
                manager.current = this
            }
            return false
        } else {
            this.parent?.increment(this.node ? 1 : this.nodeCount, true)
            return true
        }
    }

    recache(newValue?: Value): Value {
        const manager = this.manager
        if (manager) {
            manager.current = this.scopeInternal
            this._states?.reset()
        }
        const oldValue = this.myValue
        this.myValue = newValue
        this.myModified = this.myComputed && (newValue !== oldValue)
        const error = this.myError
        this.recomputeNeeded = !!error
        this.detachChildScopes()
        this.parent?.increment(this.node ? 1 : this.nodeCount, false)
        this.node?.incrementalUpdateDone(this.parent?.nodeRef)
        // @SuppressWarnings("implicit-truthiness")
        if (this.myModified && !this.parentScope) { this.dependencies?.invalidate() }
        if (error) { throw error }
        this.myComputed = true
        return this.cached
    }

    get cached(): Value {
        // @SuppressWarnings("unchecked-cast")
        return this.myValue as Value
    }

    param<V>(index: int, value: V): ReadableState<V> {
        return this.paramEx(index, value)
    }

    paramEx<V>(index: int, value: V, equivalent?: Equivalent<V>, name?: string, contextLocal: boolean = false): ReadableState<V> {
        const manager = this.manager
        const params = this.params
        if (manager === undefined || params === undefined) {
            throw new Error('Wrong use of Internal API')
        }
        const param = params[index]
        if (param instanceof ParameterImpl) {
            // @SuppressWarnings("unchecked-cast")
            const state = param as ParameterImpl<V>
            if (contextLocal && name !== undefined && state !== this.getNamedState<V>(name)) {
                throw new Error('name was unexpectedly changed to ' + name)
            }
            state.update(value, equivalent)
            return state
        } else {
            const state = new ParameterImpl<V>(manager, value, name)
            params[index] = state
            if (contextLocal && name !== undefined) {
                this.setNamedState(name, state)
            }
            return state
        }
    }

    get modified(): boolean {
        if (this.recomputeNeeded) {
            this.value
        // @SuppressWarnings("implicit-truthiness")
        } else if (!this.parentScope) {
            this.dependencies?.register(this.manager?.dependency)
        }
        return this.myModified
    }

    invalidate(): void {
        const current = this.manager?.currentScope // parameters can update snapshot during recomposition
        let scope: ManagedScope = this
        // @SuppressWarnings("implicit-truthiness")
        if (!current && scope.node && scope.parent && scope.recomputeNeeded) {
            this.manager?.addInvalidScopes(-1) // counter will be incremented later
            // invalidate parent scope if node can disable state updates
            scope.recomputeNeeded = false
        }
        while (true) {
            if (scope === current) { break } // parameters should not invalidate whole hierarchy
            if (!scope.recomputeNeeded) {
                RuntimeProfiler.instance?.invalidation()
                this.manager?.addInvalidScopes(1) // increment counter of invalid scopes
            // @SuppressWarnings("implicit-truthiness")
            } else if (!current) {
                break // all parent scopes were already invalidated
            }
            scope.recomputeNeeded = true
            // @SuppressWarnings("implicit-truthiness")
            if (!current && scope.disabledStateUpdates) {
                break // do not invalidate parent scope if disabled
            }
            const parent = scope.parent
            // @SuppressWarnings("implicit-truthiness")
            if (parent) {
                // Improve:/DEBUG: investigate a case when invalid node has valid parent
                // Button.IsHovered does not work properly with the optimization above
                scope = parent
            } else {
                scope.getCascadeParent()?.invalidate();
                // mark top-level computable state as dirty if it has dependencies.
                // they will be recomputed during the snapshot updating.
                // we do not recompute other computable states and updatable nodes.
                if (scope.hasDependencies()) {
                    this.manager?.addDirtyScope(scope)
                }
                break
            }
        }
    }

    getCascadeParent(): ManagedScope | undefined {
        return this.cascadeParent
    }

    private recycleOrDispose(child: ManagedScope): void {
        const key = child.reuseKey
        const node = this._nodeRef
        if (key !== undefined && key.length != 0 && node !== undefined && !node.disposed && node.recycle(key, child, child.id)) {
            // if parent node is also disposed, the recycled scopes would dispose in the ReusablePool
            if (!child.node) { throw Error('reusable scope does not have a node') }
            child.node!.detach()
        } else {
            child.dispose()
        }
    }

    get disposed(): boolean {
        return this.manager === undefined
    }

    dispose(): void {
        const manager = this.manager
        if (manager === undefined) { return } // already disposed
        manager.checkForStateDisposing()
        let error: Throwable | undefined = undefined
        this.manager = undefined
        this._states?.clear()
        this._states = undefined
        RuntimeProfiler.instance?.scopeDisposed()
        if (this.dependencies) {
            RuntimeProfiler.instance?.rootScopeDisposed()
        }
        this.dependencies?.clear()
        this.dependencies = undefined
        const scope = manager.current
        manager.current = this
        try {
            this.myCleanup?.(this.myValue)
        } catch (cause) {
            error = cause
        }
        // dispose parent after its children to allow recycling a child tree
        if (this.node) { this.node!.disposing = true }
        // @SuppressWarnings("implicit-truthiness")
        for (let child = this.child; child; child = child.next) {
            this.recycleOrDispose(child)
        }
        this.child = undefined
        this.parentScope = undefined
        this.node?.dispose()
        this.node = undefined
        this.nodeRef = undefined
        this.scopeInternal = undefined
        const disposables = this.disposables
        if (disposables) {
            this.disposables = undefined
            let i = disposables.length
            while (0 < i--) {
                disposables[i].dispose()
            }
        }
        const params = this.params
        if (params) {
            this.params = undefined
            let i = params.length
            while (0 < i--) {
                params[i]?.dispose()
            }
        }
        manager.current = scope
        this.myModified = false
        if (error) { throw error }
    }

    hasDependencies(): boolean {
        return this.dependencies?.empty === false
    }

    toString(): string {
        let str: string = this.id.toString(16)
        if (this.once) { str += ' remember...' }
        const node = this.node
        if (node) { str += ' ' + Type.of(node).getName() }
        if (this === this.manager?.currentScope) { str += ' (*)' }
        return str
    }

    toHierarchy(): string {
        return toNodeHierarchy(this)
    }
}

class ControlledScopeImpl implements Dependency, ControlledScope {
    private manager: StateManagerImpl | undefined
    private old: Dependency | undefined = undefined
    private _states: ScopeToStates | undefined

    constructor(manager: StateManagerImpl, invalidate: () => void, owner?: ManagedScope) {
        this.manager = manager
        this._states = new ScopeToStates(invalidate)
        owner?.bindDisposable(this)
    }

    get states(): ScopeToStates | undefined {
        return this._states
    }

    get disposed(): boolean {
        return this.manager === undefined
    }

    dispose(): void {
        const manager = this.manager
        if (manager === undefined) { return } // already disposed
        manager.checkForStateDisposing()
        this.manager = undefined
        this._states?.clear()
        this._states = undefined
    }

    enter(): void {
        const manager = this.manager
        if (manager === undefined) { throw new Error('ControlledScope is already disposed') }
        if (!manager.onValidWorker) { throw new Error('ControlledScope entering from an invalid worker') }
        this.old = manager.external
        manager.external = this
    }

    leave(): void {
        const manager = this.manager
        if (manager === undefined) { throw new Error('ControlledScope is already disposed') }
        if (!manager.onValidWorker) { throw new Error('ControlledScope leaving from an invalid worker') }
        if (manager.external !== this) { throw new Error('ControlledScope leaving is not the current one') }
        manager.external = this.old
        this.old = undefined
        this._states?.reset()
    }
}

function isModified<Value>(oldV: Value, newV: Value, equivalent?: Equivalent<Value>): boolean {
    return (oldV !== newV) && (equivalent?.(oldV, newV) !== true)
}

function noIncrementalNode(scope: ManagedScope): boolean {
    return scope.node === undefined
}
