/**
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

package std.containers;

/**
* The containers.stackless module provides concurrent containers for stackless coroutines.
 */
export namespace containers.stackless {

    /**
    * ArrayConcurrentQueue is a bounded, thread-safe concurrent queue backed by a fixed-size array;
    * ArrayConcurrentQueue supports both asynchronous and non-blocking
    * insertion and removal operations.
    */
    export class ArrayConcurrentQueue<T extends Object> implements ConcurrentQueue<T> {
        /**
        * Constructs a ArrayConcurrentQueue with provided capacity.
        *
        * @param { int } capacity the capacity of the ArrayConcurrentQueue
        */
        constructor(capacity: int) {
            if (capacity <= 0) {
                // NOTE(ypigunova): #33368 Add typed error
                throw new RangeError("Invalid capacity for ArrayConcurrentQueue's constructor.");
            }
            this.capacitySize = capacity;
            this.array = Array.create<T|undefined>(this.capacitySize, undefined);
            this.mutex = new Mutex();
        }

        /**
        * Constructs a ArrayConcurrentQueue with provided capaity from iterable.
        *
        * @param { int } capacity the capacity of the ArrayConcurrentQueue
        * @param { Iterable<T> } iterable the iterable instance to initialize ArrayConcurrentQueue
        */
        constructor(capacity: int, iterable: Iterable<T>) {
            this(capacity)
            const entriesIter = iterable.$_iterator();
            for (let iterRes = entriesIter.next(); !iterRes.done; iterRes = entriesIter.next()) {
                const val = iterRes.value;
                if (val !== undefined) {
                    if (!this.add(val)) {
                        throw new RangeError("ArrayConcurrentQueue:: iterable exceeds capacity");
                    }
                }
            }
        }

        /**
        * Adds an element to the queue, waiting asynchronously if full.
        *
        * @param { T } el Adds an element to the queue, waiting asynchronously if full.
        * @returns { Promise<void> } A Promise that resolves when the element has been successfully added to the queue.
        */
        public async push(el: T): Promise<void> {
            while (true) {
                let ready: Promise<void>;
                this.mutex.lock();
                try {
                    if (!this.isQueueFull) {
                        this.enqueue(el);
                        return;
                    }
                    ready = this.producers.wait();
                } finally {
                    this.mutex.unlock();
                }
                await ready;
            }
        }

        /**
        * Removes and returns the first element in the ConcurrentQueue. If the queue is empty, waiting asynchronously.
        *
        * @returns { Promise<T> } A Promise that resolves when the element has been successfully removed from the queue.
        */
        public async pop(): Promise<Awaited<T>> {
            while (true) {
                let ready: Promise<void>;
                this.mutex.lock();
                try {
                    if (!this.isQueueEmpty) {
                        return Promise.resolve(this.dequeue());
                    }
                    ready = this.consumers.wait();
                } finally {
                    this.mutex.unlock();
                }
                await ready;
            }
        }

        /**
        * The insert operation. Returns true upon success and false if no space is currently available, non-blocking.
        *
        * @param { T } element the element inserted to the ConcurrentQueue
        * @returns { boolean } True upon success and false if no space is currently available.
        */
        public override add(element: T): boolean {
            this.mutex.lock();
            try {
                if (this.isQueueFull) {
                    return false;
                }
                this.enqueue(element);
                return true;
            } finally {
                this.mutex.unlock();
            }
        }

        /**
        * The poll operation. Pop one element and return it if the queue is not empty.
        * Returns undefined when the queue is empty. Non-blocking.
        *
        * @returns { T | undefined } the deleted element or undefined when the queue is empty.
        */
        public override poll(): T | undefined {
            this.mutex.lock();
            try {
                if (this.isQueueEmpty) {
                    return undefined;
                }
                return this.dequeue();
            } finally {
                this.mutex.unlock();
            }
        }

        /**
        * Returns the first element in a ConcurrentQueue.
        *
        * @returns { T | undefined } the first element or undefined when the queue is empty.
        */
        public override getFirst(): T | undefined {
            this.mutex.lock();
            try {
                if (this.isQueueEmpty) {
                    return undefined;
                }
                const value = this.array[this.curHeadIdx];
                return value;
            } finally {
                this.mutex.unlock();
            }
        }

        /**
        * Returns the end element in a ArrayConcurrentQueue.
        *
        * @returns { T | undefined } the end element or undefined when the queue is empty.
        */
        public getEnd(): T | undefined {
            this.mutex.lock();
            try {
                if (this.isQueueEmpty) {
                    return undefined;
                }
                let tailIdx = this.curTailIdx;
                if (this.curTailIdx == 0) {
                    tailIdx = this.capacitySize;
                }
                const value = this.array[tailIdx - 1];
                return value;
            } finally {
                this.mutex.unlock();
            }
        }

        /**
        * Returns the size of an ArrayConcurrentQueue.
        *
        * @returns { int } size
        */
        public override get size(): int {
            this.mutex.lock();
            try {
                let size: int = 0;
                if (this.curTailIdx >= this.curHeadIdx && !this.isQueueFull) {
                    size = this.curTailIdx - this.curHeadIdx;
                } else {
                    size = this.curTailIdx - this.curHeadIdx + this.capacitySize;
                }
                return size;
            } finally {
                this.mutex.unlock();
            }
        }

        /**
        * Checks if the ConcurrentQueue is empty.
        *
        * @returns { boolean } True if a ConcurrentQueue has no elements, otherwise false.
        */
        public override isEmpty(): boolean {
            return this.size == 0;
        }

        /**
        * Returns the capacity of a ConcurrentQueue.
        *
        * @returns { int } the capacity of the ConcurrentQueue.
        */
        public override get capacity(): int {
            return this.capacitySize;
        }

        /**
        * Returns the number of additional elements that this queue can ideally accept without blocking.
        *
        * @returns { int } the remaining capacity of the ConcurrentQueue.
        */
        public override remainingCapacity(): int {
            return this.capacitySize - this.size;
        }

        private enqueue(element: T): void {
            this.array[this.curTailIdx] = element;
            this.increaseTailIdx();
            this.consumers.notifyOne();
        }

        private dequeue(): T {
            const value = this.array[this.curHeadIdx]!;
            this.array[this.curHeadIdx] = undefined;
            this.increaseHeadIdx();
            this.producers.notifyOne();
            return value;
        }

        private increaseTailIdx(): void {
            this.curTailIdx++;
            this.curTailIdx = this.curTailIdx % this.capacitySize;
            if (this.isQueueEmpty) {
                this.isQueueEmpty = false;
            }
            if (this.curTailIdx == this.curHeadIdx) {
                this.isQueueFull = true;
            }
        }

        private increaseHeadIdx(): void {
            this.curHeadIdx++;
            this.curHeadIdx = this.curHeadIdx % this.capacitySize;
            if (this.isQueueFull) {
                this.isQueueFull = false;
            }
            if (this.curHeadIdx == this.curTailIdx) {
                this.isQueueEmpty = true;
            }
        }

        private array: Array<T|undefined>;                     // Array, where all ArrayConcurrentQueue elements will be located
        private curHeadIdx: int = 0;                           // Index of the first element in a ArrayConcurrentQueue
        private curTailIdx: int = 0;                           // Index of the last element in a ArrayConcurrentQueue
        private mutex: Mutex;                                 // push/pop Mutex
        private readonly consumers = new WaitersList();
        private readonly producers = new WaitersList();
        private capacitySize: int = 0;
        private isQueueFull: boolean = false;
        private isQueueEmpty: boolean = true;
    }
}
