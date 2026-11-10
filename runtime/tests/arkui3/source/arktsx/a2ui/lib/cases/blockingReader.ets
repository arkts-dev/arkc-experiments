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

import { Reader, Writer } from "arktsx.io"

/**
 * Drivable string source for feeding the A2UI streaming pipeline.
 *
 * `read()` returns the next queued chunk, or — when the queue is empty and the stream
 * is not at EOF — a pending Promise resolved by a later `push()`. This lets a host
 * (browser, sweep, measure harness) push one file's command stream at a time across
 * render frames and detect when it has been fully consumed via `isDrained()`.
 */
export class BlockingChunkReader implements Reader<string> {
    private queue: string[] = []
    private pending: ((value: string | undefined) => void) | undefined = undefined
    private closed: boolean = false
    bytesPushed: int = 0
    bytesDelivered: int = 0

    async read(): Promise<string | undefined> {
        if (this.queue.length > 0) {
            const chunk = this.queue[0]
            this.queue.splice(0, 1)
            this.bytesDelivered += chunk.length
            return chunk
        }
        if (this.closed) {
            return undefined
        }
        return new Promise<string | undefined>((resolve: (value: string | undefined) => void) => {
            this.pending = resolve
        })
    }

    /** Enqueue a chunk. If a read() is pending, resolve it immediately. */
    push(chunk: string): void {
        this.bytesPushed += chunk.length
        const pending = this.pending
        if (pending !== undefined) {
            this.pending = undefined
            pending(chunk)
            this.bytesDelivered += chunk.length
            return
        }
        this.queue.push(chunk)
    }

    /** True when every pushed byte has been delivered to a consumer. */
    isDrained(): boolean {
        return this.bytesDelivered >= this.bytesPushed && this.queue.length === 0
    }

    /**
     * Drop every still-queued (not-yet-consumed) chunk and rebaseline the drain
     * counters. Used when switching examples so stale messages from the previous
     * case can't interleave with the next case's stream — the previous surface can
     * then be removed completely and promptly. A pending read() is left intact; the
     * next push() resolves it.
     */
    reset(): void {
        this.queue = []
        this.bytesPushed = this.bytesDelivered
    }

    /** Signal end of stream: a pending read resolves undefined; future reads return undefined. */
    signalEof(): void {
        this.closed = true
        const pending = this.pending
        if (pending !== undefined) {
            this.pending = undefined
            pending(undefined)
        }
    }

    close(): void {
        this.queue = []
        this.signalEof()
    }
}

/** Writer that discards everything (server-action sink — no interaction in headless hosts). */
export class NullWriter<T> implements Writer<T> {
    async write(_item: T): Promise<int> {
        return 0
    }
    close(): void {
        // no-op
    }
}
