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
import { HttpClient, WebSocketStream } from "arktsx.http-client"
import { StringReader, StringWriter } from "arktsx.io"
import { Libc } from "arktsx.libc"

// Unified WebSocket test server (npm run ws:server) — this suite uses the /echo endpoint.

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

export async function testWebSocketHandshakeRace(): Promise<void> {
    await Async.suite("WebSocket Handshake Race Tests", async () => {

        await Async.test("handshake should not timeout when server response arrives early", async (): Promise<void> => {
            // Before the fix, readUntilDelimiter had a circular buffer read bug:
            //   1. onSocketReadable buffered the server's 101 response into socketBuffer
            //   2. rawRead(socketBuffer, writePos) copied data within the same buffer
            //   3. readUntilDelimiter added n back to socketDataLength, undoing rawRead's decrement
            //   4. Same data re-read forever → "too many iterations" timeout
            //
            // The fix checks for delimiter in already-buffered data before calling rawRead,
            // and uses a separate handshakeBuf to avoid circular reads.
            //
            // This test verifies the handshake completes without readUntilDelimiter timeout.
            // A fast server response (localhost, same machine) maximizes the chance that
            // onSocketReadable buffers data before readUntilDelimiter starts polling.
            const client = new HttpClient()
            let skipped = false
            try {
                const ws = await client.WebSocket("ws://localhost:8080/echo")
                Assert.isDefined(ws, "WebSocketStream should be created — handshake did not timeout")

                // Echo server sends welcome
                const welcome = await receiveString(ws)
                Assert.isTrue(welcome.includes("Welcome"), `Should receive welcome, got: ${welcome}`)

                // Echo a message to verify the full stack works
                const testMsg = "handshake-race-test"
                await sendString(ws, testMsg)
                const echo = await receiveString(ws)
                Assert.isTrue(echo === testMsg, `Echo should match, got: ${echo}`)

                await ws.close()
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("Connection failed") || msg.includes("7")) {
                    console.log("Echo server not running on port 8080, skipping")
                    skipped = true
                } else if (msg.includes("readUntilDelimiter")) {
                    Assert.fail(`readUntilDelimiter should not timeout: ${msg}`)
                } else {
                    throw error
                }
            } finally {
                client.shutdown()
            }
            if (skipped) {
                console.log("Test skipped — server not available")
            }
        })

        await Async.test("handshake should not timeout on repeated connections", async (): Promise<void> => {
            // Before the fix, each new connection could trigger the same circular-read bug.
            // Test that multiple sequential handshakes all complete without timeout.
            const client = new HttpClient()
            let skipped = false
            try {
                for (let i = 0; i < 5; i++) {
                    const ws = await client.WebSocket("ws://localhost:8080/echo")
                    Assert.isDefined(ws, `Connection ${i + 1}: WebSocketStream should be created`)

                    const welcome = await receiveString(ws)
                    Assert.isTrue(welcome.includes("Welcome"), `Connection ${i + 1}: should receive welcome`)

                    const msg = `test-${i}`
                    await sendString(ws, msg)
                    const echo = await receiveString(ws)
                    Assert.isTrue(echo === msg, `Connection ${i + 1}: echo should match`)

                    await ws.close()
                    console.log(`Connection ${i + 1}/5: OK`)
                }
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("Connection failed") || msg.includes("7")) {
                    console.log("Echo server not running on port 8080, skipping")
                    skipped = true
                } else if (msg.includes("readUntilDelimiter")) {
                    Assert.fail(`readUntilDelimiter should not timeout: ${msg}`)
                } else {
                    throw error
                }
            } finally {
                client.shutdown()
            }
            if (skipped) {
                console.log("Test skipped — server not available")
            }
        })

    })
}
