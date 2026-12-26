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

import { Coroutine } from "arkruntime";

/**
 * A markable queue that allows to accumulate callbacks and to call them to the latest set marker.
 *
 * The queue is a chain of `Block` nodes.
 * Producers append new nodes to one end of the chain,
 * and a marker node records the current position.
 * A single consumer reads nodes from the other end
 * and invokes their callbacks until it reaches the marker.
 * Nodes are never physically removed from the chain;
 * instead their links are atomically "cut" once they have been consumed,
 * which is what makes the queue lock-free.
 *
 * The invocation order depends on the implementation:
 * `DefaultQueue` invokes callbacks in FIFO order (the order they were added),
 * while `ReversedQueue` invokes them in LIFO order (newest first).
 *
 * All methods are safe to call concurrently from several threads or tasks,
 * provided there is a single consumer calling `callCallbacks`.
 *
 * ```mermaid
 * sequenceDiagram
 *     participant W as writer (producer)
 *     participant Q as MarkableQueue
 *     participant R as reader (consumer)
 *
 *     W->>Q: addCallback(a)
 *     W->>Q: addCallback(b)
 *     R->>Q: setMarker()
 *     W->>Q: addCallback(c)
 *     R->>Q: callCallbacks()
 *     Note over Q: a and b are invoked, c stays queued
 * ```
 */
export interface MarkableQueue {
    /**
     * Places a marker at the current tail of the queue.
     *
     * All callbacks added before this call become eligible for the next `callCallbacks`.
     * Only the most recent marker is effective: an earlier marker is superseded by a later one,
     * so a single `callCallbacks` drains everything added up to the latest marker.
     */
    setMarker(): void

    /**
     * Appends the given callback to the queue.
     *
     * The callback is not invoked immediately.
     * It will be invoked by a later `callCallbacks`,
     * provided a marker was set after it was added.
     * @param callback - the callback to invoke
     */
    addCallback(callback: () => void): void

    /**
     * Invokes all callbacks accumulated since the previous drain,
     * up to the latest set marker, in the queue's order (FIFO or LIFO).
     *
     * If no marker is currently set, this method does nothing.
     * Each callback is invoked at most once.
     */
    callCallbacks(): void

    /**
     * Drops the marker and resets the queue to its initial empty state.
     *
     * Any callbacks that were not yet consumed are discarded.
     */
    clear(): void
}

/**
 * Creates a new markable queue to safely process callbacks
 * across several threads or tasks.
 * @param reversed - `false` selects the FIFO `DefaultQueue`,
 *                   `true` selects the LIFO `ReversedQueue`.
 */
export function markableQueue(reversed: boolean = false): MarkableQueue {
    return reversed ? new ReversedQueue() : new DefaultQueue()
}

/**
 * Invokes the callbacks of the nodes in the chain,
 * starting from `from` (inclusive) and
 * stopping just before `to` (exclusive).
 *
 * The terminating `to` node is a marker or a sentinel
 * that must be left in place, so its callback (if any) is not invoked.
 * @param from - the first node to process
 * @param to - the terminating node, excluded from processing
 */
function call(from: Block, to: Block) {
    while (from !== to) {
        from.callback?.()
        from = resolve(from.next)
    }
}

/**
 * Atomically detaches the next node from the given reference and returns it.
 *
 * While the producer has not yet published the link,
 * the consumer spins and retries.
 * @param next - the atomic reference to the next node
 * @returns the consumed node
 */
function resolve(next: AtomicReference<Block | undefined>): Block {
    while (true) {
        const block = next.exchange(undefined)
        if (block) { return block }
        Coroutine.Schedule()
    }
}

/**
 * A lock-free markable queue that invokes callbacks in FIFO order.
 *
 * Callbacks are stored in a forward-linked list
 * anchored by a permanent sentinel node.
 * `first` points to the front of the list
 * (the oldest not-yet-consumed node) and
 * `last` points to its tail (the newest node).
 * Producers append nodes at the tail;
 * the consumer reads from the front,
 * so callbacks are invoked in the order they were added.
 *
 * ```mermaid
 * flowchart LR
 *     first["first"] --> sentinel["sentinel"]
 *     sentinel -->|next| b1["callback 1"]
 *     b1 -->|next| b2["callback 2"]
 *     b2 -->|next| marker["marker"]
 *     last["last"] --> marker
 * ```
 */
class DefaultQueue implements MarkableQueue {
    private readonly last: AtomicReference<Block>
    private readonly first: AtomicReference<Block>
    private readonly marker = new AtomicReference<Block | undefined>(undefined)

    constructor() {
        const initial = new Block()
        this.last = new AtomicReference<Block>(initial)
        this.first = new AtomicReference<Block>(initial)
    }

    setMarker(): void {
        const marker = new Block()
        this.last.exchange(marker).next.store(marker)
        this.marker.store(marker)
    }

    addCallback(callback: () => void): void {
        const block = new Block(callback)
        this.last.exchange(block).next.store(block)
    }

    callCallbacks(): void {
        const marker = this.marker.exchange(undefined)
        if (marker) {
            call(this.first.exchange(marker), marker)
        }
    }

    clear(): void {
        this.last.store(this.first.load())
        this.marker.store(undefined)
    }
}

/**
 * A lock-free markable queue that invokes callbacks in LIFO order.
 *
 * Callbacks are stored as a stack.
 * `last` points to the top of the stack (the newest node).
 * Each new node links to the previous top, and the stack is terminated
 * by a permanent sentinel `Block.LAST`.
 * The consumer reads from the top downwards,
 * so callbacks are invoked in reverse order of insertion.
 *
 * ```mermaid
 * flowchart LR
 *     last["last"] --> marker["marker"]
 *     marker -->|next| b2["callback 2"]
 *     b2 -->|next| b1["callback 1"]
 *     b1 -->|next| sentinel["LAST"]
 * ```
 */
class ReversedQueue implements MarkableQueue {
    private readonly last = new AtomicReference<Block>(Block.LAST)
    private readonly marker = new AtomicReference<Block | undefined>(undefined)

    setMarker(): void {
        const marker = new Block()
        marker.next.store(this.last.exchange(marker))
        this.marker.store(marker)
    }

    addCallback(callback: () => void): void {
        const block = new Block(callback)
        block.next.store(this.last.exchange(block))
    }

    callCallbacks(): void {
        const marker = this.marker.exchange(undefined)
        if (marker) {
            const block = resolve(marker.next)
            marker.next.store(Block.LAST)
            call(block, Block.LAST)
        }
    }

    clear(): void {
        this.last.store(Block.LAST)
        this.marker.store(undefined)
    }
}

/**
 * A node of the lock-free chain.
 * It holds an optional callback and an atomic reference to the next node.
 * A node without a callback is used as a marker or as a sentinel.
 */
class Block {
    /**
     * A shared permanent sentinel that terminates the reversed chain.
     * Its `next` reference is never written, so a single static instance is safe.
     */
    static readonly LAST = new Block()
    readonly next = new AtomicReference<Block | undefined>(undefined)
    readonly callback: (() => void) | undefined

    constructor(callback?: () => void) {
        this.callback = callback
    }
}
