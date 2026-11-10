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

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, RunEffect, remember } from 'arkui.incremental.runtime'
import {
    Pair,
    PointerComplexity,
    PointerEventType,
} from "arktsx.graphics"
import { GestureType } from "./Gestures"
import { ComponentNode } from '../components/component'

/**
 * Type of functions which compare value of same type and return
 * numeric result with such properties:
 * - a < b => result is **negative**
 * - a = b => result is **0**
 * - a > b => result is **positive**
 */
export type Comparator<T> = (a : T, b : T) => int

export interface KSet<T> {
    /**
     * If element is not presented in set adds it and returns `true`
     * otherwise returns `false`.
     */
    add(element: T): boolean
    /**
     * If element is not presented in set it does nothing and
     * return `false` otherwise removes it and returns `true`
     */
    remove(element: T): boolean
    /**
     * Return `true` if element is presented in set
     */
    contains(element: T): boolean
    /**
     * Returns number of elements in set
     */
    size(): number
    /**
     * Returns all represented elements
     */
    values(): Array<T>
}

export interface NavigableSet<T> extends KSet<T> {
    /**
     * Returns the greatest element among the
     * element which are strictly less than given. If their is no such
     * return `undefined`
     */
    floorEntry(element: T): T | undefined
    /**
     * Returns the lowest element among the
     * element which are strictly greater than given. If their is no such
     * return `undefined`
     */
    higherEntry(element: T): T | undefined
}

export interface KMap<K, V> {
    /**
     * If key is not presented in mapping it puts pair
     * `key` associated with `value` otherwise updates value.
     * Returns `true` in first case, `false` in second.
     */
    put(key: K, value: V): boolean
    /**
     * Returns value for key = `key` if it is presented in map
     */
    get(key: K): V | undefined
    /**
     * If key is not presented in mapping it does nothing and
     * return `false` otherwise removes key-value pair from map
     * and returns `true`
     */
    remove(key: K): boolean
    /**
     * Return true if key is presented in map
     */
    contains(key: K): boolean
    /**
     * Returns number of key-value pairs in map
     */
    size(): number
    /**
     * Returns all keys
     */
    keys(): Array<K>
    /**
     * Returns all values
     */
    values(): Array<V>
    /**
     * Returns all key-value pairs
     */
    items(): Array<Pair<K, V>>
    /**
     * Transform values of map
     */
    mapValues<U>(f : (key : K, value : V) => U) : KMap<K, U>
}

export interface NavigableMap<K, V> extends KMap<K, V> {
    /**
     * Returns the greatest key (with associated value) among the
     * keys which are strictly less than given. If their is no such
     * return `undefined`
     */
    floorEntry(key: K): Pair<K, V> | undefined
    /**
     * Returns the lowest key (with associated value) among the
     * keys which are strictly greater than given. If their is no such
     * return `undefined`
     */
    higherEntry(key: K): Pair<K, V> | undefined
}

/**
 * Basic implementation of map with comparator on keys
 * using sorted array to effectively search and get elements (O(log(n))) and
 * approximately logarithmic time of insertion
 */
export class BasicMap<K, V> implements KMap<K, V> {
    private elements: Array<Pair<K, V>> = []
    public comparator: Comparator<K>

    /**
     * Constructor of empty Map with compare function as an argument
     * @param comparator function to compare keys
     */
    public constructor(comparator: Comparator<K>) {
        this.comparator = comparator
    }

    size(): number {
        return this.elements.length
    }

    /**
     * Search position of key in array by binSearch,
     * if it is stored changes value to given, otherwise
     * inserting at the end of array and sort it
     */
    put(key: K, value: V) : boolean {
        const position = this.binarySearch(key)
        if (position >= this.size()) {
            this.elements.push(Pair.create(key, value))
            return true
        }
        const curTarget = this.elements[position]
        if (this.comparator(curTarget.first, key) == 0) {
            curTarget.second = value
            return false
        }
        this.elements.push(Pair.create(key, value))
        this.sort((a: Pair<K, V>, b: Pair<K, V>) => this.comparator(a.first, b.first))
        return true
    }

    sort(comparator: (a: Pair<K, V>, b: Pair<K, V>) => int): void {
        const n = this.elements.length;
        for (let i = 0; i < n; i++) {
            for (let j = 0; j < n - i - 1; j++) {
                if (comparator(this.elements[j], this.elements[j + 1]) > 0) {
                    let tmp = this.elements[j]
                    this.elements[j] = this.elements[j + 1]
                    this.elements[j + 1] = tmp
                }
            }
        }
    }

    /**
     * Search position of key in array by binSearch,
     * if it is stored removes it.
     */
    remove(key: K) : boolean {
        const position = this.binarySearch(key)
        if (position >= this.size()) {
            return false
        }
        const curTarget = this.elements[position]
        if (this.comparator(curTarget.first, key) == 0) {
            this.elements.splice(position, 1)
            return true
        }
        return false
    }

    /**
     * Search position of key in array by binSearch,
     * if it is stored returns `true`.
     */
    contains(key: K) : boolean {
        const position = this.binarySearch(key)
        if (position >= this.size()) {
            return false
        }
        return this.comparator(this.elements[position].first, key) == 0
    }

    /**
     * Search position of key in array by binSearch,
     * if it is stored returns value.
     */
    get(key: K) : V | undefined {
        const position = this.binarySearch(key)
        if (position >= this.size()) {
            return undefined
        }
        const curTarget = this.elements[position]
        if (this.comparator(curTarget.first, key) == 0) {
            return curTarget.second
        }
        return undefined
    }

    items() : Pair<K, V>[] {
        let res : Pair<K, V>[] = []
        for (let x of this.elements) {
            res.push(Pair.create(x.first, x.second))
        }
        return res
    }

    keys(): K[] {
        const items = this.items()
        const array: K[] = []
        for (const x of items) {
            array.push(x.first)
        }
        return array
    }

    values(): V[] {
        const items = this.items()
        const array: V[] = []
        for (const x of items) {
            array.push(x.second)
        }
        return array
    }

    mapValues<U>(f: (key: K, value: V) => U): BasicMap<K, U> {
        let newMap = new BasicMap<K, U>(this.comparator)
        for (let pair of this.elements) {
            newMap.elements.push(Pair.create(pair.first, f(pair.first, pair.second)))
        }
        return newMap
    }

    // return position where target should be (or where it is)
    private binarySearch(target: K): int {
        let left: int = 0;
        let right: int = this.elements.length - 1;
        while (left <= right) {
            const mid: int = Math.floor((left + right) / 2).toInt()
            if (this.comparator(this.elements[mid].first, target) == 0) {
                return mid;
            }
            if (this.comparator(target, this.elements[mid].first) < 0) {
                right = mid - 1;
            } else {
                left = mid + 1;
            }
        }
        return left;
    }
}

/** Basic set implemented on `BasicMap` */
export class BasicSet<T> implements KSet<T> {
    private container : BasicMap<T, undefined>
    public comparator: Comparator<T>

    public constructor(comparator: Comparator<T>) {
        this.comparator = comparator
        this.container = new BasicMap<T, undefined>(comparator)
    }

    add(element : T) : boolean {
        return this.container.put(element, undefined)
    }

    remove(element : T) : boolean {
        return this.container.remove(element)
    }

    contains(element : T) : boolean {
        return this.container.contains(element)
    }

    values() : T[] {
        const items = this.container.items()
        const array: T[] = []
        for (const x of items) {
            array.push(x.first)
        }
        return array
    }

    size() : number {
        return this.container.size()
    }
}

@memo()
export function rememberOrderController(init: () => OrderController): OrderController {
    return remember(() => init())
}

@memo()
export function SetOrder(controller: OrderController, enable: boolean): void {
    const node = ComponentNode.byContext('SetOrder')

    RunEffect(controller.changed.value, (update: boolean) => {
        if (update) {
            node.handlingOrder = controller.getOrder()
            node.priorities = controller.getPriorities()
            node.parallelPriorities = controller.getParallelPriorities()
        }
    })

    RunEffect(enable, (value: boolean) => {
        if (value) {
            node.handlingOrder = controller.getOrder()
            node.priorities = controller.getPriorities()
            node.parallelPriorities = controller.getParallelPriorities()
        } else {
            // default values
            node.handlingOrder = (l : GestureOrEvent[]) => l
            node.priorities = new Set<GestureType>()
            node.parallelPriorities = new Set<GestureType>()
        }
    })
}

export class OrderController {
    private impl = new OrderControllerImpl()
    private permutation = (l : GestureOrEvent[]) => l
    public changed: MutableState<Boolean>

    /**
     * Constructor to controller or handling order
     *
     * @param changed mutable state to observe that ordering has changed
     *                or force it to update it
     */
    constructor(changed: MutableState<Boolean>) {
        this.changed = changed
    }

    /**
     * Sets order to given gesture or event given priority. If element is ignored, will return
     * visibility of it.
     *
     * @param gestureOrEvent gesture or event which priority will be changed to `priority` value
     * @param priority priority level (things with hig)
     * @returns updated controller
     */
    public setOrderFor(gestureOrEvent: GestureOrEvent, priority: number): OrderController {
        let res = this.impl.setOrderFor(gestureOrEvent, priority)
        this.changed.value = this.changed.value || res
        return this
    }

    /**
     * Makes gesture or event ignored. If it has some priority, it will be removed.
     *
     * @param gestureOrEvent gesture or event which will be ignored
     * @returns updated controller
     */
    public ignore(gestureOrEvent: GestureOrEvent): OrderController {
        let res = this.impl.ignore(gestureOrEvent)
        this.changed.value = this.changed.value || res
        return this
    }

    /**
     * Removes all settings to given gesture ot event
     *
     * @param gestureOrEvent gesture or event which order settings will be remove
     * @returns updated controller
     */
    public dropSettings(gestureOrEvent: GestureOrEvent): OrderController {
        let res = this.impl.dropSettings(gestureOrEvent)
        this.changed.value = this.changed.value || res
        return this
    }

    /**
     * Makes gesture be prioritized for selected component, which
     * means that for any child of current node recognition will be ignored.
     *
     * @param gesture gesture to prioritize
     * @returns updated controller
     */
    public prioritizeGesture(gesture: GestureType): OrderController {
        let res = this.impl.prioritizeGesture(gesture)
        this.changed.value = this.changed.value || res
        return this
    }

    /**
     * Makes gesture be paralleled for selected component, which
     * means that for any child of current node recognition will be triggered for this component
     * and other layers will be ignored.
     *
     * @param gesture gesture to parallel
     * @returns updated controller
     */
    public parallelGesture(gesture: GestureType): OrderController {
        let res = this.impl.parallelGesture(gesture)
        this.changed.value = this.changed.value || res
        return this
    }

    public getPriorities(): Set<GestureType> {
        return this.impl.priorities
    }

    public getParallelPriorities() : Set<GestureType> {
        return this.impl.parallelPriorities
    }

    public getOrder(): (l : GestureOrEvent[]) => GestureOrEvent[] {
        if (this.changed.value) {
            this.changed.value = false
            this.permutation = (l : GestureOrEvent[]) => this.impl.reorder(l)
        }
        return this.permutation
    }
}

class OrderControllerImpl {

    private order: KMap<GestureOrEvent, number> = new BasicMap<GestureOrEvent, number>(GestureOrEvent.compare)
    private ignored: KSet<GestureOrEvent> = new BasicSet<GestureOrEvent>(GestureOrEvent.compare)
    public priorities: Set<GestureType> = new Set<GestureType>()
    public parallelPriorities: Set<GestureType> = new Set<GestureType>()

    public setOrderFor(gestureOrEvent: GestureOrEvent, orderId: number) {
        let curOrder = this.order.get(gestureOrEvent)
        this.order.put(gestureOrEvent, orderId)
        return this.ignored.remove(gestureOrEvent) // return to visible
            || curOrder == undefined               // add order if not
            || curOrder != orderId                 // update
    }

    public ignore(gestureOrEvent: GestureOrEvent) {
        if (this.order.contains(gestureOrEvent)) {
            this.order.remove(gestureOrEvent)
            this.ignored.add(gestureOrEvent)
            return true
        }
        return this.ignored.add(gestureOrEvent)
    }

    public dropSettings(gestureOrEvent: GestureOrEvent) {
        let removeIgnore = this.ignored.remove(gestureOrEvent)
        let removeOrder = this.order.remove(gestureOrEvent)
        let otherChanged = false
        if (gestureOrEvent.gesture !== undefined) {
            otherChanged = this.priorities.delete(gestureOrEvent.gesture!) || otherChanged
            otherChanged = this.parallelPriorities.delete(gestureOrEvent.gesture!) || otherChanged
        }
        return removeIgnore || removeOrder || otherChanged
    }

    public prioritizeGesture(gesture: GestureType) {
        if (this.priorities.has(gesture)) return false
        this.priorities.add(gesture)
        return true
    }

    public parallelGesture(gesture: GestureType) {
        if (this.parallelPriorities.has(gesture)) return false
        this.parallelPriorities.add(gesture)
        return true
    }

    public reorder(list: GestureOrEvent[]) : GestureOrEvent[] {
        let newList: Pair<GestureOrEvent, number>[] = []
        let tail: GestureOrEvent[] = []
        for (let elem of list) {
            if (!this.ignored.contains(elem)) {
                let orderId = this.order.get(elem)
                if (orderId == undefined) {
                    tail.push(elem)
                } else {
                    newList.push(Pair.create(elem, orderId))
                }
            }
        }
        let tmp = newList
            .sort((a: Pair<GestureOrEvent, number>, b: Pair<GestureOrEvent, number>) => (b.second - a.second).toInt())
            .map(p => p.first)

        tmp.push(...tail)
        return tmp
    }
}

export interface EventHolder {
    readonly type: PointerEventType
    readonly complexity: PointerComplexity
}

/**
 * Union type for `GestureType` and pair to `PointerEventType` and `PointerComplexity`
 * Invariant for this type is that either `gesture` is defined or `event` is defined.
 */
export class GestureOrEvent {
    readonly gesture?: GestureType
    readonly event?: EventHolder

    private constructor(
        gesture?: GestureType,
        event?: EventHolder
    ) {
        this.event = event
        this.gesture = gesture
    }

    public static gesture(gesture: GestureType): GestureOrEvent {
        return new GestureOrEvent(gesture, undefined)
    }

    public static singlePointer(event: PointerEventType): GestureOrEvent {
        return new GestureOrEvent(undefined, {type: event, complexity: PointerComplexity.SinglePointer})
    }

    public static multiPointer(event: PointerEventType): GestureOrEvent {
        return new GestureOrEvent(undefined, {type: event, complexity: PointerComplexity.MultiPointers})
    }

    public static getAllGesturesOrEvents(): GestureOrEvent[] {
        let result: GestureOrEvent[] = []
        for (let gestureType of GestureType.values()) {
            result.push(GestureOrEvent.gesture(gestureType))
        }
        for (let pointerEvent of PointerEventType.values()) {
            result.push(GestureOrEvent.singlePointer(pointerEvent))
        }
        for (let pointerEvent of PointerEventType.values()) {
            result.push(GestureOrEvent.multiPointer(pointerEvent))
        }
        return result
    }

    // return short name type + actual name
    public toString(): string {
        return this.gesture != undefined
            ? `G:${GestureType[this.gesture!]}`
            : `${(this.event!.complexity == PointerComplexity.MultiPointers ? "MPE" : "SPE")}:${PointerEventType[this.event!.type]}`
    }

    public static compare(a: GestureOrEvent, b: GestureOrEvent): int {
        if (a.gesture != undefined && b.gesture != undefined) {
            return b.gesture! - a.gesture!
        }
        if (a.gesture != undefined) return 1
        if (b.gesture != undefined) return -1

        if (a.event != undefined && b.event != undefined) {
            if (a.event!.complexity == b.event!.complexity) {
                return b.event!.type - a.event!.type
            } else {
                return b.event!.complexity - a.event!.complexity
            }
        } else {
            return 0
        }
    }
}
