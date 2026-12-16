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

import { Assert, Async } from "@koalaui/harness"
import {
    StringReader,
    ByteStream,
    DataBuffer,
    IOArrayBuffer,
} from "arktsx.io"

// Mock ByteStream that returns predefined chunks of bytes stored in IOArrayBuffer
class MockByteStream implements ByteStream {
    private chunks: IOArrayBuffer[]
    private index: int = 0

    constructor(chunks: IOArrayBuffer[]) {
        super()
        this.chunks = chunks
        this.index = 0
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        if (this.index >= this.chunks.length) {
            return 0 // EOF
        }

        const chunk = this.chunks[this.index]
        this.index++

        // Calculate how many bytes we can copy
        const availableSpace = buffer.length() - offset
        const bytesToCopy = Math.min(chunk.length(), availableSpace).toInt()

        if (bytesToCopy <= 0) {
            return 0
        }

        // Use copyFrom to copy bytes from chunk to buffer
        buffer.copyFrom(chunk, 0, offset, bytesToCopy)
        return bytesToCopy
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        throw new Error("MockByteStream.write not implemented")
    }

    async close(): Promise<void> {
        // nothing to do
    }
}

// Helper to create IOArrayBuffer from byte array
function createBufferFromBytes(bytes: number[]): IOArrayBuffer {
    const buffer = new IOArrayBuffer(bytes.length)
    const view = new Uint8Array(buffer.asArrayBuffer())
    for (let i = 0; i < bytes.length; i++) {
        view[i] = bytes[i]
    }
    return buffer
}

export async function testStringReaderUtf8Boundary(): Promise<void> {
    await Async.suite("StringReader UTF-8 Boundary Tests", async () => {
        await Async.test("StringReader should handle ASCII text correctly", async () => {
            // ASCII "Hello" bytes
            const buffer = createBufferFromBytes([0x48, 0x65, 0x6c, 0x6c, 0x6f])
            const mockStream = new MockByteStream([buffer])
            const reader = new StringReader(mockStream)

            // @SuppressWarnings("redundant-non-null-assertion")
            const result = await reader.read()!
            Assert.equal(result, "Hello", "Should read ASCII text correctly")
        })

        await Async.test("StringReader should handle complete UTF-8 character", async () => {
            // Euro symbol '€' UTF-8 bytes: E2 82 AC
            const buffer = createBufferFromBytes([0xE2, 0x82, 0xAC])
            const mockStream = new MockByteStream([buffer])
            const reader = new StringReader(mockStream)

            const result = (await reader.read())!
            console.log(`Euro symbol result: "${result}", length: ${result.length}, char code: ${result.charCodeAt(0).toString(16)}`)
            Assert.equal(result, "€", "Should decode euro symbol correctly")
        })

        await Async.test("StringReader should handle split UTF-8 character across chunks", async () => {
            // String "A€B" where euro symbol is split after first byte
            // 'A' = 41, '€' = E2 82 AC, 'B' = 42
            // Full bytes: 41 E2 82 AC 42
            // Split after 2 bytes: [41 E2] [82 AC 42]
            const chunk1 = createBufferFromBytes([0x41, 0xE2])        // 'A' + first byte of €
            const chunk2 = createBufferFromBytes([0x82, 0xAC, 0x42])  // remaining bytes of € + 'B'

            console.log(`Chunk1 length: ${chunk1.length()}, Chunk2 length: ${chunk2.length()}`)

            const mockStream = new MockByteStream([chunk1, chunk2])
            const reader = new StringReader(mockStream)

            let fullResult = ""
            while (true) {
                const chunk = await reader.read()
                if (chunk === undefined) break
                fullResult += chunk
            }
            console.log(`Result: "${fullResult}", length: ${fullResult.length}`)
            console.log(`Expected: "A€B"`)

            for (let i = 0; i < fullResult.length; i++) {
                console.log(`  result[${i}]: '${fullResult[i]}' (0x${fullResult.charCodeAt(i).toString(16)})`)
            }

            Assert.equal(fullResult, "A€B", "Should handle split UTF-8 character across chunks")
        })

        await Async.test("StringReader should handle multiple reads with split emoji", async () => {
            // Text: "Hello 🚀 World" where rocket emoji is 4 bytes
            // Bytes: 48 65 6c 6c 6f 20 f0 9f 9a 80 20 57 6f 72 6c 64
            // Split at various points that cut the emoji
            const chunk1 = createBufferFromBytes([
                0x48, 0x65, 0x6c, 0x6c, 0x6f, 0x20, // "Hello "
                0xF0  // first byte of 🚀
            ])
            const chunk2 = createBufferFromBytes([
                0x9F, 0x9A, 0x80,  // remaining bytes of 🚀
                0x20, 0x57, 0x6f, 0x72, 0x6c, 0x64  // " World"
            ])

            console.log(`Split into 2 chunks: ${chunk1.length()}, ${chunk2.length()} bytes`)

            const mockStream = new MockByteStream([chunk1, chunk2])
            const reader = new StringReader(mockStream)

            let fullResult = ""
            while (true) {
                const chunk = await reader.read()
                if (chunk === undefined) break
                fullResult += chunk
            }
            console.log(`Result: "${fullResult}"`)
            console.log(`Expected: "Hello 🚀 World"`)

            Assert.equal(fullResult, "Hello 🚀 World", "Should handle split emoji across chunks")
        })
    })
}
