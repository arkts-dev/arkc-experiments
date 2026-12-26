/*
 * Copyright (c) 2022-2025 Huawei Device Co., Ltd.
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

import { Type, reflect } from "arkruntime";

export function getObservableTarget(value: Object): Object {
    // do not use proxy for own observables
    if (value instanceof ObservableArray
        || value instanceof ObservableDate
        || value instanceof ObservableMap
        || value instanceof ObservableSet) {
        return value
    }
    return  getProxyHandler(value)?.getTarget() ?? value
}

/**
 * Data class decorator that makes all child fields trackable.
 */
export function Observed(): void {
    throw new Error("TypeScript class decorators are not supported yet")
}

/** @internal */
export interface Observable {
    /** It is called when the observable value is accessed. */
    onAccess(): void
    /** It is called when the observable value is modified. */
    onModify(): void
}

/** @internal */
export class ObservableHandler implements Observable {
    private static handlers: WeakMap<Object, ObservableHandler> | undefined = undefined

    private parents = new Set<ObservableHandler>()
    private children = new Map<ObservableHandler, number>()

    private readonly observables = new Set<Observable>()
    private _modified = false

    readonly observed: boolean
    constructor(parent?: ObservableHandler, observed: boolean = false) {
        this.observed = observed
        if (parent) this.addParent(parent)
    }

    onAccess(): void {
        if (this.observables.size > 0) {
            const it = this.observables.keys()
            while (true) {
                const result = it.next()
                if (result.done) break
                result.value?.onAccess()
            }
        }
    }

    onModify(): void {
        const set = new Set<ObservableHandler>()
        this.collect(true, set)
        set.forEach((handler: ObservableHandler) => {
            handler._modified = true
            if (handler.observables.size > 0) {
                const it = handler.observables.keys()
                while (true) {
                    const result = it.next()
                    if (result.done) break
                    result.value?.onModify()
                }
            }
        })
    }

    static dropModified<Value>(value: Value): boolean {
        const handler = ObservableHandler.findIfObject(value)
        if (!handler) return false
        const result = handler._modified
        handler._modified = false
        return result
    }

    /** Adds the specified `observable` to the handler corresponding to the given `value`. */
    static attach<Value>(value: Value, observable: Observable): void {
        const handler = ObservableHandler.findIfObject(value)
        if (handler) handler.observables.add(observable)
    }

    /** Deletes the specified `observable` from the handler corresponding to the given `value`. */
    static detach<Value>(value: Value, observable: Observable): void {
        const handler = ObservableHandler.findIfObject(value)
        if (handler) handler.observables.delete(observable)
    }

    /** @returns the handler corresponding to the given `value` if it was installed */
    private static findIfObject<Value>(value: Value): ObservableHandler | undefined {
        const handlers = ObservableHandler.handlers
        // @SuppressWarnings("implicit-truthiness")
        return handlers && value instanceof Object ? handlers.get(getObservableTarget(value)) : undefined
    }

    /**
     * @param value - any non-null object including arrays
     * @returns an observable handler or `undefined` if it is not installed
     */
    static find(value: Object): ObservableHandler | undefined {
        const handlers = ObservableHandler.handlers
        return handlers ? handlers.get(getObservableTarget(value)) : undefined
    }

    /**
     * @param value - any non-null object including arrays
     * @param observable - a handler to install on this object
     * @throws an error if observable handler cannot be installed
     */
    static installOn(value: Object, observable?: ObservableHandler): void {
        let handlers = ObservableHandler.handlers
        if (!handlers) {
            handlers = new WeakMap<Object, ObservableHandler>()
            ObservableHandler.handlers = handlers
        }
        observable
            ? handlers.set(getObservableTarget(value), observable)
            : handlers.delete(getObservableTarget(value))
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
        const child = ObservableHandler.findIfObject(value)
        if (child) child.removeParent(this)
    }

    private collect(all: boolean, guards: Set<ObservableHandler>): Set<ObservableHandler> {
        if (guards.has(this)) return guards // already collected
        guards.add(this) // handler is already guarded
        this.parents.forEach((handler: ObservableHandler) => { handler.collect(all, guards) })
        if (all) this.children.forEach((_count: number, handler: ObservableHandler) => { handler.collect(all, guards) })
        return guards
    }

    static contains(observable: ObservableHandler, guards?: Set<ObservableHandler>): boolean {
        if (observable.observed) return true
        if (!guards) guards = new Set<ObservableHandler>() // create if needed
        else if (guards.has(observable)) return false // already checked
        guards.add(observable) // handler is already guarded
        for (const it of observable.parents.keys()) {
            if (ObservableHandler.contains(it, guards)) return true
        }
        return false
    }
}

/** @internal */
export function observableProxyArray<Value>(...value: Value[]): Array<Value> {
    return observableProxy(Array.of<Value>(...value))
}

function observableProxyArrayElements<Value>(value: Array<Value>, parent: ObservableHandler, observed: boolean): void {
    for (let index = 0; index < value.length; index++) {
        value[index] = observableProxy(value[index], parent, observed, false)
    }
}

/** @internal */
export function observableProxy<Value>(value: Value, parent?: ObservableHandler, observed?: boolean, strict: boolean = true): Value {
    if (value instanceof ObservableHandler) return value as Value // do not proxy a marker itself
    if (value == null || !(value instanceof Object)) return value as Value // only non-null object can be observable
    const observable = ObservableHandler.find(value as Object)
    if (observable) {
        if (parent) {
            if (strict) observable.addParent(parent)
            // @SuppressWarnings("implicit-truthiness")
            if (!observed) observed = ObservableHandler.contains(parent)
        }
        // @SuppressWarnings("implicit-truthiness")
        if (observed) {
            if (value instanceof Array) {
                observableProxyArrayElements(value, observable, observed)
            } else {
                // Improve: proxy fields of the given object
            }
        }
        return value as Value
    }
    if (value instanceof Array) {
        // @SuppressWarnings("unchecked-cast")
        return ObservableArray(value, parent, observed) as Value
    } else if (value instanceof Map) {
        // @SuppressWarnings("unchecked-cast")
        return ObservableMap(value, parent, observed) as Value
    } else if (value instanceof Set) {
        // @SuppressWarnings("unchecked-cast")
        return ObservableSet(value, parent, observed) as Value
    } else if (value instanceof Date) {
        // @SuppressWarnings("unchecked-cast")
        return ObservableDate(value, parent, observed) as Value
    }

    // There is no need for this at the moment, monitoring of class properties is implemented via IStateMgmtFactory.makeMutableStateMeta
    // const valueType = Type.of(value)
    // Improve: Fatal error on using proxy with generic types
    // see: panda issue #26492
    // if (valueType instanceof ClassType && !(value instanceof BaseEnum) && !(value instanceof Tuple)) {
    //     if (valueType.hasEmptyConstructor()) {
    //         try {
    //             const result = proxy.Proxy.create(value as Object, new CustomProxyHandler<Object>()) as Value
    //             ObservableHandler.installOn(result as Object, new ObservableHandler(parent))
    //             return result
    //         } catch (error) {
    //             console.error(error)
    //         }
    //     } else {
    //         throw new Error(`Class '${valueType.getName()}' must contain a default constructor`)
    //     }
    // }
    return value as Value
}

function proxyChildrenOnly<T>(array: T[], parent: ObservableHandler, observed?: boolean) {
    for (let i = 0; i < array.length; i++) {
        // @SuppressWarnings("implicit-truthiness")
        if (!observed) observed = ObservableHandler.contains(parent)
        array[i] = observableProxy(array[i], parent, observed)
    }
}

class ObservableArray<T> extends Array<T> {
    static $_invoke<T>(array: Array<T>, parent?: ObservableHandler, observed?: boolean): Array<T> {
        return new ObservableArray<T>(array, parent, observed);
    }

    constructor(array: Array<T>, parent?: ObservableHandler, observed?: boolean) {
        super()
        const handler = new ObservableHandler(parent)
        for (let i = 0; i < array.length; i++) {
            // @SuppressWarnings("implicit-truthiness")
            if (!observed) observed = ObservableHandler.contains(handler)
            super.$_set(i, observableProxy(array[i], handler, observed))
        }
        ObservableHandler.installOn(this, handler)
    }

    private get handler(): ObservableHandler | undefined {
        return ObservableHandler.find(this)
    }

    override get length(): int {
        this.handler?.onAccess()
        return super.length
    }

    override set length(length: int) {
        super.length = length
        this.handler?.onModify()
    }

    override at(index: int): T {
        this.handler?.onAccess()
        return super.at(index)
    }

    override $_get(index: int): T {
        this.handler?.onAccess()
        return super.$_get(index)
    }

    override $_set(index: int, value: T): void {
        const handler = this.handler
        if (handler) {
            handler.removeChild(super.$_get(index))
            value = observableProxy(value, handler)
        }
        super.$_set(index, value)
        handler?.onModify()
    }

    override copyWithin(target: int, start: int, end?: int): this {
        super.copyWithin(target, start, end)
        this.handler?.onModify()
        return this
    }

    override fill(value: T, start?: int, end?: int): this {
        const handler = this.handler
        if (handler) {
            value = observableProxy(value, handler)
        }
        super.fill(value, start, end)
        handler?.onModify()
        return this
    }

    override pop(): T | undefined {
        const handler = this.handler
        const result = super.pop()
        handler?.onModify()
        // @SuppressWarnings("implicit-truthiness")
        if (result) {
            handler?.removeChild(result)
        }
        return result
    }

    override pushArray(...items: T[]): int {
        const handler = this.handler
        if (handler) {
            proxyChildrenOnly(items, handler)
        }
        const result = super.pushArray(...items)
        handler?.onModify()
        return result
    }

    override pushOne(value: T): int {
        const handler = this.handler
        if (handler) {
            value = observableProxy(value, handler)
        }
        const result = super.pushOne(value)
        handler?.onModify()
        return result
    }

    override reverse(): this {
        super.reverse()
        this.handler?.onModify()
        return this
    }

    override shift(): T | undefined {
        const handler = this.handler
        const result = super.shift()
        // @SuppressWarnings("implicit-truthiness")
        if (result) handler?.removeChild(result)
        handler?.onModify()
        return result
    }

    override sort(comparator?: (a: T, b: T) => int): this {
        super.sort(comparator)
        this.handler?.onModify()
        return this
    }

    override splice(index: int, count: int | undefined, ...items: T[]): Array<T> {
        const handler = this.handler
        if (handler) {
            proxyChildrenOnly(items, handler)
            const result = super.splice(index, count, ...items)
            for (let i = 0; i < result.length; i++) {
                handler.removeChild(result[i])
            }
            handler.onModify()
            return result
        }
        return super.splice(index, count, ...items)
    }

    override unshift(...items: T[]): int {
        const handler = this.handler
        if (handler) {
            proxyChildrenOnly(items, handler)
        }
        const result = super.unshift(...items)
        handler?.onModify()
        return result
    }

    override keys(): IterableIterator<int> {
        this.handler?.onAccess()
        return super.keys()
    }

    // === methods with uncompatible implementation ===

    override filter(predicate: (value: T, index: int, array: Array<T>) => boolean): Array<T> {
        this.handler?.onAccess()
        return super.filter(predicate)
    }

    override flat<U>(depth: int): Array<U> {
        this.handler?.onAccess()
        return super.flat<U>(depth)
    }

    override flatMap<U>(fn: (v: T, k: int, arr: Array<T>) => U | ReadonlyArray<U>): Array<U> {
        this.handler?.onAccess()
        return super.flatMap<U>(fn)
    }

    // === methods common among all arrays ===

    override concat(...items: FixedArray<ArrayLike<T>>): Array<T> {
        this.handler?.onAccess()
        return super.concat(...items)
    }

    override find(predicate: (value: T, index: int, array: Array<T>) => boolean): T | undefined {
        this.handler?.onAccess()
        return super.find(predicate)
    }

    override findIndex(predicate: (value: T, index: int, array: Array<T>) => boolean): int {
        this.handler?.onAccess()
        return super.findIndex(predicate)
    }

    override findLast(predicate: (elem: T, index: int, array: Array<T>) => boolean): T | undefined {
        this.handler?.onAccess()
        return super.findLast(predicate)
    }

    override every(predicate: (value: T, index: int, array: Array<T>) => boolean): boolean {
        this.handler?.onAccess()
        return super.every(predicate)
    }

    override some(predicate: (value: T, index: int, array: Array<T>) => boolean): boolean {
        this.handler?.onAccess()
        return super.some(predicate)
    }

    override findLastIndex(predicate: (element: T, index: int, array: Array<T>) => boolean): int {
        this.handler?.onAccess()
        return super.findLastIndex(predicate)
    }

    override reduce(callbackfn: (previousValue: T, currentValue: T, index: int, array: Array<T>) => T): T {
        this.handler?.onAccess()
        return super.reduce(callbackfn)
    }

    override reduce<U = T>(callbackfn: (previousValue: U, currentValue: T, index: int, array: Array<T>) => U, initialValue: U): U {
        this.handler?.onAccess()
        return super.reduce<U>(callbackfn, initialValue)
    }

    override reduceRight(callbackfn: (previousValue: T, currentValue: T, index: int, array: Array<T>) => T): T {
        this.handler?.onAccess()
        return super.reduceRight(callbackfn)
    }

    override reduceRight<U>(callbackfn: (previousValue: U, currentValue: T, index: int, array: Array<T>) => U, initialValue: U): U {
        this.handler?.onAccess()
        return super.reduceRight<U>(callbackfn, initialValue)
    }

    override forEach(callbackfn: (value: T, index: int, array: Array<T>) => void): void {
        this.handler?.onAccess()
        super.forEach(callbackfn)
    }

    override slice(start?: int, end?: int): Array<T> {
        this.handler?.onAccess()
        return super.slice(start, end)
    }

    override lastIndexOf(searchElement: T, fromIndex?: int): int {
        this.handler?.onAccess()
        return super.lastIndexOf(searchElement, fromIndex)
    }

    override join(sep?: String): string {
        this.handler?.onAccess()
        return super.join(sep)
    }

    override toLocaleString(locales?: Intl.LocalesArgument, options?: object): string {
        this.handler?.onAccess()
        return super.toLocaleString(locales, options)
    }

    override toSpliced(start: int, delete: int, ...items: FixedArray<T>): Array<T> {
        this.handler?.onAccess()
        return super.toSpliced(start, delete, ...items)
    }

    override includes(val: T, fromIndex?: int): boolean {
        this.handler?.onAccess()
        return super.includes(val, fromIndex)
    }

    override indexOf(val: T, fromIndex?: int): int {
        this.handler?.onAccess()
        return super.indexOf(val, fromIndex)
    }

    override toSorted(): Array<T> {
        this.handler?.onAccess()
        return super.toSorted()
    }

    override toSorted(comparator: (a: T, b: T) => int): Array<T> {
        this.handler?.onAccess()
        return super.toSorted(comparator)
    }

    override toReversed(): Array<T> {
        this.handler?.onAccess()
        return super.toReversed()
    }

    override with(index: int, value: T): Array<T> {
        this.handler?.onAccess()
        return super.with(index, value)
    }

    override values(): IterableIterator<T> {
        this.handler?.onAccess()
        return super.values()
    }

    override entries(): IterableIterator<[int, T]> {
        this.handler?.onAccess()
        return super.entries()
    }

    override map<U>(callbackfn: (value: T, index: int, array: Array<T>) => U): Array<U> {
        this.handler?.onAccess()
        return super.map<U>(callbackfn)
    }
}

class ObservableMap<T, V> extends Map<T, V> {
    static $_invoke<T, V>(data: Map<T, V>, parent?: ObservableHandler, observed?: boolean): Map<T, V> {
        return new ObservableMap<T, V>(data, parent, observed);
    }

    constructor(data: Map<T, V>, parent?: ObservableHandler, observed?: boolean) {
        super()
        const handler = new ObservableHandler(parent)
        for (let item: [T, V] of data.entries()) {
            // @SuppressWarnings("implicit-truthiness")
            if (!observed) observed = ObservableHandler.contains(handler)
            super.set(item[0], observableProxy(item[1], handler, observed))
        }
        ObservableHandler.installOn(this, handler)
    }

    private get handler(): ObservableHandler | undefined {
        return ObservableHandler.find(this)
    }

    override get size(): int {
        this.handler?.onAccess()
        return super.size
    }

    override has(key: T): boolean {
        this.handler?.onAccess()
        return super.has(key)
    }

    override get(key: T): V | undefined {
        this.handler?.onAccess()
        return super.get(key)
    }

    override set(key: T, value: V): this {
        const handler = this.handler
        if (handler) {
            const prev = super.get(key)
            // @SuppressWarnings("implicit-truthiness")
            if (prev) handler.removeChild(prev)
            value = observableProxy(value, handler)
        }
        super.set(key, value)
        handler?.onModify()
        return this
    }

    override delete(key: T): boolean {
        const handler = this.handler
        if (handler) {
            const value = super.get(key)
            // @SuppressWarnings("implicit-truthiness")
            if (value) handler.removeChild(value)
        }
        const result = super.delete(key)
        handler?.onModify()
        return result
    }

    override clear() {
        const handler = this.handler
        if (handler) {
            for (let value of super.values()) {
                handler.removeChild(value)
            }
        }
        super.clear()
        handler?.onModify()
    }

    override keys(): IterableIterator<T> {
        this.handler?.onAccess()
        return super.keys()
    }

    override values(): IterableIterator<V> {
        this.handler?.onAccess()
        return super.values()
    }

    override $_iterator(): IterableIterator<[T, V]> {
        this.handler?.onAccess()
        return super.$_iterator()
    }

    override entries(): IterableIterator<[T, V]> {
        this.handler?.onAccess()
        return super.entries()
    }

    override forEach(callbackfn: (value: V, key: T, map: Map<T, V>) => void) {
        this.handler?.onAccess()
        super.forEach(callbackfn)
    }

    override toString(): string {
        this.handler?.onAccess()
        return super.toString()
    }
}

class ObservableSet<T> extends Set<T> {
    private readonly elements: Map<T, T>

    static $_invoke<T>(data: Set<T>, parent?: ObservableHandler, observed?: boolean): Set<T> {
        return new ObservableSet<T>(data, parent, observed);
    }

    constructor(data: Set<T>, parent?: ObservableHandler, observed?: boolean) {
        this.elements = new Map<T, T>()
        const handler = new ObservableHandler(parent)
        for (let item of data.values()) {
            // @SuppressWarnings("implicit-truthiness")
            if (!observed) observed = ObservableHandler.contains(handler)
            this.elements.set(item, observableProxy(item, handler, observed))
        }
        ObservableHandler.installOn(this, handler)
    }

    private get handler(): ObservableHandler | undefined {
        return ObservableHandler.find(this)
    }

    override toString(): string {
        return new Set<T>(this.elements.keys()).toString()
    }

    override get size(): int {
        this.handler?.onAccess()
        return this.elements.size
    }

    override has(value: T): boolean {
        this.handler?.onAccess()
        return this.elements.has(value)
    }

    override add(value: T): this {
        const handler = this.handler
        let observable = value
        let modified = !this.elements.has(value)
        if (handler) {
            const prev = this.elements.get(value)
            // @SuppressWarnings("implicit-truthiness")
            if (prev) handler.removeChild(prev)
            observable = observableProxy(value)
        }
        this.elements.set(value, observable)
        if (modified) handler?.onModify()
        return this
    }

    override delete(value: T): boolean {
        const handler = this.handler
        if (handler) {
            const prev = this.elements.get(value)
            // @SuppressWarnings("implicit-truthiness")
            if (prev) handler.removeChild(prev)
        }
        const result = this.elements.delete(value)
        handler?.onModify()
        return result
    }

    override clear() {
        const handler = this.handler
        if (handler) {
            for (let value of this.elements.values()) {
                handler.removeChild(value)
            }
        }
        this.elements.clear()
        handler?.onModify()
    }

    override keys(): IterableIterator<T> {
        return this.values()
    }

    override values(): IterableIterator<T> {
        this.handler?.onAccess()
        return this.elements.values()
    }

    override $_iterator(): IterableIterator<T> {
        return this.values()
    }

    override entries(): IterableIterator<[T, T]> {
        this.handler?.onAccess()
        return new MappingIterator<T, [T, T]>(this.elements.values(), (item) => [item, item])
    }

    override forEach(callbackfn: (value: T, key: T, set: Set<T>) => void) {
        this.handler?.onAccess()
        const it = this.elements.values()
        while (true) {
            const item = it.next()
            if (item.done) return
            // @SuppressWarnings("unchecked-cast")
            callbackfn(item.value as T, item.value as T, this)
        }
    }
}

class MappingIterator<T, V> implements IterableIterator<V> {
    private it: IterableIterator<T>
    private mapper: (value: T) => V

    constructor(it: IterableIterator<T>, fn: (value: T) => V) {
        this.it = it
        this.mapper = fn
    }

    override next(): IteratorResult<V> {
        const item = this.it.next()
        if (item.done) return new IteratorResult<V>()
        // @SuppressWarnings("unchecked-cast")
        return new IteratorResult<V>(this.mapper(item.value as T))
    }

    override $_iterator(): IterableIterator<V> {
        return this
    }
}

class ObservableDate extends Date {
    static $_invoke(value: Date, parent?: ObservableHandler, observed?: boolean): Date {
        return new ObservableDate(value, parent, observed);
    }

    constructor(value: Date, parent?: ObservableHandler, observed?: boolean) {
        super(value)
        const handler = new ObservableHandler(parent)
        ObservableHandler.installOn(this, handler)
    }

    private get handler(): ObservableHandler | undefined {
        return ObservableHandler.find(this)
    }

    override isDateValid(): boolean {
        this.handler?.onAccess()
        return super.isDateValid()
    }

    override valueOf(): long {
        this.handler?.onAccess()
        return super.valueOf()
    }

    override toLocaleTimeString(): string {
        this.handler?.onAccess()
        return super.toLocaleTimeString()
    }

    override toLocaleString(locales?: Intl.LocalesArgument, options?: object): String {
        this.handler?.onAccess()
        return super.toLocaleString(locales, options)
    }

    override toLocaleDateString(): string {
        this.handler?.onAccess()
        return super.toLocaleDateString()
    }

    override toISOString(): string {
        this.handler?.onAccess()
        return super.toISOString()
    }

    override toTimeString(): string {
        this.handler?.onAccess()
        return super.toTimeString()
    }

    override toDateString(): string {
        this.handler?.onAccess()
        return super.toDateString()
    }

    override toString(): string {
        this.handler?.onAccess()
        return super.toString()
    }

    override toUTCString(): string {
        this.handler?.onAccess()
        return super.toUTCString()
    }

    override getDate(): int {
        this.handler?.onAccess()
        return super.getDate()
    }

    override setDate(value: int): long {
        this.handler?.onModify()
        return super.setDate(value)
    }

    override getUTCDate(): int {
        this.handler?.onAccess()
        return super.getUTCDate()
    }

    override setUTCDate(value: int): long {
        this.handler?.onModify()
        return super.setUTCDate(value)
    }

    override getDay(): int {
        this.handler?.onAccess()
        return super.getDay()
    }

    override getUTCDay(): int {
        this.handler?.onAccess()
        return super.getUTCDay()
    }

    override getMonth(): int {
        this.handler?.onAccess()
        return super.getMonth()
    }

    override setMonth(value: int): long {
        this.handler?.onModify()
        return super.setMonth(value)
    }

    override setMonth(value: int, date: int): long {
        this.handler?.onModify()
        return super.setMonth(value, date)
    }

    override getUTCMonth(): int {
        this.handler?.onAccess()
        return super.getUTCMonth()
    }

    override setUTCMonth(value: int): long {
        this.handler?.onModify()
        return super.setUTCMonth(value)
    }

    override setUTCMonth(value: int, date: int): long {
        this.handler?.onModify()
        return super.setUTCMonth(value, date)
    }

    override getFullYear(): int {
        this.handler?.onAccess()
        return super.getFullYear()
    }

    override setFullYear(value: int): long {
        this.handler?.onModify()
        return super.setFullYear(value)
    }

    override setFullYear(value: int, month: int): long {
        this.handler?.onModify()
        return super.setFullYear(value, month)
    }

    override setFullYear(value: int, month: int, date: int): long {
        this.handler?.onModify()
        return super.setFullYear(value, month, date)
    }

    override getUTCFullYear(): int {
        this.handler?.onAccess()
        return super.getUTCFullYear()
    }

    override setUTCFullYear(value: int): long {
        this.handler?.onModify()
        return super.setUTCFullYear(value)
    }

    override setUTCFullYear(value: int, month: int): long {
        this.handler?.onModify()
        return super.setUTCFullYear(value, month)
    }

    override setUTCFullYear(value: int, month: int, date: int): long {
        this.handler?.onModify()
        return super.setUTCFullYear(value, month, date)
    }

    override getTime(): long {
        this.handler?.onAccess()
        return super.getTime()
    }

    override setTime(value: long): long {
        this.handler?.onModify()
        return super.setTime(value)
    }

    override getHours(): int {
        this.handler?.onAccess()
        return super.getHours()
    }

    override setHours(value: int): long {
        this.handler?.onModify()
        return super.setHours(value)
    }

    override setHours(value: int, min: int): long {
        this.handler?.onModify()
        return super.setHours(value, min)
    }

    override setHours(value: int, min: int, sec: int): long {
        this.handler?.onModify()
        return super.setHours(value, min, sec)
    }

    override setHours(value: int, min: int, sec: int, ms: int): long {
        this.handler?.onModify()
        return super.setHours(value, min, sec, ms)
    }

    override getUTCHours(): int {
        this.handler?.onAccess()
        return super.getUTCHours()
    }

    override setUTCHours(value: int): long {
        this.handler?.onModify()
        return super.setUTCHours(value)
    }

    override setUTCHours(value: int, min: int): long {
        this.handler?.onModify()
        return super.setUTCHours(value, min)
    }

    override setUTCHours(value: int, min: int, sec: int): long {
        this.handler?.onModify()
        return super.setUTCHours(value, min, sec)
    }

    override setUTCHours(value: int, min: int, sec: int, ms: int): long {
        this.handler?.onModify()
        return super.setUTCHours(value, min, sec, ms)
    }

    override getMilliseconds(): int {
        this.handler?.onAccess()
        return super.getMilliseconds()
    }

    override setMilliseconds(value: int): long {
        this.handler?.onModify()
        return super.setMilliseconds(value)
    }

    override getUTCMilliseconds(): int {
        this.handler?.onAccess()
        return super.getUTCMilliseconds()
    }

    override setUTCMilliseconds(value: int): long {
        this.handler?.onModify()
        return super.setUTCMilliseconds(value)
    }

    override getSeconds(): int {
        this.handler?.onAccess()
        return super.getSeconds()
    }

    override setSeconds(value: int): long {
        this.handler?.onModify()
        return super.setSeconds(value)
    }

    override setSeconds(value: int, ms: int): long {
        this.handler?.onModify()
        return super.setSeconds(value, ms)
    }

    override getUTCSeconds(): int {
        this.handler?.onAccess()
        return super.getUTCSeconds()
    }

    override setUTCSeconds(value: int): long {
        this.handler?.onModify()
        return super.setUTCSeconds(value)
    }

    override setUTCSeconds(value: int, ms: int): long {
        this.handler?.onModify()
        return super.setUTCSeconds(value, ms)
    }

    override getMinutes(): int {
        this.handler?.onAccess()
        return super.getMinutes()
    }

    override setMinutes(value: int): long {
        this.handler?.onModify()
        return super.setMinutes(value)
    }

    override setMinutes(value: int, sec: int): long {
        this.handler?.onModify()
        return super.setMinutes(value, sec)
    }

    override setMinutes(value: int, sec: int, ms: int): long {
        this.handler?.onModify()
        return super.setMinutes(value, sec, ms)
    }

    override getUTCMinutes(): int {
        this.handler?.onAccess()
        return super.getUTCMinutes()
    }

    override setUTCMinutes(value: int): long {
        this.handler?.onModify()
        return super.setUTCMinutes(value)
    }

    override setUTCMinutes(value: int, sec: int): long {
        this.handler?.onModify()
        return super.setUTCMinutes(value, sec)
    }

    override setUTCMinutes(value: int, sec: int, ms: int): long {
        this.handler?.onModify()
        return super.setUTCMinutes(value, sec, ms)
    }
}

class ProxyHandler implements reflect.InvocationHandler {
    private readonly target: Object

    constructor(target: Object) {
        this.target = target
    }

    get(proxy: reflect.Proxy, method: reflect.InstanceMethod): Any {
        return method.invoke(this.target)
    }

    set(proxy: reflect.Proxy, method: reflect.InstanceMethod, value: Any): void {
        method.invoke(this.target, [value])
    }

    invoke(proxy: reflect.Proxy, method: reflect.InstanceMethod, args: FixedArray<Any>): Any {
        return method.invoke(this.target, args);
    }

    getTarget(): Object {
        return this.target
    }
}

function createProxy<T extends Object>(object: T): reflect.Proxy {
    const ifaces = Type.of(object).getInterfaces()
    const linker = Type.current().getLinker()
    const handler = new ProxyHandler(object)
    return reflect.Proxy.create(linker, ifaces, handler)
}

function getProxyHandler<T extends Object>(object: T): ProxyHandler | undefined {
    if (object instanceof reflect.Proxy) {
        const handler = object.getHandler()
        if (handler instanceof ProxyHandler) {
            return handler
        }
    }
    return undefined
}
