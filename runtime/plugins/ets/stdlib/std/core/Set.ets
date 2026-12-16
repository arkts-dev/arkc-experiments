/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

package std.core;

/**
 * Represents a read-only Set collection.
 */
export interface ReadonlySet<T> extends Iterable<T> {
    /**
     * Checks if a value is in the Set.
     *
     * @param { T } value - The value to check.
     * @returns { boolean } - Return true if the value exists, otherwise return false.
     */
    has(value: T): boolean;

    /**
     * Get the number of unique elements in the Set.
     *
     * @returns { int } - The number of unique elements in the Set.
     */
    get size(): int;

    /**
     * Executes the provided callback function once for each element in the Set in insertion order.
     *
     * @param { function } callbackfn - The callback function to execute for each element.
     */
    forEach(callbackfn: (value: T, value2: T, set: ReadonlySet<T>) => void): void;

    forEach(callbackfn: (value: T) => void): void {
        this.forEach((value: T, value2: T, set: ReadonlySet<T>): void => { callbackfn(value); });
    }

    forEach(callbackfn: (value: T, value2: T) => void): void {
        this.forEach((value: T, value2: T, set: ReadonlySet<T>): void => { callbackfn(value, value2); });
    }

    /**
     * Despite name, returns elements from the Set.
     *
     * @returns { IterableIterator<T> } - an iterable of the values in the set.
     */
    keys(): IterableIterator<T>;

    /**
     * Returns elements from the Set.
     *
     * @returns {IterableIterator<T> } - an iterable of the values in the set.
     */
    values(): IterableIterator<T>;

    /**
     * Returns a new iterator object that contains all elements in the Set as [value, value] arrays.
     *
     * @returns {IterableIterator<[T, T]> } - an iterable of [v,v] pairs for every value `v` in the set..
     */
    entries(): IterableIterator<[T, T]>;
}

/**
 * Iterator interface for Set.
 */
export interface SetIterator<T> extends IterableIterator<T> {}

/**
 * Internal implementation of Set iterator.
 */
final class SetIteratorImpl<T> implements SetIterator<T> {
    /**
     * The underlying iterator.
     */
    private it: IterableIterator<T>
    /**
     * Creates a new SetIteratorImpl instance.
     *
     * @param { IterableIterator<T> } it - The underlying iterator to wrap.
     */
    constructor(it: IterableIterator<T>) {
        super()
        this.it = it
    }

    /**
     * Returns the next element in the iteration.
     *
     * @returns { IteratorResult<T> } - The next element in the iteration.
     */
    override next(): IteratorResult<T> {
        return this.it.next()
    }

    /**
     * Returns the iterator itself.
     *
     * @returns { IterableIterator<T> } - The iterator itself.
     */
    override $_iterator(): IterableIterator<T> {
        return this.it
    }
}

/**
 * Internal final Map implementation used by Set for storing elements.
 */
final class FinalMap<K, V> extends Map<K, V> {
    /**
     * Creates a new FinalMap instance with the specified initial capacity.
     *
     * @param { int } initialCapacity - The initial capacity of the map.
     */
    constructor(initialCapacity: int) {
        super(initialCapacity)
    }

    /**
     * Creates a new FinalMap instance from another FinalMap.
     *
     * @param { FinalMap<K, V> } map - Another FinalMap instance used for initialization.
     */
    constructor(map: FinalMap<K, V>) {
        super(map)
    }

    /**
     * Creates a new FinalMap instance from an iterable or an array of entries.
     *
     * @param { Iterable<[K, V]> | readonly ((readonly [K, V]) | null | undefined)[] | null } [entries] - 
     *    The iterable or array of entries used for initialization.
     */
    constructor(entries?: Iterable<[K, V]> | readonly ((readonly [K, V]) | null | undefined)[] | null) {
        super(entries)
    }
}

/**
 * Set implementation.
 */
export class Set<K> implements ReadonlySet<K> {
    /**
     * The underlying map that stores the Set elements as key-value pairs.
     */
    private readonly elements: FinalMap<K, K>

    /**
     * Creates a new Set instance with the specified number of buckets.
     * NOTE: This API may be removed someday due #28030 internal issue
     *
     * @param { int } bucketsCount - The number of buckets for the internal map.
     */
    constructor(bucketsCount: int) {
        this.elements = new FinalMap<K, K>(bucketsCount);
    }

    /**
     * Creates a new Set instance from another Set.
     *
     * @param { Set<K> } set - Another Set instance used for initialization.
     */
    constructor(set: Set<K>) {
        this.elements = new FinalMap<K, K>(set.elements)
    }

    // NOTE(templin.konstantin): Temporary workaround due #20944 internal issue
    //  if we remove this constructor we got error on "readonly K[]" branch
    //  at constructor from union type
     /**
     * Creates a new Set instance from an array.
     *
     * @param { K[] } values - The array used for initialization.
     */
    constructor(values: K[]) {
        this.elements = new FinalMap<K, K>()
        for (let i = 0; i < values.length; ++i) {
            this.elements.set(values[i], values[i])
        }
    }

    /**
     * Creates a new Set instance from an iterable object or FixedArray.
     *
     * @param { Iterable<K> | FixedArray<K> | null } [elements] - The iterable object, FixedArray,
     *     or null used for initialization.
     */
    constructor(elements?: Iterable<K> | FixedArray<K> | null) {
        if (elements == null) {
            this.elements = new FinalMap<K, K>();
        } else if (elements instanceof Iterable) {
            const it = elements.$_iterator()
            const entriesIter = new MappingIterator<K, [K, K]>(it, (element: K): [K, K] => [element, element])
            this.elements = new FinalMap<K, K>(entriesIter)
        } else {
            const entries = new ([K, K] | undefined)[elements.length](undefined)
            for (let i = 0; i < elements.length; ++i) {
                entries[i] = [elements[i], elements[i]] as [K, K]
            }
            this.elements = new FinalMap<K, K>(entries)
        }
    }

    private toStringVals(): String {
        const strBuf = new StringBuilder()

        const valsIter = this.values()
        let valsIterRes = valsIter.next()
        while (!valsIterRes.done) {
            strBuf.append(`${valsIterRes.value}`)

            valsIterRes = valsIter.next()
            if (!valsIterRes.done) {
                strBuf.append(",")
            }
        }

        return strBuf.toString()
    }

    /**
     * Returns a string representation of the Set.
     *
     * @returns { String } - A string representation of the Set.
     */
    override toString(): String {
        if(this.elements.size == 0) {
            return "[object Set]"
        }
        return "Set[" + this.toStringVals() + "]"
    }

    /**
     * Adds an element to the end of the Set object. Returns the Set object.
     *
     * @param { K } val - The value to add to the Set.
     * @returns { this } - Returns the Set instance itself.
     */
    add(val: K): this {
        this.elements.set(val, val)
        return this
    }

    /**
     * Determines whether a value exists in the Set.
     *
     * @param { K } val - The value to check.
     * @returns { boolean } - Return true if the value exists, otherwise return false.
     */
    override has(val: K): boolean {
        return this.elements.has(val)
    }

    /**
     * Get the number of unique elements in the Set.
     *
     * @returns { int } - The number of unique elements in the Set.
     */
    override get size(): int {
        return this.elements.size;
    }

    /**
     * Removes a value from the Set
     *
     * @param { K } val - The value to remove.
     * @returns { boolean } - Return true if the element exists and was successfully removed, otherwise return false.
     */
    delete(val: K): boolean {
        return this.elements.delete(val)
    }

    /**
     * Removes all elements from the Set object.
     */
    clear(): void {
        this.elements.clear()
    }

    /**
     * Despite name, returns elements from the Set.
     *
     * @returns {IterableIterator<K> } - an iterable of the values in the set.
     */
    override keys(): IterableIterator<K> {
        return new SetIteratorImpl<K>(this.elements.keys())
    }

    /**
     * Returns elements from the Set.
     *
     * @returns {IterableIterator<K> } - an iterable of the values in the set.
     */
    override values(): IterableIterator<K> {
        return new SetIteratorImpl<K>(this.elements.values())
    }

    /**
     * Returns the default iterator of the Set, which is the values() iterator.
     *
     * @returns {IterableIterator<K> } - The default iterator of the Set.
     */
    override $_iterator(): IterableIterator<K> {
        return new SetIteratorImpl<K>(this.values())
    }

    /**
     * Returns a new iterator object that contains all elements in the Set as [value, value] arrays.
     *
     * @returns {IterableIterator<[K, K]> } - an iterable of [v,v] pairs for every value `v` in the set.
     */
    override entries(): IterableIterator<[K, K]> {
        return new SetIteratorImpl<[K, K]>(this.elements.entries())
    }

    /**
     * Executes the provided callback function once for each element in the Set in insertion order.
     *
     * @param { function } callbackfn - The callback function to execute for each element.
     */
    override forEach(callbackfn: (k: K, v: K, set: Set<K>) => void): void {
        let it = this.keys();
        while (true) {
            const v = it.next()
            if (v.done) {
                return
            }
            // @SuppressWarnings("unchecked-cast")
            callbackfn(v.value as K, v.value as K, this)
        }
    }
}

/**
 * Internal iterator that maps elements from an input iterator to output elements using a mapping function.
 */
class MappingIterator<I, O> implements IterableIterator<O> {
    /**
     * The input iterator to read elements from.
     */
    private readonly inputIter: Iterator<I>
    /**
     * The mapping function to transform input elements to output elements.
     */
    private readonly mappingFn: (input: I) => O

    /**
     * Creates a new MappingIterator instance.
     *
     * @param { Iterator<I> } inputIter - The input iterator to read elements from.
     * @param { function } mappingFn - The mapping function to transform input elements to output elements.
     */
    constructor(inputIter: Iterator<I>, mappingFn: (input: I) => O) {
        this.inputIter = inputIter
        this.mappingFn = mappingFn
    }

    /**
     * Returns the next mapped element in the iteration.
     *
     * @returns { IteratorResult<O> } - The next mapped element in the iteration.
     */
    override next(): IteratorResult<O> {
        const inputIterRes = this.inputIter.next()

        if (inputIterRes.done) {
            return new IteratorResult<O>()
        } else {
            // @SuppressWarnings("unchecked-cast")
            const output = this.mappingFn(inputIterRes.value as I)
            return new IteratorResult<O>(output)
        }
    }
}
