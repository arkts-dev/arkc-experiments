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

module std.containers part

export namespace containers {
    final class ConcurrentHashMapIterator<R> implements IterableIterator<R> {
        private readonly mutex: Mutex;
        private readonly iterator: IterableIterator<R>;

        constructor(mutex: Mutex, iterator: IterableIterator<R>) {
            this.mutex = mutex;
            this.iterator = iterator;
        }

        override next(): IteratorResult<R> {
            this.mutex.lock();
            try {
                return this.iterator.next();
            } finally {
                this.mutex.unlock();
            }
        }

        override $_iterator(): IterableIterator<R> {
            return this;
        }
    }

    /**
     * Each operation, including an iterator step, observes one state of the map.
     * Iteration is live. A callback can modify the map between steps.
     */
    export class ConcurrentHashMap<K extends Object, V extends Object> implements ReadonlyMap<K, V> {
        private readonly mutex = new Mutex();
        private readonly data: Map<K, V>;

        constructor() {
            this.data = new Map<K, V>();
        }

        constructor(entries: ArrayLike<[K, V]>) {
            this.data = new Map<K, V>(entries.length);
            for (let i = 0; i < entries.length; ++i) {
                const entry = entries[i];
                this.data.set(entry[0], entry[1]);
            }
        }

        constructor(map: Map<K, V>) {
            this.data = new Map<K, V>(map);
        }

        constructor(iterable: Iterable<[K, V]>) {
            this.data = new Map<K, V>(iterable);
        }

        public override toString(): string {
            const result = new StringBuilder();
            let first = true;
            for (const entry of this.entries()) {
                if (!first) {
                    result.append(",");
                }
                result.append(entry);
                first = false;
            }
            return result.toString();
        }

        public set(key: K, val: V): this {
            this.mutex.lock();
            try {
                this.data.set(key, val);
                return this;
            } finally {
                this.mutex.unlock();
            }
        }

        /** Replace an existing entry without inserting a missing key. */
        public replace(key: K, newValue: V): boolean {
            this.mutex.lock();
            try {
                if (!this.data.has(key)) {
                    return false;
                }
                this.data.set(key, newValue);
                return true;
            } finally {
                this.mutex.unlock();
            }
        }

        /** Remove the key and return the value it had at removal. */
        public remove(key: K): V | undefined {
            this.mutex.lock();
            try {
                const value = this.data.get(key);
                this.data.delete(key);
                return value;
            } finally {
                this.mutex.unlock();
            }
        }

        public delete(key: K): boolean {
            this.mutex.lock();
            try {
                return this.data.delete(key);
            } finally {
                this.mutex.unlock();
            }
        }

        public clear(): void {
            this.mutex.lock();
            try {
                this.data.clear();
            } finally {
                this.mutex.unlock();
            }
        }

        public override get(key: K): V | undefined {
            this.mutex.lock();
            try {
                return this.data.get(key);
            } finally {
                this.mutex.unlock();
            }
        }

        public override has(key: K): boolean {
            this.mutex.lock();
            try {
                return this.data.has(key);
            } finally {
                this.mutex.unlock();
            }
        }

        public override get size(): int {
            this.mutex.lock();
            try {
                return this.data.size;
            } finally {
                this.mutex.unlock();
            }
        }

        public override keys(): IterableIterator<K> {
            this.mutex.lock();
            try {
                return new ConcurrentHashMapIterator<K>(this.mutex, this.data.keys());
            } finally {
                this.mutex.unlock();
            }
        }

        public override values(): IterableIterator<V> {
            this.mutex.lock();
            try {
                return new ConcurrentHashMapIterator<V>(this.mutex, this.data.values());
            } finally {
                this.mutex.unlock();
            }
        }

        public override entries(): IterableIterator<[K, V]> {
            this.mutex.lock();
            try {
                return new ConcurrentHashMapIterator<[K, V]>(this.mutex, this.data.entries());
            } finally {
                this.mutex.unlock();
            }
        }

        public isEmpty(): boolean {
            return this.size === 0;
        }

        public override $_iterator(): IterableIterator<[K, V]> {
            return this.entries();
        }

        public forEach(callbackfn: (value: V, key: K, map: ConcurrentHashMap<K, V>) => void): void {
            for (const entry of this.entries()) {
                callbackfn(entry[1], entry[0], this);
            }
        }

        public override forEach(callbackfn: (value: V, key: K) => void): void {
            for (const entry of this.entries()) {
                callbackfn(entry[1], entry[0]);
            }
        }
    }
}
