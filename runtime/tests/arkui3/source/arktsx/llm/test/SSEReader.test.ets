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

import { Assert } from "@koalaui/harness"
import { BufferedChunkReader, JSONSSEReader } from "arktsx.io"
import { SSEReader } from "arktsx.llm"

// Test SSEReader extracts content correctly
export async function testSSEReaderBasic(): Promise<void> {
    console.log("Testing SSEReader with complete SSE event")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)
    const sseReader = new SSEReader(jsonReader)

    // Feed a complete SSE event
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const content = await sseReader.read()
        console.log(`Extracted content: "${content}"`)
        Assert.equal(content, "Hello", "Should extract 'Hello' content")
        console.log("✓ SSEReader test passed")
    } catch (e) {
        console.error(`SSEReader test failed: ${e}`)
        throw e
    }
}

// Test SSEReader with multiple events
export async function testSSEReaderMultiple(): Promise<void> {
    console.log("Testing SSEReader with multiple events")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)
    const sseReader = new SSEReader(jsonReader)

    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n')
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":" World"}}]}\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const content1 = await sseReader.read()
        console.log(`First content: "${content1}"`)
        Assert.equal(content1, "Hello", "First should be 'Hello'")

        const content2 = await sseReader.read()
        console.log(`Second content: "${content2}"`)
        Assert.equal(content2, " World", "Second should be ' World'")

        console.log("✓ SSEReader multiple test passed")
    } catch (e) {
        console.error(`SSEReader multiple test failed: ${e}`)
        throw e
    }
}

// Test SSEReader with real SSE example (finish_reason issue)
export async function testSSEReaderRealExample(): Promise<void> {
    console.log("Testing SSEReader with real SSE example")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)
    const sseReader = new SSEReader(jsonReader)

    // Real SSE line from logs with finish_reason
    const sseLine = 'data: {"id":"c5378d77-f9fe-45b9-a728-14bce006d4fc","object":"chat.completion.chunk","created":1771327641,"model":"deepseek-v4-flash","system_fingerprint":"fp_eaab8d114b_prod0820_fp8_kvcache","choices":[{"index":0,"delta":{"content":":**"},"logprobs":null,"finish_reason":null}]}\n\n'
    chunkReader.addChunk(sseLine)
    chunkReader.addChunk(undefined)  // EOF

    try {
        const content = await sseReader.read()
        console.log(`Extracted content: "${content}"`)
        Assert.equal(content, ":**", "Should extract ':**' content")
        console.log("✓ SSEReader real example test passed")
    } catch (e) {
        console.error(`SSEReader real example test failed: ${e}`)
        throw e
    }
}

// Test SSEReader.close() method
export async function testSSEReaderClose(): Promise<void> {
    console.log("Testing SSEReader.close()")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)
    const sseReader = new SSEReader(jsonReader)

    // Feed some data
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n')

    try {
        const content = await sseReader.read()
        Assert.equal(content, "Hello", "Should extract content")

        // Close the reader
        sseReader.close()

        // After close, source should be closed
        const sourceRead = await chunkReader.read()
        Assert.equal(sourceRead, undefined, "Source reader should return undefined after close")

        console.log("✓ SSEReader.close() test passed")
    } catch (e) {
        console.error(`SSEReader.close() test failed: ${e}`)
        throw e
    }
}

export async function main(): Promise<void> {
    await testSSEReaderBasic()
    await testSSEReaderMultiple()
    await testSSEReaderRealExample()
    await testSSEReaderClose()
}