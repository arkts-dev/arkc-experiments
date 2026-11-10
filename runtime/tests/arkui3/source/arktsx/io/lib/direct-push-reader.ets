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

/**
 * DirectPushReader — accepts pushed jsonx.JsonElement elements and
 * forwards them directly to a PushSink (push mode) or resolves
 * pending read() (pull mode), without an intermediate queue.
 *
 * Implements both Reader and PushReader so consumers can use the
 * efficient push path (rememberPushReader) with zero-copy delivery.
 */

import { Reader, PushReader, PushSink } from "./stream"

type ElementResolver = (value: jsonx.JsonElement | undefined) => void

export class DirectPushReader implements Reader<jsonx.JsonElement>, PushReader<jsonx.JsonElement> {
    private sink: PushSink<jsonx.JsonElement> | undefined = undefined
    private buffer: jsonx.JsonElement[] = []
    private readIndex: int = 0
    private pending: ElementResolver | undefined = undefined
    private closed: boolean = false

    /**
     * Push an element into the pipeline.
     * - Push mode: forwards directly to sink (zero-copy)
     * - Pull mode: resolves pending read(), or buffers if none pending
     */
    push(element: jsonx.JsonElement): void {
        if (this.closed) return
        const s = this.sink
        const p = this.pending
        if (s !== undefined) {
            // Push mode — deliver to sink immediately
            s.onNext(element)
        } else if (p !== undefined) {
            // Pull mode — resolve pending read directly
            this.pending = undefined
            p(element)
        } else {
            // No consumer waiting — buffer briefly
            this.buffer.push(element)
        }
    }

    // ── PushReader ──────────────────────────────────────────────────

    start(sink: PushSink<jsonx.JsonElement>): void {
        this.sink = sink
        // Drain any buffered elements
        if (this.buffer.length > 0) {
            for (let i: int = 0; i < this.buffer.length; i++) {
                sink.onNext(this.buffer[i])
            }
            this.buffer = []
        }
    }

    // ── Reader (pull fallback) ──────────────────────────────────────

    async read(): Promise<jsonx.JsonElement | undefined> {
        if (this.closed) return undefined
        // Drain buffer first
        if (this.readIndex < this.buffer.length) {
            const el = this.buffer[this.readIndex]!
            this.readIndex++
            return el
        }
        // Block until push() delivers
        return new Promise<jsonx.JsonElement | undefined>((resolve: ElementResolver): void => {
            this.pending = resolve
        })
    }

    close(): void {
        this.closed = true
        this.sink = undefined
        this.buffer = []
        this.readIndex = 0
        const p = this.pending
        if (p !== undefined) {
            this.pending = undefined
            p(undefined)
        }
    }
}
