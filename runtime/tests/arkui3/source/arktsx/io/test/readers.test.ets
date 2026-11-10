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
import { StringReader, BufferedChunkReader, JSONSSEReader, StringArrayReader, ByteStream, DataBuffer, DirectBuffer, JsonAccumulatingReader, MonitoringJsonReader, encodeStringToDirectBuffer } from "arktsx.io"

// Mock ByteStream that returns predefined data chunks
class MockReadByteStream implements ByteStream {
    private chunks: DirectBuffer[]
    private index: int = 0

    constructor(chunks: string[]) {
        super()
        this.chunks = chunks.map(chunk => {
            const buffer = new DirectBuffer(chunk.length * 4) // Max UTF-8 bytes
            const bytesWritten = encodeStringToDirectBuffer(chunk, buffer)
            buffer.shrink(bytesWritten)
            return buffer
        })
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        if (this.index >= this.chunks.length) {
            return 0 // EOF
        }
        const chunk = this.chunks[this.index]
        const toRead = Math.min(chunk.length(), buffer.length() - offset).toInt()
        if (toRead <= 0) {
            return 0
        }
        buffer.copyFrom(chunk, 0, offset, toRead)
        // If we read entire chunk, move to next
        if (toRead === chunk.length()) {
            this.index++
        } else {
            // Partial read - shrink chunk for next read
            const remaining = chunk.length() - toRead
            const newChunk = new DirectBuffer(remaining)
            newChunk.copyFrom(chunk, toRead, 0, remaining)
            chunk.close()
            this.chunks[this.index] = newChunk
        }
        return toRead
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        throw new Error("MockReadByteStream.write not implemented")
    }

    async close(): Promise<void> {
        for (const chunk of this.chunks) {
            chunk.close()
        }
        this.chunks = []
    }
}

export async function testReadersClose(): Promise<void> {
    await Async.suite("Reader close() methods", async () => {
        await Async.test("StringReader.close() closes internal buffer", async () => {
            const mockStream = new MockReadByteStream(["Hello, world!"])
            const reader = new StringReader(mockStream)
            try {
                const result = await reader.read()
                Assert.equal(result, "Hello, world!", "Should read string correctly")
            } finally {
                reader.close()
                await mockStream.close()
            }
            // After close, reading should return undefined (EOF)
            // Note: We can't directly test buffer state, but ensure no crash
        })

        await Async.test("StringReader.close() can be called multiple times", async () => {
            const mockStream = new MockReadByteStream(["Test"])
            const reader = new StringReader(mockStream)
            reader.close()
            reader.close() // Should not crash
            await mockStream.close()
        })

        await Async.test("BufferedChunkReader.close() clears buffer and signals EOF", async () => {
            const reader = new BufferedChunkReader()
            reader.addChunk("chunk1")
            reader.addChunk("chunk2")

            // Close before reading
            reader.close()

            // After close, read should return undefined (EOF)
            const result = await reader.read()
            Assert.equal(result, undefined, "Should return undefined after close")

            // Adding more chunks after close should be ignored
            reader.addChunk("chunk3")
            const result2 = await reader.read()
            Assert.equal(result2, undefined, "Should still return undefined after close")
        })

        await Async.test("BufferedChunkReader.close() resolves pending read", async () => {
            const reader = new BufferedChunkReader()

            // Start a read that will block (no chunks yet)
            const readPromise = reader.read()

            // Close while read is pending
            reader.close()

            // Read should resolve with undefined
            const result = await readPromise
            Assert.equal(result, undefined, "Pending read should resolve with undefined on close")
        })

        await Async.test("JSONSSEReader.close() closes source reader", async () => {
            // Create a BufferedChunkReader as source
            const source = new BufferedChunkReader()
            source.addChunk('data: {"test": 123}\n\n')

            const jsonReader = new JSONSSEReader(source)

            try {
                const result = await jsonReader.read()
                Assert.isTrue(result !== undefined, "Should parse JSON")
                Assert.equal(result?.tryGetElement("test")?.asDouble(), 123)
            } finally {
                jsonReader.close()
            }

            // After close, source should be closed
            const sourceRead = await source.read()
            Assert.equal(sourceRead, undefined, "Source reader should return undefined after close")
        })

        await Async.test("JSONSSEReader.close() can be called without reading", async () => {
            const source = new BufferedChunkReader()
            const jsonReader = new JSONSSEReader(source)
            jsonReader.close() // Should not crash
        })

        await Async.test("StringArrayReader.close() does nothing", async () => {
            const reader = new StringArrayReader(["item1", "item2", "item3"])

            // Read first item
            const item1 = await reader.read()
            Assert.equal(item1, "item1", "Should read first item")

            // Close and continue reading
            reader.close()

            const item2 = await reader.read()
            Assert.equal(item2, "item2", "Should still read after close")

            const item3 = await reader.read()
            Assert.equal(item3, "item3", "Should still read third item")

            const eof = await reader.read()
            Assert.equal(eof, undefined, "Should reach EOF")
        })

        await Async.test("Close propagates through reader chain", async () => {
            // Test that closing a composite reader closes its source
            const source = new BufferedChunkReader()
            const jsonReader = new JSONSSEReader(source)

            source.addChunk('data: {"test": "value"}\n\n')

            try {
                const result = await jsonReader.read()
                Assert.isTrue(result !== undefined)
            } finally {
                jsonReader.close()
            }

            // Source reader should be closed
            const sourceRead = await source.read()
            Assert.equal(sourceRead, undefined, "Source should be closed")
        })
    })
}

export async function testJsonAccumulatingReader(): Promise<void> {
    await Async.suite("JsonAccumulatingReader", async () => {
        await Async.test("accumulates chunks and yields JSON", async () => {
            const source = new BufferedChunkReader()
            const reader = new JsonAccumulatingReader(source)

            // Feed partial JSON
            source.addChunk('{"test": 123')
            // Read should block (no complete JSON yet)
            const readPromise = reader.read()
            // Instead, feed completion
            source.addChunk('}')
            const element = await readPromise
            Assert.isTrue(element !== undefined, "Should parse complete JSON")
            Assert.equal(element?.tryGetElement("test")?.asDouble(), 123)

            // EOF
            source.addChunk(undefined)
            const eof = await reader.read()
            Assert.equal(eof, undefined, "Should return undefined on EOF")

            reader.close()
        })

        await Async.test("handles multiple JSON objects across chunks", async () => {
            const source = new BufferedChunkReader()
            const reader = new JsonAccumulatingReader(source)

            // First object split across two chunks
            source.addChunk('{"a": 1}{"b": 2')
            const elem1 = await reader.read()
            Assert.isTrue(elem1 !== undefined)
            Assert.equal(elem1?.tryGetElement("a")?.asDouble(), 1)

            // Second object completed
            source.addChunk('}')
            const elem2 = await reader.read()
            Assert.isTrue(elem2 !== undefined)
            Assert.equal(elem2?.tryGetElement("b")?.asDouble(), 2)

            source.addChunk(undefined)
            const eof = await reader.read()
            Assert.equal(eof, undefined)

            reader.close()
        })

        await Async.test("discards incomplete JSON on EOF", async () => {
            const source = new BufferedChunkReader()
            const reader = new JsonAccumulatingReader(source)

            source.addChunk('{"incomplete": true')
            source.addChunk(undefined) // EOF without closing brace

            const elem = await reader.read()
            Assert.equal(elem, undefined, "Should discard incomplete JSON and return undefined")

            reader.close()
        })

        await Async.test("close propagates to source", async () => {
            const source = new BufferedChunkReader()
            const reader = new JsonAccumulatingReader(source)

            reader.close()
            // Source should be closed
            const sourceRead = await source.read()
            Assert.equal(sourceRead, undefined, "Source should be closed")
        })
    })
}export async function testMonitoringJsonReader(): Promise<void> {
    await Async.suite("MonitoringJsonReader", async () => {
        await Async.test("callback called when value read", async () => {
            const source = new BufferedChunkReader()
            source.addChunk('{"test": 123}')
            let callbackCount = 0
            let lastCallbackValue: jsonx.JsonElement | undefined = undefined
            const jsonReader = new JsonAccumulatingReader(source)
            const reader = new MonitoringJsonReader(jsonReader, (value: jsonx.JsonElement | undefined) => {
                callbackCount++
                lastCallbackValue = value
            })

            const element = await reader.read()
            Assert.isTrue(element !== undefined)
            Assert.equal(callbackCount, 1, "Callback should be called once")
            Assert.isTrue(lastCallbackValue !== undefined, "Callback should receive element for value")

            // EOF
            source.addChunk(undefined)
            const eof = await reader.read()
            Assert.equal(eof, undefined)
            Assert.equal(callbackCount, 2, "Callback should be called for EOF")
            Assert.equal(lastCallbackValue, undefined, "Callback should receive undefined for EOF")

            reader.close()
        })

        await Async.test("callback not called after close", async () => {
            const source = new BufferedChunkReader()
            let callbackCount = 0
            const jsonReader = new JsonAccumulatingReader(source)
            const reader = new MonitoringJsonReader(jsonReader, () => {
                callbackCount++
            })

            reader.close()
            // Adding chunk after close shouldn't trigger callback
            source.addChunk('{"test": 456}')
            const element = await reader.read()
            Assert.equal(element, undefined, "Should return undefined after close")
            Assert.equal(callbackCount, 0, "Callback should not be called after close")
        })

        await Async.test("close propagates to source", async () => {
            const source = new BufferedChunkReader()
            const jsonReader = new JsonAccumulatingReader(source)
            const reader = new MonitoringJsonReader(jsonReader, () => {})

            reader.close()
            const sourceRead = await source.read()
            Assert.equal(sourceRead, undefined, "Source should be closed")
        })

        await Async.test("multiple reads trigger callback each time", async () => {
            const source = new BufferedChunkReader()
            source.addChunk('{"a": 1}{"b": 2}')
            let callbackCount = 0
            const jsonReader = new JsonAccumulatingReader(source)
            const reader = new MonitoringJsonReader(jsonReader, () => {
                callbackCount++
            })

            const elem1 = await reader.read()
            Assert.isTrue(elem1 !== undefined)
            Assert.equal(callbackCount, 1)

            const elem2 = await reader.read()
            Assert.isTrue(elem2 !== undefined)
            Assert.equal(callbackCount, 2)

            source.addChunk(undefined)
            const eof = await reader.read()
            Assert.equal(eof, undefined)
            Assert.equal(callbackCount, 3)

            reader.close()
        })
    })
}

export async function main(): Promise<void> {
    await testReadersClose()
    await testJsonAccumulatingReader()
    await testMonitoringJsonReader()
}
