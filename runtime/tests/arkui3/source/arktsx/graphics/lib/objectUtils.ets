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

export type OnChangeCallback<T> = (value: T) => void

/**
 * Provides support for {@link onChange} callbacks.
 */
export class OnChangeSupport<T> {
    private readonly callbacks: OnChangeCallback<T>[] = []

    /**
     * Adds the {@link onChange} callback.
     *
     * @return the added callback
     */
    onChange(callback: OnChangeCallback<T>): OnChangeCallback<T> {
        this.callbacks.push(callback)
        return callback
    }

    /**
     * Stops calling the particular {@link callback}.
     */
    forget(callback: OnChangeCallback<T>): void {
        const index = this.callbacks.findIndex(c => c == callback)
        this.callbacks.splice(index, 1)
    }

    /**
     * Notifies of the change with the {@link value} result.
     */
    change(value: T): void {
        this.callbacks.forEach(l => l(value))
    }
}

export class ConstPair<T1, T2> {
    _first: T1
    _second: T2
    constructor(first: T1, second: T2) {
        this._first = first
        this._second = second
    }

    get first(): T1 {
        return this._first
    }

    get second(): T2 {
        return this._second
    }

    public static create<T1, T2>(first: T1, second: T2): ConstPair<T1, T2> {
        return new ConstPair<T1, T2>(first, second)
    }
}

/**
 * A mutable pair of values.
 */
export class Pair<T1, T2> extends ConstPair<T1, T2> {
    protected constructor(_first: T1, _second: T2) {
        super(_first, _second)
    }

    get first(): T1 {
        return super.first
    }

    set first(value: T1) {
        this._first = value
    }

    get second(): T2 {
        return super.second
    }

    set second(value: T2) {
        this._second = value
    }

    set(first: T1, second: T2): void {
        this.first = first
        this.second = second
    }

    public static create<T1, T2>(first: T1, second: T2): Pair<T1, T2> {
        return new Pair<T1, T2>(first, second)
    }
}

/**
 * Searches an index of an element in an ordered sequence.
 *
 * @param elementByIndex gets an element by its index
 * @param fromIndex start the search at this index
 * @param toIndex end the search at this index
 * @param test returns 0 when the parameter element is the searched one, 1 when it's greater, -1 when less
 */
export function binarySearch<Element>(
    elementByIndex: (index: long) => Element,
    fromIndex: long,
    toIndex: long,
    test: (e: Element) => long,
): long {
    if (fromIndex + 1 >= toIndex) {
        if (test(elementByIndex(fromIndex)) == 0)
            return fromIndex
        if (test(elementByIndex(toIndex)) == 0)
            return toIndex
        return -1
    }
    const midIndex = Math.floor(fromIndex + (toIndex - fromIndex) / 2).toLong()
    const result = test(elementByIndex(midIndex))
    if (result == 0)
        return midIndex
    if (result > 0)
        return binarySearch(elementByIndex, fromIndex, midIndex, test)
    return binarySearch(elementByIndex, midIndex, toIndex, test)
}
