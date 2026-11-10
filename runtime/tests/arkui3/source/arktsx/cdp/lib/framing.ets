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

import { DirectBuffer } from "arktsx.io"
import { OutI32 } from "arktsx.utils"

// The underlying WebSocketStream is a byte stream: one read() returns an
// arbitrary chunk of at most 64 KiB with no message boundaries, so a CDP text
// frame of ~1 MB (e.g. HeapProfiler.addHeapSnapshotChunk) arrives as ~16 reads.
// This framer reassembles complete JSON messages from those chunks.
//
// It is a byte-level state machine: track whether we are inside a JSON string,
// whether the previous byte was a backslash escaping this one, and the brace
// depth outside strings. A message is complete when its opening '{' finds the
// matching '}'. Scanning bytes (not decoded characters) is safe: UTF-8
// continuation bytes are >= 0x80 and can never collide with the ASCII bytes
// the scanner reacts to, and messages are decoded to a string only once whole,
// so a multi-byte sequence is never split mid-character by the decoder.
//
// Each byte is visited exactly once, so reassembling a message costs O(bytes)
// regardless of how many chunks it arrived in.
export class CdpMessageFramer {
    // A single CDP message should never approach this size (heap-snapshot
    // chunk envelopes are ~1 MB); the cap turns a desynchronized stream into a
    // loud error instead of unbounded growth.
    private static readonly maxMessageBytes: int = 256 * 1024 * 1024

    private buffer: DirectBuffer
    private validLength: int = 0
    // Scanner state, persisting across append() calls.
    private scanPos: int = 0
    private depth: int = 0
    private inString: boolean = false
    private escaped: boolean = false
    private started: boolean = false
    private messageStart: int = 0

    constructor() {
        this.buffer = new DirectBuffer(64 * 1024)
    }

    /** Append raw bytes received from the stream. */
    append(chunk: DirectBuffer, offset: int, count: int): void {
        if (count <= 0) return
        const needed: int = this.validLength + count
        if (needed > CdpMessageFramer.maxMessageBytes) {
            throw new Error(`CdpMessageFramer: message exceeds ${CdpMessageFramer.maxMessageBytes} bytes (desynchronized stream?)`)
        }
        if (needed > this.buffer.length()) {
            let capacity: int = this.buffer.length()
            while (capacity < needed) {
                capacity = capacity * 2
            }
            const grown = new DirectBuffer(capacity)
            grown.copyFrom(this.buffer, 0, 0, this.validLength)
            this.buffer.close()
            this.buffer = grown
        }
        this.buffer.copyFrom(chunk, offset, this.validLength, count)
        this.validLength = needed
    }

    /**
     * Return the next complete JSON message as a string, or undefined when no
     * complete message is buffered yet. Consumes the returned message; call
     * repeatedly until it returns undefined to drain everything buffered.
     */
    nextMessage(): string | undefined {
        while (this.scanPos < this.validLength) {
            const currentByte: int = this.buffer.readInt8(this.scanPos)
            this.scanPos++
            if (!this.started) {
                // Skip anything between messages (whitespace) until '{'.
                if (currentByte != 0x7B) {
                    continue
                }
                this.started = true
                this.messageStart = this.scanPos - 1
                this.depth = 1
                continue
            }
            if (this.escaped) {
                // Escape flag is only ever set for a backslash inside a
                // string; consume the escaped byte unconditionally.
                this.escaped = false
                continue
            }
            if (this.inString) {
                if (currentByte == 0x5C) {
                    // Backslash: the next byte is escaped, whatever it is.
                    this.escaped = true
                } else if (currentByte == 0x22) {
                    this.inString = false
                }
                continue
            }
            if (currentByte == 0x22) {
                this.inString = true
                continue
            }
            if (currentByte == 0x7B) {
                this.depth++
                continue
            }
            if (currentByte == 0x7D) {
                this.depth--
                if (this.depth == 0) {
                    const message = this.buffer.decodeToString(this.messageStart, this.scanPos - this.messageStart, new OutI32())
                    this.resetScanner()
                    this.compact()
                    return message
                }
                continue
            }
            // Any other byte (including '[' ']' and UTF-8 continuations) does
            // not change the scanner state.
        }
        // Ran out of buffered bytes with the message incomplete. If we were
        // still skipping pre-message junk there is nothing worth keeping —
        // drop it; otherwise keep the partial message for the next append.
        if (!this.started && this.scanPos > 0) {
            this.compact()
        }
        return undefined
    }

    /** Drop all buffered bytes and reset the scanner (used on close). */
    reset(): void {
        this.resetScanner()
        this.validLength = 0
        this.scanPos = 0
    }

    private resetScanner(): void {
        this.started = false
        this.inString = false
        this.escaped = false
        this.depth = 0
    }

    // Move unscanned bytes [scanPos, validLength) to the front. Called only
    // after a completed message or after skipping junk, so the copied tail is
    // small. A fresh buffer is used instead of an in-place shift because
    // copyFrom on overlapping regions of the same buffer is not guaranteed to
    // behave like memmove.
    private compact(): void {
        const remaining: int = this.validLength - this.scanPos
        if (this.scanPos > 0 && remaining > 0) {
            const moved = new DirectBuffer(remaining > 0 ? remaining : 1)
            moved.copyFrom(this.buffer, this.scanPos, 0, remaining)
            this.buffer.copyFrom(moved, 0, 0, remaining)
            moved.close()
        }
        this.validLength = remaining
        this.scanPos = 0
    }
}
