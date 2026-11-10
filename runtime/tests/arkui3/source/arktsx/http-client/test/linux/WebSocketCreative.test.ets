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

const CREATIVE_URL = "ws://localhost:8080/creative"

// Helper: connect to creative server, skip if not running
async function connectCreative(client: HttpClient): Promise<WebSocketStream | undefined> {
    try {
        const ws = await client.WebSocket(CREATIVE_URL)
        return ws
    } catch (error) {
        const errorMsg = error instanceof Error ? error.message : String(error)
        console.log(`No creative WebSocket server running at ${CREATIVE_URL}: ${errorMsg}, test skipped`)
        return undefined
    }
}

// Helper: send string via WebSocket
async function sendString(ws: WebSocketStream, data: string): Promise<void> {
    const writer = new StringWriter(ws)
    await writer.write(data)
    writer.close()
}

// Helper: receive string via WebSocket
async function receiveString(ws: WebSocketStream): Promise<string> {
    const reader = new StringReader(ws)
    const result = await reader.read()
    reader.close()
    if (result === undefined) {
        throw new Error("EOF")
    }
    return result
}

// Helper: read exact byte count in chunks
async function readExactBytes(ws: WebSocketStream, totalBytes: int, chunkSize: int): Promise<string> {
    const buffer = new DirectBuffer(chunkSize)
    let result = ''
    let bytesReadTotal = 0

    while (bytesReadTotal < totalBytes) {
        const bytesRead = await ws.read(buffer, 0)
        if (bytesRead <= 0) break
        const usedBytes = new OutI32()
        const chunkText = buffer.decodeToString(0, bytesRead, usedBytes)
        result += chunkText
        bytesReadTotal += bytesRead
    }

    buffer.close()
    return result
}

// Helper: consume welcome message
async function receiveWelcome(ws: WebSocketStream): Promise<string> {
    const welcome = await receiveString(ws)
    console.log(`  Welcome: ${welcome}`)
    Assert.isTrue(welcome.includes("creative"), `Should receive creative welcome, got: ${welcome}`)
    return welcome
}

export async function testWebSocketCreative(): Promise<void> {
    await Async.suite("WebSocket Creative Tests", async () => {

        // -------------------------------------------------------
        // Test 1: Pipelined burst — 100 messages sent before reading
        // -------------------------------------------------------
        await Async.test("Pipelined burst — 100 messages sent before reading any", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                const COUNT = 100
                // Send 100 messages as fast as possible
                for (let i = 0; i < COUNT; i++) {
                    await sendString(ws, `burst_${i}`)
                }
                console.log(`  Sent ${COUNT} messages, now reading echoes...`)

                // Read all 100 echoes back
                for (let i = 0; i < COUNT; i++) {
                    const echo = await receiveString(ws)
                    const expected = `burst_${i}`
                    Assert.isTrue(echo === expected,
                        `Message ${i} should be "${expected}", got "${echo}"`)
                }
                console.log(`  ✓ All ${COUNT} pipelined messages echoed correctly`)

                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 2: Buffer boundary — message exactly 65536 bytes
        // -------------------------------------------------------
        await Async.test("Buffer boundary — message exactly 65536 bytes (recvBuffer size)", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                // Request exactly 65536 bytes from the server
                const SIZE = 65536
                await sendString(ws, `BOUNDARY_TEST:${SIZE}`)

                // Generate expected pattern client-side
                const pattern = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
                let expected = ''
                for (let i = 0; i < SIZE; i++) {
                    expected += pattern[i % pattern.length]
                }

                // Read in chunks to exercise pendingBuffer
                const echo = await readExactBytes(ws, SIZE, 4096)
                console.log(`  Received ${echo.length} bytes (expected ${SIZE})`)

                // Verify length (the most critical check)
                Assert.isTrue(echo.length === SIZE,
                    `Length should be ${SIZE}, got ${echo.length}`)

                // Verify integrity — check first/last 100 chars and a few spots
                Assert.isTrue(echo.substring(0, 100) === expected.substring(0, 100),
                    "First 100 chars should match pattern")
                Assert.isTrue(echo.substring(SIZE - 100) === expected.substring(SIZE - 100),
                    "Last 100 chars should match pattern")
                // Check midpoint
                const mid = SIZE / 2
                Assert.isTrue(echo.substring(mid, mid + 50) === expected.substring(mid, mid + 50),
                    "Midpoint chars should match pattern")

                console.log(`  ✓ Boundary message integrity verified at start/mid/end`)

                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 3: Server-initiated close mid-stream
        // -------------------------------------------------------
        await Async.test("Server-initiated close mid-stream", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                // Tell server to close after 3 messages
                await sendString(ws, "CLOSE_AFTER:3")

                // First echo is the CLOSE_AFTER command itself
                const echo1 = await receiveString(ws)
                console.log(`  Echo 1: ${echo1}`)
                Assert.isTrue(echo1 === "CLOSE_AFTER:3", `First echo should match`)

                // Send 2 more messages to trigger the close
                await sendString(ws, "msg_two")
                const echo2 = await receiveString(ws)
                console.log(`  Echo 2: ${echo2}`)
                Assert.isTrue(echo2 === "msg_two", "Second echo should match")

                await sendString(ws, "msg_three")
                const echo3 = await receiveString(ws)
                console.log(`  Echo 3: ${echo3}`)
                Assert.isTrue(echo3 === "msg_three", "Third echo should match")

                // Next read should fail — server closed
                let gotCloseError = false
                try {
                    await sendString(ws, "msg_four")
                    const echo4 = await receiveString(ws)
                    // If we got here without error, the close frame arrived as a message
                    console.log(`  After close: got "${echo4}" instead of error`)
                } catch (e) {
                    gotCloseError = true
                    const msg = e instanceof Error ? e.message : String(e)
                    console.log(`  ✓ Got expected error after server close: ${msg}`)
                }
                Assert.isTrue(gotCloseError,
                    "Should get error when reading after server closed")

                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 4: Slow drip — data arrives byte by byte
        // -------------------------------------------------------
        await Async.test("Slow drip — data arrives byte by byte from server", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                const testPayload = "DripTestPayload_1234567890"
                await sendString(ws, `DRIP_TEST:${testPayload}`)

                // Read the drip-fed response — may come as individual chars or small chunks
                let received = ''
                let attempts = 0
                while (received.length < testPayload.length && attempts < 100) {
                    try {
                        const chunk = await receiveString(ws)
                        received += chunk
                    } catch (e) {
                        // Might get partial reads, that's OK
                        const msg = e instanceof Error ? e.message : String(e)
                        if (msg.includes("Close") || msg.includes("closed")) break
                    }
                    attempts++
                }

                console.log(`  Drip received: "${received}" (${received.length}/${testPayload.length} chars, ${attempts} reads)`)

                // The server sends each byte separately, but our StringReader
                // may coalesce. Verify we got all the data (content matches)
                Assert.isTrue(received === testPayload,
                    `Drip payload should be "${testPayload}", got "${received}"`)

                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 5: Interleaved send/receive — bidirectional streaming
        // -------------------------------------------------------
        await Async.test("Interleaved send/receive — bidirectional streaming", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                const ROUNDS = 10
                for (let i = 0; i < ROUNDS; i++) {
                    // Send a message
                    const payload = `bidi_${i}_${'x'.repeat(i * 10)}`
                    await sendString(ws, `BIDI_TEST:${payload}`)

                    // Server should respond with ACK — read it immediately
                    const ack = await receiveString(ws)
                    const expected = `ACK:${payload}`
                    Assert.isTrue(ack === expected,
                        `Round ${i}: ACK should be "${expected.substring(0, 40)}...", got "${ack.substring(0, 40)}..."`)
                    console.log(`  Round ${i}: got ACK (${ack.length} chars)`)
                }

                console.log(`  ✓ ${ROUNDS} bidirectional rounds completed`)
                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 6: Sequential connections on same HttpClient
        // -------------------------------------------------------
        await Async.test("Sequential connections on same HttpClient", async () => {
            const client = new HttpClient()
            try {
                for (let round = 0; round < 3; round++) {
                    console.log(`  Round ${round + 1}/3: connecting...`)
                    const ws = await connectCreative(client)
                    if (!ws) return

                    await receiveWelcome(ws)

                    const msg = `round_${round}_hello`
                    await sendString(ws, msg)
                    const echo = await receiveString(ws)
                    Assert.isTrue(echo === msg,
                        `Round ${round}: echo should be "${msg}", got "${echo}"`)

                    await ws.close()
                    console.log(`  Round ${round + 1}: ✓ closed cleanly`)
                }
                console.log(`  ✓ All 3 sequential connections succeeded`)
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 7: Zero-length write and connection survival
        // -------------------------------------------------------
        await Async.test("Zero-length write and connection survival", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                // Zero-length write: StringWriter with empty string → ws.write(count=0)
                // This is a no-op at the WebSocket level (no frame sent), which is correct.
                // Verify it returns without error and doesn't break the connection.
                const emptyBuffer = new DirectBuffer(16)
                const written = await ws.write(emptyBuffer, 0, 0)
                console.log(`  Zero-length write returned: ${written}`)
                Assert.isTrue(written === 0, "Zero-length write should return 0")
                emptyBuffer.close()

                // Now send a real message to prove the connection survived
                await sendString(ws, "survived_zero_write")
                const echo = await receiveString(ws)
                Assert.isTrue(echo === "survived_zero_write",
                    `Connection should survive zero-length write, got: "${echo}"`)
                console.log(`  ✓ Connection alive after zero-length write`)

                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 8: Checksum integrity — 200KB pseudo-random payload
        // -------------------------------------------------------
        await Async.test("Checksum integrity — 200KB pseudo-random payload", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                // Generate 200KB of pseudo-random ASCII text using LCG
                const SIZE = 200 * 1024
                let seed = 12345
                let payload = ''
                for (let i = 0; i < SIZE; i++) {
                    seed = (seed * 1103515245 + 12345) & 0x7fffffff
                    // Generate printable ASCII (32-126) to stay text-safe
                    payload += String.fromCharCode(32 + (seed % 95))
                }

                console.log(`  Sending ${SIZE} byte pseudo-random payload...`)
                await sendString(ws, payload)

                // Read echo in large chunks
                const echo = await readExactBytes(ws, SIZE, 32768)
                console.log(`  Received ${echo.length} bytes`)

                Assert.isTrue(echo.length === SIZE,
                    `Echo length should be ${SIZE}, got ${echo.length}`)

                // Compute rolling checksum (Fletcher-32) of both
                let sum1_sent = 0, sum2_sent = 0
                let sum1_recv = 0, sum2_recv = 0
                for (let i = 0; i < SIZE; i++) {
                    const s = payload.charCodeAt(i)
                    const r = echo.charCodeAt(i)
                    sum1_sent = (sum1_sent + s) % 65535
                    sum2_sent = (sum2_sent + sum1_sent) % 65535
                    sum1_recv = (sum1_recv + r) % 65535
                    sum2_recv = (sum2_recv + sum1_recv) % 65535
                }

                const checksumSent = (sum2_sent << 16) | sum1_sent
                const checksumRecv = (sum2_recv << 16) | sum1_recv

                console.log(`  Sent checksum: ${checksumSent}, Recv checksum: ${checksumRecv}`)
                Assert.isTrue(checksumSent === checksumRecv,
                    `Checksums should match: sent=${checksumSent}, recv=${checksumRecv}`)

                // Also check exact equality as ultimate proof
                Assert.isTrue(echo === payload,
                    "200KB pseudo-random payload should echo identically")

                console.log(`  ✓ 200KB integrity verified (checksum + exact match)`)
                await ws.close()
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 9: Rapid connect/close/connect — 5 rounds
        // -------------------------------------------------------
        await Async.test("Rapid connect/close/connect cycle — 5 rounds", async () => {
            const client = new HttpClient()
            try {
                const ROUNDS = 5
                for (let round = 0; round < ROUNDS; round++) {
                    const ws = await connectCreative(client)
                    if (!ws) return

                    await receiveWelcome(ws)

                    const msg = `rapid_${round}`
                    await sendString(ws, msg)
                    const echo = await receiveString(ws)
                    Assert.isTrue(echo === msg, `Round ${round}: echo mismatch`)

                    await ws.close()
                }
                console.log(`  ✓ ${ROUNDS} rapid connect/close cycles completed`)
            } finally {
                client.shutdown()
            }
        })

        // -------------------------------------------------------
        // Test 10: 1000 tiny single-byte frames
        // -------------------------------------------------------
        await Async.test("1000 tiny single-byte frames from server", async () => {
            const client = new HttpClient()
            try {
                const ws = await connectCreative(client)
                if (!ws) return
                await receiveWelcome(ws)

                // Trigger the server to send 1000 single-byte frames
                await sendString(ws, "TINY_FRAME_TEST")

                // Read all bytes — they come as 1000 separate WebSocket frames
                // We read them as raw bytes through the ByteStream
                const totalExpected = 1000
                const buffer = new DirectBuffer(4096)
                let received = new Uint8Array(totalExpected)
                let totalReceived = 0

                while (totalReceived < totalExpected) {
                    const n = await ws.read(buffer, 0)
                    if (n <= 0) break

                    // Copy bytes from buffer
                    for (let i = 0; i < n && totalReceived < totalExpected; i++) {
                        received[totalReceived] = buffer.readInt8(i)
                        totalReceived++
                    }
                }
                buffer.close()

                console.log(`  Received ${totalReceived} bytes from tiny frames`)

                // Verify the sequence: byte[i] should be i % 256
                let mismatches = 0
                for (let i = 0; i < totalExpected; i++) {
                    const expected = i % 256
                    if (received[i] !== expected) {
                        if (mismatches < 3) {
                            console.log(`  Mismatch at ${i}: expected ${expected}, got ${received[i]}`)
                        }
                        mismatches++
                    }
                }

                Assert.isTrue(mismatches === 0,
                    `Tiny frame sequence should be 0..255 cycling, got ${mismatches} mismatches`)

                // Read the sentinel "TINY_FRAME_DONE"
                const sentinel = await receiveString(ws)
                console.log(`  Sentinel: ${sentinel}`)
                Assert.isTrue(sentinel === "TINY_FRAME_DONE",
                    `Sentinel should be "TINY_FRAME_DONE", got "${sentinel}"`)

                console.log(`  ✓ 1000 tiny frames verified (0 mismatches)`)
                await ws.close()
            } finally {
                client.shutdown()
            }
        })

    })
}
