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
import { Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import { StringWriter, StringReader, DirectBuffer } from "arktsx.io"
import { HttpClient, WebSocketStream } from "arktsx.http-client"

// Helper functions to send/receive strings using WebSocketStream (ByteStream)
async function sendString(ws: WebSocketStream, data: string): Promise<void> {
    const writer = new StringWriter(ws)
    await writer.write(data)
    writer.close()
}

async function receiveString(ws: WebSocketStream): Promise<string> {
    const reader = new StringReader(ws)
    const result = await reader.read()
    reader.close()
    if (result === undefined) {
        throw new Error("EOF")
    }
    return result
}


// Helper to read data in small chunks using ByteStream.read directly
async function readInChunks(ws: WebSocketStream, totalExpectedBytes: int, chunkSize: int): Promise<string> {
    const buffer = new DirectBuffer(chunkSize)
    let result = ''
    let bytesReadTotal = 0

    while (bytesReadTotal < totalExpectedBytes) {
        const remaining = totalExpectedBytes - bytesReadTotal
        const readSize = Math.min(chunkSize, remaining).toInt()

        // Read chunk into buffer
        const bytesRead = await ws.read(buffer, 0)
        if (bytesRead < 0) {
            throw new Error("Read error")
        }
        if (bytesRead === 0) {
            // Should not happen for expected data
            break
        }

        // Convert buffer bytes to string
        const usedBytes = new OutI32()
        const chunkText = buffer.decodeToString(0, bytesRead, usedBytes)
        result += chunkText
        bytesReadTotal += bytesRead

    }

    buffer.close()
    return result
}

// Helper to compute UTF-8 byte length of a string
function utf8ByteLength(str: string): int {
    // Allocate temporary buffer large enough (max 4 bytes per char)
    const maxBytes = str.length * 4
    const buffer = new DirectBuffer(maxBytes)
    const bytesWritten = Libc.stringToData(str, buffer.address(), 0, str.length)
    buffer.close()
    return bytesWritten
}

// Note: This test requires the unified WebSocket test server at ws://localhost:8080/echo
// Start it with: npm run ws:server  (requires Node.js and ws package)

export async function testWebSocket(): Promise<void> {
    await Async.suite("WebSocket Tests", async () => {
        await Async.test("WebSocketStream should connect to local server", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
            try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    // If no local WebSocket server is running, skip the test
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")
                const isEchoServer = url.includes('echo.websocket.org')
                if (isEchoServer) {
                    // Echo server sends a welcome message first
                    console.log("Connected to echo server, waiting for welcome message...")
                    const welcome = await receiveString(ws)
                    console.log(`Received welcome: ${welcome}`)
                    // @SuppressWarnings("constant-condition")
                    Assert.isTrue(typeof welcome === 'string', "Welcome message should be a string")
                    Assert.isTrue(welcome.includes("Request served by"), "Should receive echo server welcome")
                } else {
                    // Local server sends welcome message
                    console.log("Connected, waiting for welcome message...")
                    const welcome = await receiveString(ws)
                    console.log(`Received: ${welcome}`)
                    // @SuppressWarnings("constant-condition")
                    Assert.isTrue(typeof welcome === 'string', "Welcome message should be a string")
                    Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")
                }
                // Send a test message
                const testMessage = "Hello WebSocket"
                console.log(`Sending: ${testMessage}`)
                await sendString(ws, testMessage)
                // Receive echo
                const echo = await receiveString(ws)
                console.log(`Received echo: ${echo}`)
                // @SuppressWarnings("constant-condition")
                Assert.isTrue(typeof echo === 'string', "Echo should be a string")
                if (isEchoServer) {
                    // Echo server returns the same message
                    Assert.isTrue((echo) === testMessage, `Echo should be identical, got: ${echo}`)
                } else {
                    // Local server now echoes exact message (no prefix)
                    Assert.isTrue((echo) === testMessage, `Echo should be identical, got: ${echo}`)
                }
                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocketStream should fail to connect to invalid URL", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const ws = new WebSocketStream(client)
                Assert.isDefined(ws, "WebSocketStream should be created")
                console.log("Attempting connection to invalid URL...")
                try {
                    await ws.connect("ws://localhost:9999") // Assume no server on this port
                    Assert.isTrue(false, "Should have thrown error")
                } catch (error) {
                    // Expected to throw error
                    const errorMsg = error.message
                    console.log(`✓ WebSocket correctly threw error for invalid URL: ${errorMsg}`)
                    Assert.isTrue(
                        errorMsg.includes("Failed") ||
                        errorMsg.includes("failed") ||
                        errorMsg.includes("HTTP request failed") ||
                        errorMsg.includes("Connection timeout"),
                        `Error message should indicate failure, got: ${errorMsg}`)
                }
                // Ensure ws is closed if connect threw after partial setup
                try {
                    await ws.close()
                } catch (e) {
                    // ignore
                }
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket should handle large messages (50K text 5 times)", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                // @SuppressWarnings("constant-condition")
                Assert.isTrue(typeof welcome === 'string', "Welcome message should be a string")
                Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")

                // Generate 50000 bytes text
                let largeText = ''
                for (let j = 0; j < 50000; j++) {
                    largeText += 'x'
                }
                console.log(`Generated ${largeText.length} bytes text`)

                // Send and receive 5 times
                const largeTextBytes = utf8ByteLength(largeText)
                for (let i = 0; i < 5; i++) {
                    console.log(`Iteration ${i + 1}/5: sending 50K text...`)
                    await sendString(ws, largeText)
                    console.log(`Iteration ${i + 1}/5: waiting for echo...`)
                    // Use readInChunks for large messages
                    const echo = await readInChunks(ws, largeTextBytes, 4096)
                    console.log(`Iteration ${i + 1}/5: received echo (${echo.length} chars, ${largeTextBytes} bytes)`)
                    // @SuppressWarnings("constant-condition")
                    Assert.isTrue(typeof echo === 'string', "Echo should be a string")
                    Assert.isTrue(echo === largeText, `Echo should be identical on iteration ${i + 1}`)
                }

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket should handle very large messages (128K single send)", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                // @SuppressWarnings("constant-condition")
                Assert.isTrue(typeof welcome === 'string', "Welcome message should be a string")
                Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")

                // Generate 128KB (131072 bytes) text
                const targetBytes = 131072
                let largeText = ''
                // Start with pattern to verify integrity
                for (let j = 0; j < targetBytes; j++) {
                    // Use pattern based on position to detect corruption
                    largeText += String.fromCharCode((j % 26) + 97) // a-z repeating
                }
                console.log(`Generated ${largeText.length} chars text, target ${targetBytes} bytes`)

                // Send and receive once
                const largeTextBytes = utf8ByteLength(largeText)
                console.log(`Actual UTF-8 bytes: ${largeTextBytes}`)
                console.log(`Sending 128K text...`)
                await sendString(ws, largeText)
                console.log(`Waiting for echo...`)
                // Use readInChunks for large messages
                const echo = await readInChunks(ws, largeTextBytes, 65536) // 64KB chunks
                console.log(`Received echo (${echo.length} chars, ${largeTextBytes} bytes)`)
                // @SuppressWarnings("constant-condition")
                Assert.isTrue(typeof echo === 'string', "Echo should be a string")
                Assert.isTrue(echo === largeText, `Echo should be identical`)

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket should handle UTF-8 symbols and emojis", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                // @SuppressWarnings("constant-condition")
                Assert.isTrue(typeof welcome === 'string', "Welcome message should be a string")
                Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")

                // Test string with various Unicode characters
                const testStrings = [
                    "Hello, 世界! 🌍🌎🌏", // ASCII, Chinese, emojis
                    "Emojis: 😀😃😄😁😆😅😂🤣", // multiple emojis
                    "Mixed: AαΒβΓγΔδ€£¥", // Greek and currency symbols
                    "Edge: 𐐷𐐷𐐷", // supplemental plane characters (U+10437)
                    "Zero-width joiner: 👨‍👩‍👧‍👦", // family emoji with ZWJ
                    "Flag: 🇺🇸", // regional indicator symbols
                    "Long string with " + "x".repeat(50000) + " and 🎉 at the end" // large with emoji
                ]

                for (let i = 0; i < testStrings.length; i++) {
                    const testStr = testStrings[i]
                    const byteLength = utf8ByteLength(testStr)
                    console.log(`Test ${i + 1}/${testStrings.length}: sending ${testStr.length} chars (${byteLength} bytes)`)
                    await sendString(ws, testStr)
                    let echo: string
                    // For large messages, use readInChunks; for small ones, use receiveString
                    if (byteLength > 4096) {
                        echo = await readInChunks(ws, byteLength, 4096)
                    } else {
                        echo = await receiveString(ws)
                    }
                    console.log(`Test ${i + 1}: received echo (${echo.length} chars)`)
                    // @SuppressWarnings("constant-condition")
                    Assert.isTrue(typeof echo === 'string', "Echo should be a string")
                    Assert.isTrue(echo === testStr, `Echo should be identical for test ${i + 1}`)
                }

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket buffer should handle partial reads without data corruption", async () => {
            const client = new HttpClient()
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    // If no local WebSocket server is running, skip the test
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return undefined // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message (server sends "Welcome to the WebSocket server!")
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")

                // Send a moderately large message (5000 bytes) to ensure multiple reads
                const messageLength = 5000
                let testMessage = ''
                for (let i = 0; i < messageLength; i++) {
                    // Create predictable pattern: "0123456789" repeated
                    testMessage += (i % 10).toString()
                }
                console.log(`Sending ${messageLength} bytes message...`)
                await sendString(ws, testMessage)

                // Read back in small chunks (e.g., 137 bytes) to force partial reads and buffer management
                const chunkSize = 137 // Prime number to ensure uneven splits
                console.log(`Reading echo in chunks of ${chunkSize} bytes...`)
                const echo = await readInChunks(ws, utf8ByteLength(testMessage), chunkSize)

                console.log(`Received echo length: ${echo.length}`)
                Assert.isTrue(echo.length === messageLength, `Echo should be ${messageLength} bytes, got ${echo.length}`)
                Assert.isTrue(echo === testMessage, "Echo should match original message exactly")

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket buffer should handle many small sequential reads", async () => {
            const client = new HttpClient()
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return undefined // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")

                // Send multiple messages and read them back in varying chunk sizes
                const messages = [
                    "Short",
                    "A bit longer message with spaces",
                    "Message with special chars: !@#$%^&*()",
                    "Message with Unicode: 🌍🎉😀",
                    "x".repeat(1000) // 1000-character message
                ]

                for (let i = 0; i < messages.length; i++) {
                    const msg = messages[i]
                    console.log(`Test ${i + 1}/${messages.length}: sending ${msg.length} chars`)
                    await sendString(ws, msg)

                    // Read back in small, varying chunks to exercise buffer logic
                    const chunkSize = (i % 7 + 1) * 10 // Vary chunk size: 10, 20, ..., 70
                    const echo = await readInChunks(ws, utf8ByteLength(msg), chunkSize)

                    Assert.isTrue(echo.length === msg.length, `Echo length mismatch: expected ${msg.length}, got ${echo.length}`)
                    Assert.isTrue(echo === msg, `Echo content mismatch for message ${i + 1}`)
                    console.log(`  ✓ Message ${i + 1} echoed correctly`)
                }

                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket buffer should handle back-to-back reads with leftover data", async () => {
            const client = new HttpClient()
            try {
                const url = "ws://localhost:8080/echo"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error.message
                    console.log(`No local WebSocket server running: ${errorMsg}, test skipped`)
                    return undefined // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                Assert.isTrue(welcome.includes("Welcome"), "Should receive welcome message")

                // Send two messages without waiting for echo between them
                // This tests that buffer correctly handles leftover data between reads
                const msg1 = "FirstMessage"
                const msg2 = "SecondMessage"

                console.log(`Sending "${msg1}" immediately followed by "${msg2}"`)
                await sendString(ws, msg1)
                await sendString(ws, msg2)

                // Read first message
                const echo1 = await readInChunks(ws, utf8ByteLength(msg1), 5) // Very small chunks
                console.log(`Received first echo: "${echo1}"`)
                Assert.isTrue(echo1 === msg1, `First echo mismatch: expected "${msg1}", got "${echo1}"`)

                // Read second message
                const echo2 = await readInChunks(ws, utf8ByteLength(msg2), 5)
                console.log(`Received second echo: "${echo2}"`)
                Assert.isTrue(echo2 === msg2, `Second echo mismatch: expected "${msg2}", got "${echo2}"`)

                await ws.close()
                console.log("WebSocket connection closed")
            } finally {
                client.shutdown()
            }
        })

    })
}
