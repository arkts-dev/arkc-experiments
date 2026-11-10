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

import { Assert, suite, test } from "@koalaui/harness"
import { DirectBuffer } from "arktsx.io"
import { encodeStringToDataBuffer } from "arktsx.http-client"
import { CdpMessageFramer } from "arktsx.cdp"

// Pure unit tests for the JSON message framer — no network, no node child.
// The interesting cases mirror what the WebSocket byte stream actually
// delivers: arbitrary chunk splits, JSON-escaped payload content (heap
// snapshot chunks), and multi-byte UTF-8 split mid-sequence.

function chunkText(text: string, chunkSize: int): Array<DirectBuffer> {
    const whole = encodeStringToDataBuffer(text)
    const pieces = new Array<DirectBuffer>()
    for (let offset = 0; offset < whole.length(); offset += chunkSize) {
        const count = Math.min(chunkSize, whole.length() - offset).toInt()
        const piece = new DirectBuffer(count)
        piece.copyFrom(whole, offset, 0, count)
        pieces.push(piece)
    }
    return pieces
}

function feed(framer: CdpMessageFramer, pieces: Array<DirectBuffer>): void {
    for (const piece of pieces) {
        framer.append(piece, 0, piece.length())
    }
}

// A heap-snapshot-chunk-shaped message whose payload string itself contains
// braces and escaped quotes — the delimiter must not be fooled by them.
function chunkEnvelopeMessage(): string {
    const params = new jsonx.JsonElement()
    params.setElement("chunk", jsonx.JsonElement.createString("pre{\"in\\\"ner\"}post"))
    const command = new jsonx.JsonElement()
    command.setElement("method", jsonx.JsonElement.createString("HeapProfiler.addHeapSnapshotChunk"))
    command.setElement("params", params)
    return JSON.stringifyJsonElement(command)
}

export function main(): void {
    suite("CdpMessageFramer", () => {
        test("single small message in one chunk", () => {
            const framer = new CdpMessageFramer()
            feed(framer, chunkText("{\"id\":1,\"result\":{}}", 1024))
            Assert.strictEqual(framer.nextMessage(), "{\"id\":1,\"result\":{}}")
            Assert.isUndefined(framer.nextMessage(), "nothing more should be buffered")
        })

        test("message split across chunks every 3 bytes", () => {
            const framer = new CdpMessageFramer()
            const message = "{\"id\":2,\"result\":{\"value\":12345}}"
            feed(framer, chunkText(message, 3))
            Assert.strictEqual(framer.nextMessage(), message)
            Assert.isUndefined(framer.nextMessage())
        })

        test("braces and escaped quotes inside payload strings", () => {
            const framer = new CdpMessageFramer()
            const message = chunkEnvelopeMessage()
            feed(framer, chunkText(message, 5))
            const decoded = JSON.parseJsonElement(framer.nextMessage() ?? "")
            Assert.equal(decoded.getElement("params").getString("chunk"), "pre{\"in\\\"ner\"}post")
        })

        test("two messages in one chunk with whitespace between", () => {
            const framer = new CdpMessageFramer()
            feed(framer, chunkText("{\"id\":1,\"result\":{}} {\"id\":2,\"result\":{}}", 1024))
            Assert.strictEqual(framer.nextMessage(), "{\"id\":1,\"result\":{}}")
            Assert.strictEqual(framer.nextMessage(), "{\"id\":2,\"result\":{}}")
            Assert.isUndefined(framer.nextMessage())
        })

        test("chunk boundary right after a backslash", () => {
            const params = new jsonx.JsonElement()
            params.setElement("text", jsonx.JsonElement.createString("x\"y"))
            const command = new jsonx.JsonElement()
            command.setElement("id", jsonx.JsonElement.createInteger(7))
            command.setElement("params", params)
            const message = JSON.stringifyJsonElement(command)
            // Split exactly after the escape backslash of the inner quote.
            const whole = encodeStringToDataBuffer(message)
            let backslashPosition = -1
            for (let index = 0; index < whole.length(); index++) {
                if (whole.readInt8(index) == 0x5C) {
                    backslashPosition = index
                    break
                }
            }
            Assert.isTrue(backslashPosition > 0, "message should contain an escape backslash")
            const framer = new CdpMessageFramer()
            feed(framer, chunkText(message, backslashPosition + 1))
            Assert.strictEqual(framer.nextMessage(), message)
        })

        test("multi-byte UTF-8 split mid-sequence", () => {
            const framer = new CdpMessageFramer()
            const params = new jsonx.JsonElement()
            params.setElement("emoji", jsonx.JsonElement.createString("😀😀"))
            const command = new jsonx.JsonElement()
            command.setElement("id", jsonx.JsonElement.createInteger(9))
            command.setElement("params", params)
            const message = JSON.stringifyJsonElement(command)
            // 5-byte chunks guarantee splits inside the 4-byte sequences.
            feed(framer, chunkText(message, 5))
            const decoded = JSON.parseJsonElement(framer.nextMessage() ?? "")
            Assert.equal(decoded.getElement("params").getString("emoji"), "😀😀")
        })
    })
}
