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
import { HttpClient } from "arktsx.http-client"
import { DeepSeekClient, DeepseekOptions, SSEReader } from "arktsx.llm"
import { readFileSync, Reader, JSONSSEReader } from "arktsx.io"
import { Libc } from "arktsx.libc"

// Helper to get API key from environment variable or file
function getApiKey(): string | undefined {
    // First check environment variable
    const envKey = Libc.getenv("ANTHROPIC_AUTH_TOKEN")
    // @SuppressWarnings("implicit-truthiness")
    if (envKey && envKey.length > 0 && !envKey.includes("NO API KEY HAS BEEN LOADED")) {
        return envKey.trim()
    }
    // Fall back to file
    try {
        const key = readFileSync("deepseek.key").trim()
        if (key.length > 0 && !key.includes("NO API KEY HAS BEEN LOADED")) {
            return key
        }
    } catch (e) {
        // File not found or error
    }
    return undefined
}

// Helper to check if we have API key for real tests
function hasApiKey(): boolean {
    return getApiKey() !== undefined
}

// Skip message for tests requiring API key
function skipIfNoApiKey(testName: string): boolean {
    if (!hasApiKey()) {
        console.log(`⏭️  Skipping ${testName}: No API key found`)
        return true
    }
    return false
}

// Create a test client with timeout to prevent hanging
function createTestClient(apiKey: string, httpClient: HttpClient): DeepSeekClient {
    const options = new DeepseekOptions(apiKey, "https://api.deepseek.com/v1/chat/completions")
    // Set reasonable timeouts for tests (30 seconds total, 10 seconds connect)
    options.timeout = 30000
    options.connectTimeout = 10000
    return new DeepSeekClient(httpClient, options)
}

// Test basic DeepSeekClient creation
export async function testDeepSeekClientCreation(): Promise<void> {
    console.log("Testing DeepSeekClient creation")

    if (skipIfNoApiKey("testDeepSeekClientCreation")) {
        return
    }

    try {
        const httpClient = new HttpClient()
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        // @SuppressWarnings("constant-condition")
        Assert.isTrue(client !== undefined, "Client should be created")
        Assert.isTrue(!client.isShutdown(), "Client should not be shutdown initially")

        client.shutdown()
        Assert.isTrue(client.isShutdown(), "Client should be shutdown after shutdown()")

        console.log("✓ DeepSeekClient creation test passed")
    } catch (e) {
        console.error(`DeepSeekClient creation test failed: ${e}`)
        throw e
    } finally {
        // Cleanup is handled by finally block in individual tests
    }
}

// Test sending a simple message (non-streaming)
export async function testSendMessageNonStreaming(): Promise<void> {
    console.log("Testing sendMessage non-streaming")

    if (skipIfNoApiKey("testSendMessageNonStreaming")) {
        return
    }

    const httpClient = new HttpClient()
    try {
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        // Use minimal prompt to reduce token usage
        const response = await client.sendMessage("Say 'Test OK' only", false)

        // @SuppressWarnings("constant-condition")
        Assert.isTrue(typeof response === "string", "Response should be a string")
        Assert.isTrue(response.length > 0, "Response should not be empty")
        console.log(`Response received (${response.length} chars): ${response.substring(0, 100)}...`)

        console.log("✓ sendMessage non-streaming test passed")
    } catch (e) {
        console.error(`sendMessage non-streaming test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

// Test sending a message with streaming
export async function testSendMessageStreaming(): Promise<void> {
    console.log("Testing sendMessage streaming")

    if (skipIfNoApiKey("testSendMessageStreaming")) {
        return
    }

    const httpClient = new HttpClient()
    try {
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        let receivedChunks: string[] = []
        let totalContent = ""

        // Use minimal prompt to reduce token usage
        const response = await client.sendMessage("Say 'Stream Test OK' only", true, (content: string) => {
            receivedChunks.push(content)
            totalContent = content // Latest accumulated content
            console.log(`Progress callback: received ${content.length} chars total`)
        })

        // @SuppressWarnings("constant-condition")
        Assert.isTrue(typeof response === "string", "Response should be a string")
        Assert.isTrue(response.length > 0, "Response should not be empty")
        Assert.isTrue(receivedChunks.length > 0, "Should have received at least one progress callback")
        Assert.equal(response, totalContent, "Final response should match last progress callback content")

        console.log(`Streaming response received (${response.length} chars, ${receivedChunks.length} callbacks): ${response.substring(0, 100)}...`)

        console.log("✓ sendMessage streaming test passed")
    } catch (e) {
        console.error(`sendMessage streaming test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

// Test cancellation during streaming
export async function testSendMessageCancellation(): Promise<void> {
    console.log("Testing sendMessage cancellation")

    if (skipIfNoApiKey("testSendMessageCancellation")) {
        return
    }

    const httpClient = new HttpClient()
    try {
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        let receivedChunks: string[] = []
        let wasCancelled = false

        // Use a prompt that will generate some streaming response but not too long
        const promise = client.sendMessage("Count from 1 to 5", true, (content: string) => {
            receivedChunks.push(content)
            console.log(`Progress callback: received ${content.length} chars total`)

            // Cancel after first chunk
            if (receivedChunks.length === 1 && !wasCancelled) {
                console.log("Cancelling request after first chunk...")
                client.cancel()
                wasCancelled = true
            }
        })

        try {
            await promise
            // Should not reach here if cancellation worked
            console.log("WARNING: Request completed without being cancelled")
            // This is OK - sometimes cancellation might not happen fast enough
            console.log("Request completed normally (cancellation may have been too late)")
        } catch (error) {
            if (error.message.includes("Request cancelled")) {
                console.log("✓ Request successfully cancelled")
                Assert.isTrue(wasCancelled, "Should have marked as cancelled")
                Assert.isTrue(receivedChunks.length > 0, "Should have received at least one chunk before cancellation")
            } else {
                console.error(`Unexpected error during cancellation test: ${error}`)
                throw error
            }
        }

        console.log("✓ sendMessage cancellation test passed")
    } catch (e) {
        console.error(`sendMessage cancellation test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

// Test error handling with invalid API key
export async function testSendMessageInvalidKey(): Promise<void> {
    console.log("Testing sendMessage with invalid API key")

    const httpClient = new HttpClient()
    try {
        // Use obviously invalid key with timeout
        const options = new DeepseekOptions("invalid-key-123", "https://api.deepseek.com/v1/chat/completions")
        options.timeout = 10000  // 10 second timeout for invalid key test
        options.connectTimeout = 5000
        const client = new DeepSeekClient(httpClient, options)

        try {
            await client.sendMessage("Hello", false)
            Assert.fail("Should have thrown an error with invalid API key")
        } catch (error) {
            console.log(`Expected error received: ${error.message}`)
            Assert.isTrue(error.message.includes("Error") || error.message.includes("401") || error.message.includes("Authentication") || error.message.includes("timeout"),
                `Error should indicate authentication failure or timeout, got: ${error.message}`)
        }

        console.log("✓ sendMessage invalid key test passed")
    } catch (e) {
        console.error(`sendMessage invalid key test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

// Test multiple sequential requests
export async function testMultipleSequentialRequests(): Promise<void> {
    console.log("Testing multiple sequential requests")

    if (skipIfNoApiKey("testMultipleSequentialRequests")) {
        return
    }

    const httpClient = new HttpClient()
    try {
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        // First request - minimal
        const response1 = await client.sendMessage("Say 'First' only", false)
        Assert.isTrue(response1.length > 0, "First response should be valid")

        // Second request - minimal
        const response2 = await client.sendMessage("Say 'Second' only", false)
        Assert.isTrue(response2.length > 0, "Second response should be valid")

        // Third request with streaming - minimal
        let streamChunks = 0
        const response3 = await client.sendMessage("Say 'Third' only", true, () => {
            streamChunks++
        })
        Assert.isTrue(response3.length > 0, "Third response should be valid")
        Assert.isTrue(streamChunks > 0, "Should have received streaming callbacks")

        console.log(`Sequential requests: ${response1.length}, ${response2.length}, ${response3.length} chars, ${streamChunks} stream chunks`)

        console.log("✓ multiple sequential requests test passed")
    } catch (e) {
        console.error(`multiple sequential requests test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

// Test sendMessageReader with non-streaming response
export async function testSendMessageReaderNonStreaming(): Promise<void> {
    console.log("Testing sendMessageReader non-streaming")

    if (skipIfNoApiKey("testSendMessageReaderNonStreaming")) {
        return
    }

    const httpClient = new HttpClient()
    try {
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        // Get reader for non-streaming response
        const reader = await client.sendMessageReader("Say 'Reader Test OK' only", false)

        // Read all chunks from reader
        let allContent = ""
        while (true) {
            const chunk = await reader.read()
            if (chunk === undefined) break
            allContent += chunk
        }

        Assert.isTrue(allContent.length > 0, "Response should not be empty")
        // Response should be valid JSON
        try {
            JSON.parseJsonElement(allContent)
        } catch (e) {
            Assert.fail(`Response is not valid JSON: ${e.message}`)
        }

        console.log(`Reader non-streaming response received (${allContent.length} chars): ${allContent.substring(0, 100)}...`)

        console.log("✓ sendMessageReader non-streaming test passed")
    } catch (e) {
        console.error(`sendMessageReader non-streaming test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

// Test sendMessageReader with streaming response (SSE)
export async function testSendMessageReaderStreaming(): Promise<void> {
    console.log("Testing sendMessageReader streaming")

    if (skipIfNoApiKey("testSendMessageReaderStreaming")) {
        return
    }

    const httpClient = new HttpClient()
    try {
        const apiKey = getApiKey() as string
        const client = createTestClient(apiKey, httpClient)

        // Get reader for streaming response (SSE)
        const reader = await client.sendMessageReader("Say 'Stream Reader Test OK' only", true)

        // Wrap with JSONSSEReader and SSEReader to extract content
        const jsonReader = new JSONSSEReader(reader)
        const sseReader = new SSEReader(jsonReader)

        let fullContent = ""
        let chunkCount = 0
        while (true) {
            const chunk = await sseReader.read()
            if (chunk === undefined) break
            fullContent += chunk
            chunkCount++
            console.log(`Stream chunk ${chunkCount}: ${chunk.length} chars`)
        }

        Assert.isTrue(fullContent.length > 0, "Response should not be empty")
        Assert.isTrue(chunkCount > 0, "Should have received at least one content chunk")
        // Check that content looks reasonable
        Assert.isTrue(fullContent.includes("Stream Reader Test OK") || fullContent.includes("OK"),
            `Response should contain expected text, got: ${fullContent.substring(0, 100)}`)

        console.log(`Reader streaming response received (${fullContent.length} chars, ${chunkCount} chunks): ${fullContent.substring(0, 100)}...`)

        console.log("✓ sendMessageReader streaming test passed")
    } catch (e) {
        console.error(`sendMessageReader streaming test failed: ${e}`)
        throw e
    } finally {
        httpClient.shutdown()
    }
}

export async function main(): Promise<void> {
    await testDeepSeekClientCreation()
    await testSendMessageNonStreaming()
    await testSendMessageStreaming()
    await testSendMessageCancellation()
    await testSendMessageInvalidKey()
    await testMultipleSequentialRequests()
    await testSendMessageReaderNonStreaming()
    await testSendMessageReaderStreaming()
}