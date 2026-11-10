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
import { Libc } from "arktsx.libc"

// Test JSONSSEReader with simple SSE data
export async function testJSONSSEReaderBasic(): Promise<void> {
    console.log("Testing JSONSSEReader with complete SSE event")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)

    // Feed a complete SSE event
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const element = await jsonReader.read()
        Assert.notEqual(element, undefined, "Should have parsed JSON element")
        console.log("Successfully parsed JSON element")

        // Verify structure
        const choicesElem = element!.tryGetElement("choices")
        Assert.notEqual(choicesElem, undefined, "Should have choices element")

        if (choicesElem !== undefined) {
            const choicesArray = choicesElem.asArray()
            Assert.equal(choicesArray.length, 1, "Should have one choice")

            const firstChoice = choicesArray[0]
            const deltaElem = firstChoice.tryGetElement("delta")
            Assert.notEqual(deltaElem, undefined, "Should have delta element")

            if (deltaElem !== undefined) {
                const contentElem = deltaElem.tryGetElement("content")
                Assert.notEqual(contentElem, undefined, "Should have content element")
                Assert.equal(contentElem!.asString(), "Hello", "Content should be 'Hello'")
            }
        }

        console.log("✓ JSONSSEReader test passed")
    } catch (e) {
        console.error(`JSONSSEReader test failed: ${e}`)
        throw e
    }
}

// Test JSONSSEReader with fragmented JSON (original issue)
export async function testJSONSSEReaderFragmented(): Promise<void> {
    console.log("Testing JSONSSEReader with fragmented JSON")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)

    // Feed fragmented JSON (split at bad boundary)
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"Test"}')
    chunkReader.addChunk(',"logprobs":null,"finish_reason":null}]}\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const element = await jsonReader.read()
        Assert.notEqual(element, undefined, "Should have parsed JSON element")
        console.log("Successfully parsed fragmented JSON")

        const choicesElem = element!.tryGetElement("choices")
        Assert.notEqual(choicesElem, undefined, "Should have choices element")

        if (choicesElem !== undefined) {
            const choicesArray = choicesElem.asArray()
            Assert.equal(choicesArray.length, 1, "Should have one choice")

            const firstChoice = choicesArray[0]
            const deltaElem = firstChoice.tryGetElement("delta")
            Assert.notEqual(deltaElem, undefined, "Should have delta element")

            if (deltaElem !== undefined) {
                const contentElem = deltaElem.tryGetElement("content")
                Assert.notEqual(contentElem, undefined, "Should have content element")
                Assert.equal(contentElem!.asString(), "Test", "Content should be 'Test'")
            }
        }

        console.log("✓ JSONSSEReader fragmented test passed")
    } catch (e) {
        console.error(`JSONSSEReader fragmented test failed: ${e}`)
        throw e
    }
}

// Test JSONSSEReader with [DONE] marker
export async function testJSONSSEReaderDoneMarker(): Promise<void> {
    console.log("Testing JSONSSEReader with [DONE] marker")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)

    chunkReader.addChunk('data: [DONE]\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const element = await jsonReader.read()
        if (element !== undefined) {
            console.error(`Expected undefined for [DONE] marker, got: ${element}`)
            throw new Error("Expected undefined for [DONE] marker")
        }
        console.log(`✓ Correctly returned undefined for [DONE] marker`)
    } catch (e) {
        console.error(`Unexpected error: ${e}`)
        throw e
    }
}

// Test JSONSSEReader does not duplicate lines
export async function testJSONSSEReaderDuplicateLines(): Promise<void> {
    console.log("Testing JSONSSEReader duplicate lines detection")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)

    // Feed a single SSE event followed by EOF
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const element1 = await jsonReader.read()
        Assert.notEqual(element1, undefined, "First read should return element")
        console.log("First read returned element")

        const element2 = await jsonReader.read()
        if (element2 !== undefined) {
            console.error(`Second read should return undefined after EOF, got: ${element2}`)
            throw new Error("JSONSSEReader returned duplicate element")
        }
        console.log("✓ Second read correctly returned undefined")
    } catch (e) {
        console.error(`Duplicate lines test failed: ${e}`)
        throw e
    }
}

// Test JSONSSEReader with multiple SSE events
export async function testJSONSSEReaderMultipleEvents(): Promise<void> {
    console.log("Testing JSONSSEReader with multiple SSE events")

    const chunkReader = new BufferedChunkReader()
    const jsonReader = new JSONSSEReader(chunkReader)

    // Feed 3 distinct SSE events
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"A"}}]}\n\n')
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"B"}}]}\n\n')
    chunkReader.addChunk('data: {"choices":[{"delta":{"content":"C"}}]}\n\n')
    chunkReader.addChunk(undefined)  // EOF

    try {
        const elements: jsonx.JsonElement[] = []
        while (true) {
            const element = await jsonReader.read()
            if (element === undefined) break
            elements.push(element)
        }
        Assert.equal(elements.length, 3, "Should have parsed exactly 3 elements")
        // Verify content
        for (let i = 0; i < elements.length; i++) {
            const elem = elements[i]
            const choicesElem = elem.tryGetElement("choices")
            if (choicesElem !== undefined) {
                const choicesArray = choicesElem.asArray()
                if (choicesArray.length > 0) {
                    const firstChoice = choicesArray[0]
                    const deltaElem = firstChoice.tryGetElement("delta")
                    if (deltaElem !== undefined) {
                        const contentElem = deltaElem.tryGetElement("content")
                        if (contentElem !== undefined) {
                            const content = contentElem.asString()
                            const expected = ["A", "B", "C"][i]
                            Assert.equal(content, expected, `Element ${i} content mismatch`)
                        }
                    }
                }
            }
        }
        console.log("✓ Multiple events test passed")
    } catch (e) {
        console.error(`Multiple events test failed: ${e}`)
        throw e
    }
}

// First test file in discovery order: loading the Libc native module registers
// it as InteropNativeModule, which later suites rely on.
export async function main(): Promise<void> {
    Libc.initCrashHandlers()
    await testJSONSSEReaderBasic()
    await testJSONSSEReaderFragmented()
    await testJSONSSEReaderDoneMarker()
    await testJSONSSEReaderDuplicateLines()
    await testJSONSSEReaderMultipleEvents()
}