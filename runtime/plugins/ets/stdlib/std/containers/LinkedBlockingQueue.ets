/**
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

import { SyncCondVar } from "arkruntime";

export namespace containers {
    
    /**
    * A node in the linked list.
    */
    final class ListNode<T> {
        element: T | undefined = undefined;
        next: ListNode<T> | undefined = undefined;

        constructor() { }

        constructor(element: T) {
            this.element = element;
        }
    }

    /**
    * BlockingQueue implementation
    */
    export class LinkedBlockingQueue<T> implements BlockingQueue<T> {

        /**
        * Constructs a default LinkedBlockingQueue.
        */
        constructor() {
            this.actualCapacity = Int.MAX_VALUE;
            this.head = new ListNode<T>();
            this.tail = this.head;
        }

        /**
        * Constructs a LinkedBlockingQueue with the capacity.
        *
        * @param { int } capacity the capacity of LinkedBlockingQueue
        */
        constructor(capacity: int) {
            if (capacity <= 0) {
                throw new RangeError("LinkedBlockingQueue:: Invalid capacity");
            }
            this.actualCapacity = capacity;
            this.head = new ListNode<T>();
            this.tail = this.head;
        }

        /**
        * Constructs a LinkedBlockingQueue with the Iterable.
        *
        * @param { Iterable<T> } iterable the Iterable of LinkedBlockingQueue
        */
        constructor(iterable: Iterable<T>) {
            this.actualCapacity = Int.MAX_VALUE;
            this.head = new ListNode<T>();
            this.tail = this.head;
            // @SuppressWarnings("implicit-truthiness")
            if (iterable) {
                const entriesIter = iterable.$_iterator();
                for (let iterRes = entriesIter.next(); !iterRes.done; iterRes = entriesIter.next()) {
                    const val = iterRes.value;
                    if (val !== undefined) {
                        this.add(val as T);
                    }
                }
            }
        }

        /**
        * Constructs a LinkedBlockingQueue with the Iterable.
        *
        * @param { int } capacity the capacity of LinkedBlockingQueue
        * @param { Iterable<T> } iterable the Iterable of LinkedBlockingQueue
        */
        constructor(capacity: int, iterable: Iterable<T>) {
            if (capacity <= 0) {
                throw new RangeError("LinkedBlockingQueue:: Invalid capacity");
            }
            this.actualCapacity = capacity;
            this.head = new ListNode<T>();
            this.tail = this.head;
            const entriesIter = iterable.$_iterator();
            for (let iterRes = entriesIter.next(); !iterRes.done; iterRes = entriesIter.next()) {
                const val = iterRes.value;
                if (val !== undefined) {
                    this.add(val as T);
                }
            }
        }

        /**
        * Inserts element at the end. If the queue is full, blocking.
        *
        * @param { T } element the element pushed to the BlockingQueue
        */
        override push(element: T): void {
            let newNode = new ListNode<T>(element);
            this.pushMutex.lock();
            this.waitFullQueue();
            this.pushListNode(newNode);
            let c = this.fetchAndAddSize();
            if (c + 1 < this.actualCapacity) {
                this.pushCondVar.notifyOne(this.pushMutex);
            }
            this.pushMutex.unlock();
            if (c == 0)
                this.resumePopQueue();
        }

        /**
        * Removes and returns the first element in the BlockingQueue. If the queue is empty, blocking.
        *
        * @returns { T } the fisrt element poped in the queue.
        */
        override pop(): T {
            this.popMutex.lock();
            this.waitEmptyQueue();
            let c = -1;
            try {
                let firstNode = this.head.next;
                let first = firstNode!.element;
                this.popListNode();
                c = this.fetchAndSubSize();
                if (c - 1 > 0) {
                    this.popCondVar.notifyOne(this.popMutex);
                }
                // @SuppressWarnings("unchecked-cast")
                return first as T;
            } finally {
                this.popMutex.unlock();
                if (c == this.capacity)
                    this.resumePushQueue();
            }
        }

        /**
        * The insert operation. Returns true upon success and false if no space is currently available, no blocking.
        *
        * @param { T } element the element inserted to the BlockingQueue
        *
        * @returns { boolean } True upon success and false if no space is currently available.
        */
        override add(element: T): boolean {
            if (this.atomicsGetSize() == this.actualCapacity) {
                return false;
            }
            let newNode = new ListNode<T>(element);
            let c: int = -1;
            this.pushMutex.lock();
            try {
                if (this.atomicsGetSize() < this.actualCapacity) {
                    this.pushListNode(newNode);
                    c = this.fetchAndAddSize();
                    if (c + 1 < this.actualCapacity) {
                        this.pushCondVar.notifyOne(this.pushMutex);
                    }
                    return true;
                } else {
                    return false;
                }
            } finally {
                this.pushMutex.unlock();
                if (c == 0)
                    this.resumePopQueue();
            }
        }

        /**
        * The poll operation. Pop one element and return it if the queue is not empty.
        * Returns undefined when the queue is empty. No blocking.
        *
        * @returns { T | undefined } the deleted element or undefined when the queue is empty.
        */
        override poll(): T | undefined {
            if (this.atomicsGetSize() == 0) {
                return undefined;
            }
            let c: int = -1;
            this.popMutex.lock();
            try {
                if (this.atomicsGetSize() > 0) {
                    let firstNode = this.head.next;
                    let first = firstNode!.element;
                    this.popListNode();
                    c = this.fetchAndSubSize();
                    if (c - 1 > 0) {
                        this.popCondVar.notifyOne(this.popMutex);
                    }
                    return first;
                } else {
                    return undefined;
                }
            } finally {
                this.popMutex.unlock();
                if (c == this.capacity)
                    this.resumePushQueue();
            }
        }

        /**
        * Returns the first element in a BlockingQueue.
        *
        * @returns { T | undefined } the first element or undefined when the queue is empty.
        */
        override getFirst(): T | undefined {
            this.popMutex.lock();
            try {
                return this.head.next?.element;
            } finally {
                this.popMutex.unlock();
            }
        }

        /**
        * Returns the end element in a LinkedBlockingQueue.
        *
        * @returns { T | undefined } the end element or undefined when the queue is empty.
        */
        public getEnd(): T | undefined {
            this.pushMutex.lock();
            try {
                this.popMutex.lock();
                let element = this.tail.element;
                this.popMutex.unlock();
                return element;
            } finally {
                this.pushMutex.unlock();
            }
        }

        /**
        * Checks if the BlockingQueue is empty.
        *
        * @returns { boolean } True if a BlockingQueue has no elements, otherwise false.
        */
        override isEmpty(): boolean {
            return this.atomicsGetSize() == 0;
        }

        /**
        * Returns the size of a BlockingQueue.
        *
        * @returns { int } the size of the BlockingQueue.
        */
        override get size(): int {
            return this.atomicsGetSize();
        }

        /**
        * Returns the capacity of a BlockingQueue.
        *
        * @returns { int } the capacity of the BlockingQueue.
        */
        override get capacity(): int {
            return this.actualCapacity;
        }

        /**
        * Returns the number of additional elements that this queue can ideally accept without blocking.
        *
        * @returns { int } the remainingcapacity of the BlockingQueue.
        */
        override remainingCapacity(): int {
            return this.actualCapacity - this.atomicsGetSize();
        }

        private waitFullQueue() {
            while (this.atomicsGetSize() == this.actualCapacity) {
                this.pushCondVar.wait(this.pushMutex);
            }
        }

        private waitEmptyQueue() {
            while (this.atomicsGetSize() == 0) {
                this.popCondVar.wait(this.popMutex);
            }
        }

        private resumePopQueue() {
            this.popMutex.lock();
            this.popCondVar.notifyOne(this.popMutex);
            this.popMutex.unlock();
        }

        private resumePushQueue() {
            this.pushMutex.lock();
            this.pushCondVar.notifyOne(this.pushMutex);
            this.pushMutex.unlock();
        }

        private fetchAndAddSize(): int {
            return this.actualSize.fetchAdd(1);
        }

        private fetchAndSubSize(): int {
            return this.actualSize.fetchSub(1);
        }

        private atomicsGetSize(): int {
            return this.actualSize.load();
        }

        private pushListNode(newNode: ListNode<T>): void {
            this.tail.next = newNode;
            this.tail = newNode;
            return;
        }

        private popListNode(): void {
            let firstNode = this.head.next;
            let h = this.head;
            h.next = h;
            this.head = firstNode!;
            firstNode.element = undefined;
            return;
        }

        // Mutexes and condition variables for synchronization
        private pushMutex: Mutex = new Mutex();      // push/add mutex
        private popMutex: Mutex = new Mutex();       // pop/remove mutex
        private pushCondVar: SyncCondVar = new SyncCondVar();  // push/add CondVar, notify when NotFull
        private popCondVar: SyncCondVar = new SyncCondVar();   // pop/remove CondVar, notify when NotEmpty
        // The actual capacity and size of the LinkedBlockingQueue
        private actualCapacity: int = Int.MAX_VALUE;        // the capacity of the LinkedBlockingQueue.
        private actualSize: AtomicInt = new AtomicInt(0);   // the size of the LinkedBlockingQueue.
        // The head and tail nodes of the linked list
        private head: ListNode<T>;                          // the dummy head node of the linked list.
        private tail: ListNode<T>;                          // the tail node of the linked list.
    }
}
