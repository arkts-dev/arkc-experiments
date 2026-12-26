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

/** Intended to observe objects with their content. */
export interface Observable {
    /** Called when the observable value is accessed. */
    onAccess(): void
    /** Called when the observable value is modified. */
    onModify(): void
}

function onAccess(observable: Observable): void {
    observable.onAccess()
}

function onModify(observable: Observable): void {
    observable.onModify()
}

/** @internal */
export class ObservableHandler implements Observable {
    private static handlers: WeakMap<Object, ObservableHandler> | undefined = undefined

    /**
     * Returns a target value derived from the given value.
     * If the specified value is a custom proxy object,
     * the target object is returned.
     * <p>
     * This method is typically used to normalize keys
     * before inserting or looking up entries in a map,
     * ensuring that proxies do not cause key mismatches.
     *
     * @param value - the object to be used as a potential map key; may be a proxy
     * @return the target object if `value` is a proxy object, otherwise the `value` itself
     */
    static key(value: Object): Object {
        return value
    }

    /**
     * Finds a previously installed observable handler for the given value.
     * If an observable handler has been previously associated with this value,
     * that handler is returned.
     *
     * @param value - the value whose associated observable handler is to be retrieved
     * @return the corresponding observable handler, or `undefined` if it is not installed
     */
    static find(value: Object): ObservableHandler | undefined {
        return ObservableHandler.handlers?.get(ObservableHandler.key(value))
    }

    /**
     * Finds a previously installed observable handler for the given value.
     * If the specified value is a reference type
     * (i.e., non-primitive, non-null and not a primitive wrapper),
     * and an observable handler has been previously associated with this value,
     * that handler is returned.
     *
     * @param value - the value whose associated observable handler is to be retrieved
     * @return the corresponding observable handler, or `undefined` if it is not installed
     */
    private static findIfObject<Value>(value: Value): ObservableHandler | undefined {
        const handlers = ObservableHandler.handlers
        // @SuppressWarnings("implicit-truthiness")
        return handlers && value instanceof Object
            ? handlers.get(ObservableHandler.key(value))
            : undefined
    }

    /**
     * Attaches the specified observable object to the given value.
     * If an observable handler has been previously associated with the given value,
     * this method adds the provided observable to that handler's internal set.
     * This allows multiple observable objects to be attached to the same value.
     *
     * @param value - the value to which the observable object should be attached
     * @param observable - the observable object to attach
     * @see #findIfObject
     */
    static attach<Value>(value: Value, observable: Observable): void {
        ObservableHandler.findIfObject(value)?.observables.add(observable)
    }

    /**
     * Detaches the specified observable object from the given value.
     * If an observable handler has been previously associated with the given value,
     * this method removes the provided observable from that handler's internal set.
     *
     * @param value - the value to which the observable object should be detached
     * @param observable - the observable object to detach
     * @see #findIfObject
     */
    static detach<Value>(value: Value, observable: Observable): void {
        ObservableHandler.findIfObject(value)?.observables.delete(observable)
    }

    /**
     * Links the given value and the specified observable handler.
     * After this method is called, the observable handler becomes associated with the object,
     * allowing attaching/detaching observables later.
     *
     * @param value -  the object to link with the handler
     * @param handler - the observable handler to be associated to the object
     */
    static installOn(value: Object, observable: ObservableHandler): void {
        let handlers = ObservableHandler.handlers
        if (!handlers) {
            handlers = new WeakMap<Object, ObservableHandler>()
            ObservableHandler.handlers = handlers
        }
        handlers.set(ObservableHandler.key(value), observable)
    }

    static dropModified<Value>(value: Value): boolean {
        const handler = ObservableHandler.findIfObject(value)
        if (!handler) return false
        const result = handler._modified
        handler._modified = false
        return result
    }

    private readonly parents = new Set<ObservableHandler>()
    private readonly children = new Map<ObservableHandler, number>()
    private readonly observables = new Set<Observable>()
    private readonly observed: boolean
    private _modified = false

    constructor(parent?: ObservableHandler, observed: boolean = false) {
        this.observed = observed
        if (parent) this.addParent(parent)
    }

    onAccess(): void {
        this.observables.forEach(onAccess)
    }

    onModify(): void {
        const set = new Set<ObservableHandler>()
        this.collect(true, set)
        set.forEach((handler: ObservableHandler) => {
            handler._modified = true
            this.observables.forEach(onModify)
        })
    }

    addParent(parent: ObservableHandler): void {
        const count = parent.children.get(this) ?? 0
        parent.children.set(this, count + 1)
        this.parents.add(parent)
    }

    hasChild(child: ObservableHandler): boolean {
        return this.children.has(child)
    }

    removeParent(parent: ObservableHandler): void {
        const count = parent.children.get(this) ?? 0
        if (count > 1) {
            parent.children.set(this, count - 1)
        }
        else if (count == 1) {
            parent.children.delete(this)
            this.parents.delete(parent)
        }
    }

    removeChild<Value>(value: Value): void {
        ObservableHandler.findIfObject(value)?.removeParent(this)
    }

    withinObserved(guards?: Set<ObservableHandler>): boolean {
        if (this.observed) { return true }
        if (this.parents.size > 0) {
            if (!guards || !guards.has(this)) {
                if (!guards) { guards = new Set<ObservableHandler>() }
                guards.add(this) // handler is already guarded
                for (const it of this.parents.keys()) {
                    if (it.withinObserved(guards)) return true
                }
            }
        }
        return false
    }

    private collect(all: boolean, guards: Set<ObservableHandler>): Set<ObservableHandler> {
        if (guards.has(this)) return guards // already collected
        guards.add(this) // handler is already guarded
        this.parents.forEach((handler: ObservableHandler) => { handler.collect(all, guards) })
        if (all) this.children.forEach((_count: number, handler: ObservableHandler) => { handler.collect(all, guards) })
        return guards
    }
}
