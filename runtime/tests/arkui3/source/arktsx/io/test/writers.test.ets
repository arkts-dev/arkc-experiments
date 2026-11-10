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
import { StringWriter, JSONWriter, ByteStream, DataBuffer, DirectBuffer } from "arktsx.io"
import { OutI32 } from "arktsx.utils"

// Mock ByteStream that stores written data in an internal buffer
class MockByteStream implements ByteStream {
    private writtenData: DirectBuffer
    private readOffset: int = 0

    constructor() {
        super()
        this.writtenData = new DirectBuffer(0)
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        // Ensure we have enough capacity
        const newSize = this.writtenData.length() + count
        const newBuffer = new DirectBuffer(newSize)
        // Copy existing data
        if (this.writtenData.length() > 0) {
            newBuffer.copyFrom(this.writtenData, 0, 0, this.writtenData.length())
        }
        // Copy new data
        newBuffer.copyFrom(buffer, offset, this.writtenData.length(), count)
        this.writtenData.close()
        this.writtenData = newBuffer
        return count
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        const remaining = this.writtenData.length() - this.readOffset
        if (remaining <= 0) {
            return 0
        }
        const toRead = Math.min(remaining, buffer.length() - offset).toInt()
        buffer.copyFrom(this.writtenData, this.readOffset, offset, toRead)
        this.readOffset += toRead
        return toRead
    }

    async close(): Promise<void> {
        this.writtenData.close()
    }

    getWrittenData(): DirectBuffer {
        return this.writtenData
    }

    getWrittenString(usedBytes: OutI32): string {
        return this.writtenData.decodeToString(0, this.writtenData.length(), usedBytes)
    }
}

export async function main(): Promise<void> {
    await Async.suite("StringWriter and JSONWriter", async () => {
        await Async.test("StringWriter writes string to stream", async () => {
            const mockStream = new MockByteStream()
            const writer = new StringWriter(mockStream, 1024)
            try {
                const testString = "Hello, world!"
                const written = await writer.write(testString)
                Assert.equal(written, testString.length, "Should write all bytes")
                const usedBytes = new OutI32()
                const writtenString = mockStream.getWrittenString(usedBytes)
                Assert.equal(writtenString, testString, "Written string should match")
                Assert.equal(usedBytes.get(), mockStream.getWrittenData().length(), "Used bytes should match buffer size")
            } finally {
                writer.close()
                await mockStream.close()
            }
        })

        await Async.test("StringWriter handles empty string", async () => {
            const mockStream = new MockByteStream()
            const writer = new StringWriter(mockStream)
            try {
                const written = await writer.write("")
                Assert.equal(written, 0, "Empty string should write 0 bytes")
            } finally {
                writer.close()
                await mockStream.close()
            }
        })

        await Async.test("StringWriter closes buffer", async () => {
            const mockStream = new MockByteStream()
            const writer = new StringWriter(mockStream)
            try {
                await writer.write("test")
                writer.close()
                // After close, buffer should be closed; we cannot verify directly but ensure no crash
            } finally {
                await mockStream.close()
            }
        })

        await Async.test("JSONWriter writes plain object", async () => {
            const mockStream = new MockByteStream()
            const writer = new JSONWriter(mockStream)
            try {
                const obj: TestObject = { key: "value", value: 42 }
                const written = await writer.writeObject(obj)
                Assert.isTrue(written > 0, "Should write some bytes")
                const usedBytes = new OutI32()
                const writtenString = mockStream.getWrittenString(usedBytes)
                const parsed = JSON.parseJsonElement(writtenString)
                Assert.equal(parsed.tryGetElement("key")?.asString(), "value")
                Assert.equal(usedBytes.get(), mockStream.getWrittenData().length(), "Used bytes should match buffer size")
            } finally {
                writer.close()
                await mockStream.close()
            }
        })


        await Async.test("JSONWriter closes underlying StringWriter", async () => {
            const mockStream = new MockByteStream()
            const writer = new JSONWriter(mockStream)
            try {
                await writer.write(JSON.parseJsonElement('{"test":true}'))
                writer.close()
            } finally {
                await mockStream.close()
            }
        })
    })
}

interface TestObject {
    key: string
    value: int
}