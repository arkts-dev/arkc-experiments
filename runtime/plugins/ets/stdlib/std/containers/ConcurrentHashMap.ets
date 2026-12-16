/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

package std.containers;

import { Coroutine, Runtime } from "arkruntime";

export namespace containers {

    final class MapNode<K extends Object, V extends Object> {
        prev: MapNode<K, V>;
        next: MapNode<K, V>;

        key: K;
        val: V;
        isDeleted: boolean = false;

        constructor(key: K, val: V) {
            this.prev = this
            this.next = this
            this.key = key;
            this.val = val;
        }

        public override toString(): string {
            return `{${this.key},${this.val}}`;
        }
    }

    final class ConcurrentHashMapIterator<K extends Object, V extends Object, R> implements IterableIterator<R> {
        private node: MapNode<K, V>;
        private tail: MapNode<K, V>;
        private mapper: (e: MapNode<K, V>) => R;
        private mutex: Mutex;

        constructor(mutex: Mutex, node: MapNode<K, V>, tail: MapNode<K, V>, mapper: (e: MapNode<K, V>) => R) {
            this.mutex = mutex;
            this.node = node;
            this.tail = tail;
            this.mapper = mapper;
        }

        override next(): IteratorResult<R> {
            this.mutex.lock();
            try {
                const nextNode = this.node.next;
                if (nextNode === this.tail) {
                    return new IteratorResult<R>();
                }
                this.node = nextNode;
                return new IteratorResult<R>(this.mapper(this.node));
            } finally {
                this.mutex.unlock();
            }

        }

        override $_iterator(): IterableIterator<R> {
            return this;
        }
    }

    final class EmptyConcurrentHashMapIterator<R> implements IterableIterator<R> {
        override next(): IteratorResult<R> {
            return new IteratorResult<R>();
        }

        override $_iterator(): IterableIterator<R> {
            return this;
        }
    }

    function iteratorForEach<V>(x: Iterator<V>, fn: (x: V) => void): void {
        while (true) {
            const v = x.next()
            if (v.done) {
                return
            }
            // @SuppressWarnings("unchecked-cast")
            fn(v.value as V)
        }
    }

    final class AtomicsCounter {
        private count: int = 0;
        private mutex: Mutex = new Mutex();

        constructor(val: int) {
            this.count = val;
        }

        public increase(): void {
            this.mutex.lock();
            this.count++;
            this.mutex.unlock();
        }

        public decrease(): void {
            this.mutex.lock();
            this.count--;
            this.mutex.unlock();
        }

        public get(): int {
            this.mutex.lock();
            try {
                return this.count;
            } finally {
                this.mutex.unlock();
            }
        }

        public set(val: int): void {
            this.mutex.lock();
            this.count = val;
            this.mutex.unlock();
        }
    }

    type ConcurrentHashMapBucket<K extends Object, V extends Object> = Array<MapNode<K, V>> | undefined;

    export class ConcurrentHashMap<K extends Object, V extends Object> implements ReadonlyMap<K, V> {
        private headNode: MapNode<K, V> | undefined = undefined;

        private buckets: ConcurrentHashMapBucket<K, V>[] = [];
        private bucketMutex: (Mutex | undefined)[] = [];
        private mutex: Mutex = new Mutex();
        private recreateMutex: Mutex = new Mutex();
        private bucketsMutex: Mutex = new Mutex();
        private delMutex: Mutex = new Mutex();
        private sizeVal: AtomicsCounter = new AtomicsCounter(0);
        private setVal: AtomicsCounter = new AtomicsCounter(0);

        // TODO #33602: replace with const enum
        //private static readonly ENTRY_KEY = 0;
        //private static readonly ENTRY_VAL = 1;

        private static readonly MIN_BUCKETS_COUNT = 8;

        private getBucketIndex(k: Any): int {
            if (k === null) {
                return 0;
            }
            if (k === undefined) {
                return 1;
            }

            const keyHash: int = Runtime.getHashCodeByValue(k as object).toInt(); // #26217
            const t = keyHash >> 31;

            return ((keyHash ^ t) - t) & (this.buckets.length - 1);
        }

        private getInitialBucketsCount(entriesCount: int): int {
            const bucketsCount = Math.ceilPow2(entriesCount * 4 / 3 + 1);

            return (bucketsCount >= ConcurrentHashMap.MIN_BUCKETS_COUNT) ?
                bucketsCount : ConcurrentHashMap.MIN_BUCKETS_COUNT;
        }

        private getBucket(k: K): ConcurrentHashMapBucket<K, V> {
            this.bucketsMutex.lock();
            try {
                return this.buckets[this.getBucketIndex(k)];
            } finally {
                this.bucketsMutex.unlock();
            }
        }

        private getOrCreateBucket(k: K): Array<MapNode<K, V>> {
            const idx = this.getBucketIndex(k);
            const bucket = this.buckets[idx];
            if (bucket === undefined) {
                const newBucket = new Array<MapNode<K, V>>();
                this.buckets[idx] = newBucket;
                return newBucket;
            } else {
                return bucket;
            }
        }

        private getOrCreateBucketMutex(idx: int): Mutex | undefined {
            this.recreateMutex.lock();
            try {
                if (idx >= this.bucketMutex.length ) {
                    return undefined;
                }
                const mutex = this.bucketMutex[idx];
                if (mutex === undefined) {
                    const newMutex = new Mutex();
                    this.bucketMutex[idx] = newMutex;
                    return newMutex;
                } else {
                    return mutex;
                }
            } finally {
                this.recreateMutex.unlock();
            }
        }

        private rehash(): void {
            this.bucketsMutex.lock();
            // constant load factor (entries / buckets < 0.75)
            if (this.sizeVal.get() * 4 < this.buckets.length * 3) {
                this.bucketsMutex.unlock();
                return;
            }
            const newSize = this.buckets.length * 2;
            while (this.setVal.get() != 0) {
                Coroutine.Schedule();
            }
            this.buckets = new ConcurrentHashMapBucket<K, V>[newSize](undefined);
            const entriesIter = this.mappedIterator<MapNode<K, V>>((e: MapNode<K, V>): MapNode<K, V> => e)
            iteratorForEach<MapNode<K, V>>(entriesIter, (e: MapNode<K, V>): void => {
                this.getOrCreateBucket(e.key).push(e)
            })
            this.recreateMutex.lock();
            const oldBucketMutex = this.bucketMutex;
            this.bucketMutex = new (Mutex | undefined)[newSize](undefined);
            for (let i = 0; i < oldBucketMutex.length; ++i) {
                this.bucketMutex[i] = oldBucketMutex[i];
            }
            this.recreateMutex.unlock();
            this.bucketsMutex.unlock();
        }

        private atomicBucketAt(idx: int, bucket: Array<MapNode<K, V>>, i: int): MapNode<K, V> | undefined {
            const mutex = this.getOrCreateBucketMutex(idx);
            if (mutex === undefined) {
                return undefined;
            }
            mutex.lock();
            try {
                if (i >= bucket.length || i < 0) {
                    return undefined;
                }
                return bucket[i];
            } finally {
                mutex.unlock();
            }
        }

        private atomicSetBucketAt(idx: int, bucket: Array<MapNode<K, V>>, i: int, v: MapNode<K, V>, isPush: boolean): void {
            const mutex = this.getOrCreateBucketMutex(idx);
            if (mutex === undefined) {
                return;
            }
            mutex.lock();
            try {
                if (isPush) {
                    bucket.push(v);
                } else {
                    bucket[i] = v;
                }
            } finally {
                mutex.unlock();
            }
        }

        /**
        * Construct a ConcurrentHashMap without parameters.
        */
        constructor() {
            this.buckets = new ConcurrentHashMapBucket < K, V > [ConcurrentHashMap.MIN_BUCKETS_COUNT](undefined);
            this.bucketMutex = new (Mutex | undefined)[ConcurrentHashMap.MIN_BUCKETS_COUNT](undefined);
        }

        /**
        * Constructs a ConcurrentHashMap from ArrayLike
        * @param { ArrayLike<[K, V]> } entries initial ArrayLike
        */
        constructor(entries: ArrayLike<[K, V]>) {
            const bucketsCount = this.getInitialBucketsCount(Double.toInt(entries.length));
            this.buckets = new ConcurrentHashMapBucket < K, V > [bucketsCount](undefined);
            this.bucketMutex = new (Mutex | undefined)[bucketsCount](undefined);
            for (let i = 0; i < entries.length; ++i) {
                // TODO #33602: replace with const enum
                this.set(entries[i][/*ConcurrentHashMap.ENTRY_KEY*/0], entries[i][/*ConcurrentHashMap.ENTRY_VAL*/1]);
            }
        }

        /**
        * Constructs a ConcurrentHashMap from any iterable
        * @param { Iterable<[K, V]> } iterable The iterable object
        */
        constructor(iterable: Iterable<[K, V]>) {
            const entriesIter = iterable.$_iterator();
            const entriesBuf = new Array<[K, V]>();
            for (let iterRes = entriesIter.next();!iterRes.done;iterRes = entriesIter.next()) {
                const entry = iterRes.value;
                if (entry != null) {
                    entriesBuf.push(entry);
                }
            }
            const bucketsCount = this.getInitialBucketsCount(entriesBuf.length);
            this.buckets = new ConcurrentHashMapBucket<K, V>[bucketsCount](undefined);
            this.bucketMutex = new (Mutex | undefined)[bucketsCount](undefined);

            entriesBuf.forEach((e: [K, V]) => {
                // TODO #33602: replace with const enum
                this.set(e[/*ConcurrentHashMap.ENTRY_KEY*/0], e[/*ConcurrentHashMap.ENTRY_VAL*/1]);
            });
        }

        /**
        * Constructs a ConcurrentHashMap from another Map
        * @param { Map<K, V> } map another map
        */
        // @SuppressWarnings("unreachable-overload")
        constructor(map: Map<K, V>) {
            const bucketsCount = this.getInitialBucketsCount(Double.toInt(map.size));
            this.buckets = new ConcurrentHashMapBucket<K, V>[bucketsCount](undefined);
            this.bucketMutex = new (Mutex | undefined)[bucketsCount](undefined);

            map.forEach((v: V, k: K) => {
                this.set(k, v);
            });
        }

        /**
        * Transform container to a string
        *
        * @returns { String } string created from the container
        */
        public override toString(): String {
            const strBuf = new StringBuilder();

            const entriesIter = this.entries();
            let entriesIterRes = entriesIter.next();
            while (!entriesIterRes.done) {
                const entry = entriesIterRes.value;
                if (entry !== undefined) {
                    strBuf.append(entry);
                }

                entriesIterRes = entriesIter.next();
                if (!entriesIterRes.done) {
                    strBuf.append(",");
                }
            }

            return strBuf.toString();
        }

        private static native sameValueZero(o1: Any, o2: Any): boolean

        /**
        * Puts a pair of key and value into the Map
        *
        * @param { K } key the key to put into the Map
        * @param { V } val the value to put into the Map
        *
        * @returns { this } return this.
        */
        public set(key: K, val: V): this {
            // insert into buckets
            this.bucketsMutex.lock();
            this.setVal.increase();
            const buck = this.getOrCreateBucket(key);
            const buckIndex = this.getBucketIndex(key);
            this.bucketsMutex.unlock();
            this.mutex.lock();
            const buckSize = buck.length;
            for (let i = 0; i < buckSize; i++) {
                const node = this.atomicBucketAt(buckIndex, buck, i);
                if (node === undefined) {
                    continue;
                }
                if (ConcurrentHashMap.sameValueZero(node.key, key)) {
                    node.val = val;
                    this.setVal.decrease();
                    this.mutex.unlock();
                    return this;
                }
            }

            // not found, add to insertion-ordered list
            const newNode = new MapNode<K, V>(key, val);
            if (this.headNode === undefined) {
                this.headNode = new MapNode<K, V>(key, val);
            }

            const headNode = this.headNode!;
            newNode.next = headNode;
            newNode.prev = headNode.prev;
            headNode.prev.next = newNode;
            headNode.prev = newNode;
            this.sizeVal.increase();

            this.atomicSetBucketAt(buckIndex, buck, 0, newNode, true);
            this.setVal.decrease();
            this.mutex.unlock();

            this.rehash();

            return this;
        }

        /**
        * Puts a pair of key and value into the Map
        *
        * @param { K } key the key to find in the Map
        * @param { V } newValue the value to replace into the Map
        *
        * @returns { boolean } true if the delete Operation is success, otherwise false.
        */
        public replace(key: K, newValue: V): boolean {
            const buck = this.getBucket(key);
            if (buck !== undefined) {
                const buckSize = buck.length;
                this.bucketsMutex.lock();
                const buckIndex = this.getBucketIndex(key);
                this.bucketsMutex.unlock();
                this.mutex.lock();
                for (let i = 0; i < buckSize; i++) {
                    const node = this.atomicBucketAt(buckIndex, buck, i);
                    if (node === undefined) {
                        continue;
                    }
                    if (ConcurrentHashMap.sameValueZero(node.key, key)) {
                        node.val = newValue;
                        this.mutex.unlock();
                        return true;
                    }
                }
                this.mutex.unlock();
            }

            return false;
        }

        /**
        * Checks if a key is in the ConcurrentHashMap
        *
        * @param { K } key the key to find in the ConcurrentHashMap
        *
        * @returns { boolean } true if the value is in the ConcurrentHashMap
        */
        public override has(key: K): boolean {
            const buck = this.getBucket(key);
            if (buck !== undefined) {
                const buckSize = buck.length;
                this.bucketsMutex.lock();
                const buckIndex = this.getBucketIndex(key);
                this.bucketsMutex.unlock();
                for (let i = 0; i < buckSize; i++) {
                    const node = this.atomicBucketAt(buckIndex, buck, i);
                    if (node === undefined) {
                        continue;
                    }
                    if (ConcurrentHashMap.sameValueZero(node.key, key)) {
                        return true;
                    }
                }
            }

            return false;
        }

        /**
        * Returns number of Entries with unique keys in the ConcurrentHashMap
        *
        * @returns { number } number of Entries with unique keys in the ConcurrentHashMap
        */
        public override get size(): int {
            return this.sizeVal.get();
        }

        /**
        * Removes an MapNode with specified key from the ConcurrentHashMap, and return the deleted value.
        *
        * @param { K } key the key to remove
        * @returns { V | undefined } the deleted value or undefined.
        */
        public remove(key: K): V | undefined {
            return this.deleteImpl(key);
        }

        /**
        * Removes an Entry with specified key from the ConcurrentHashMap
        *
        * @param { K } key the key to remove
        * @returns { boolean } true if the delete Operation is success, otherwise false.
        */
        public delete(key: K): boolean {
            if (this.deleteImpl(key) === undefined) {
                return false;
            }

            if (this.sizeVal.get() == 0) {
                this.headNode = undefined;
            }
            return true;
        }

        private deleteImpl(key: K): V | undefined {
            const buck = this.getBucket(key);
            if (buck === undefined) {
                return undefined;
            }

            this.bucketsMutex.lock();
            const buckIndex = this.getBucketIndex(key);
            this.bucketsMutex.unlock();
            this.delMutex.lock();
            const buckSize = buck.length;
            for (let i = 0; i < buckSize; i++) {
                const node = this.atomicBucketAt(buckIndex, buck, i);
                if (node === undefined) {
                    continue;
                }
                if (!ConcurrentHashMap.sameValueZero(node.key, key)) {
                    continue;
                }

                this.mutex.lock();
                if (node.isDeleted) {
                    this.mutex.unlock();
                    continue;
                }
                node.prev.next = node.next;
                node.next.prev = node.prev;
                node.isDeleted = true;
                this.sizeVal.decrease();
                this.mutex.unlock();

                const buckMutex = this.getOrCreateBucketMutex(buckIndex);
                if (buckMutex !== undefined) {
                    buckMutex.lock();
                    const popped = buck.pop()!;
                    if (i != buckSize - 1 || buck.length > buckSize) {
                        buck[i] = popped;
                    }
                    buckMutex.unlock();
                }
                this.delMutex.unlock();
                return node.val;
            }
            this.delMutex.unlock();
            return undefined;
        }

        /**
        * Deletes all elements from the ConcurrentHashMap
        */
        public clear(): void {
            if (this.headNode !== undefined) {
                let iterator = this.keys();
                while (true) {
                    const v = iterator.next();
                    if (v.done) {
                        break;
                    }
                    let key = v.value;
                    if (key != undefined) {
                        this.delete(key);
                    }
                }
                this.bucketsMutex.lock();
                while (this.setVal.get() != 0) {
                    Coroutine.Schedule();
                }
                this.buckets = new ConcurrentHashMapBucket<K, V>[ConcurrentHashMap.MIN_BUCKETS_COUNT](undefined);
                this.recreateMutex.lock();
                this.bucketMutex = new (Mutex | undefined)[ConcurrentHashMap.MIN_BUCKETS_COUNT](undefined);
                this.recreateMutex.unlock();
                this.bucketsMutex.unlock();
                this.mutex.lock();
                this.headNode = undefined;
                this.mutex.unlock();
            }
            this.sizeVal.set(0);
        }

        /**
        * Returns a value associated with key if present
        *
        * @param { K } key the key to find in the ConcurrentHashMap
        *
        * @returns { V | undefined } value if associated with key is present.
        */
        public override get(key: K): V | undefined {
            const buck = this.getBucket(key);
            if (buck !== undefined) {
                const buckSize = buck.length;
                this.bucketsMutex.lock();
                const buckIndex = this.getBucketIndex(key);
                this.bucketsMutex.unlock();
                for (let i = 0; i < buckSize; i++) {
                    const node = this.atomicBucketAt(buckIndex, buck, i);
                    if (node === undefined) {
                        continue;
                    }
                    if (ConcurrentHashMap.sameValueZero(node.key, key)) {
                        return node.val;
                    }
                }
            }

            return undefined;
        }

        /**
        * Checks if ConcurrentHashMap is empty
        *
        * @returns { boolean } true if ConcurrentHashMap is empty, false otherwise.
        */
        public isEmpty(): boolean {
            if (this.sizeVal.get() == 0) {
                return true;
            }
            return false;
        }

        protected mappedIterator<R>(fn: (e: MapNode<K, V>) => R): IterableIterator<R> {
            this.mutex.lock();
            try {
                const headNode = this.headNode;
                if (headNode !== undefined) {
                    return new ConcurrentHashMapIterator<K, V, R>(this.mutex, headNode, headNode, fn);
                } else {
                    return new EmptyConcurrentHashMapIterator<R>();
                }
            } finally {
                this.mutex.unlock();
            }
        }

        /**
        * Returns elements from the ConcurrentHashMap as an keys Iterator
        *
        * @returns { IterableIterator<K> } iterator with ConcurrentHashMap keys
        */
        public override keys(): IterableIterator<K> {
            return this.mappedIterator<K>((e: MapNode<K, V>): K => e.key);
        }

        /**
        * Returns elements from the ConcurrentHashMap as an values Iterator
        *
        * @returns { IterableIterator<K> } iterator with ConcurrentHashMap values
        */
        public override values(): IterableIterator<V> {
            return this.mappedIterator<V>((e: MapNode<K, V>): V => e.val );
        }

        /**
        * Iterable interface implementation
        *
        * @returns { IterableIterator<[K, V]> } iterator over all elements
        */
        public override $_iterator(): IterableIterator<[K, V]> {
            return this.entries();
        }

        /**
        * Returns elements from the ConcurrentHashMap as an array of Entries
        *
        * @returns { IterableIterator<[K, V]> } an array of Entries
        */
        public override entries(): IterableIterator<[K, V]> {
            return this.mappedIterator<[K, V]>((e: MapNode<K, V>): [K, V] => [e.key, e.val]);
        }

        /**
        * Executes a provided function once per each key/value pair in the ConcurrentHashMap, in insertion order
        *
        * @param callbackfn to apply
        */
        public forEach(callbackfn: (value: V, key: K, map: ConcurrentHashMap<K, V>) => void): void {
            const entriesIter = this.mappedIterator<MapNode<K, V>>((e: MapNode<K, V>): MapNode<K, V> => e);
            iteratorForEach<MapNode<K, V>>(entriesIter, (e: MapNode<K, V>): void => {
                callbackfn(e.val, e.key, this);
            });
        }

        public override forEach(callbackfn: (value: V, key: K) => void): void {
            this.forEach((value, key, _) => callbackfn(value, key));
        }
    }
}
