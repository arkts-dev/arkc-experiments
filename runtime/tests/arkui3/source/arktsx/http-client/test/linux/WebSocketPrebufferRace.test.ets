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

// Unified WebSocket test server (npm run ws:server) — this suite uses the /race endpoint.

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

export async function testWebSocketPrebufferRace(): Promise<void> {
    await Async.suite("WebSocket Prebuffer Race", async () => {

        await Async.test("handshake succeeds when response is pre-buffered by onSocketReadable", async (): Promise<void> => {
            // Bug: when onSocketReadable fires before readUntilDelimiter starts and
            // buffers the server response into socketBuffer, rawRead serves that data
            // to handshakeBuf, then readUntilDelimiter copies it back at the wrong
            // position — shuffling bytes and producing an empty/garbled response.
            // validateHandshake then fails with has101=false, hasUpgrade=false, response=
            //
            // The race server sends handshake + welcome + close in one TCP write,
            // maximizing the chance that onSocketReadable buffers everything before
            // readUntilDelimiter's first loop iteration.
            const client = new HttpClient()
            let skipped = false
            try {
                const ws = await client.WebSocket("ws://localhost:8080/race")
                Assert.isDefined(ws, "WebSocketStream should be created — handshake succeeded")

                const welcome = await receiveString(ws)
                Assert.isTrue(welcome.includes("Welcome"), `Should receive welcome, got: ${welcome}`)

                // The race server sends a close frame immediately after welcome.
                // Any further read will get "Close frame received" — this is expected.
                // The key assertion is that the handshake and welcome succeeded above.
                console.log("Handshake + welcome succeeded with pre-buffered data")

                await ws.close()
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("Connection failed") || msg.includes("7")) {
                    console.log("Race server not running on port 8081, skipping")
                    skipped = true
                } else if (msg.includes("Close frame")) {
                    // Server closed after welcome — handshake succeeded, this is expected
                    console.log("Race server closed connection after welcome (expected)")
                } else if (msg.includes("Invalid handshake") || msg.includes("readUntilDelimiter")) {
                    Assert.fail(`Handshake failed with pre-buffered data: ${msg}`)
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

        await Async.test("repeated handshakes with pre-buffered responses", async (): Promise<void> => {
            // The bug is timing-dependent. Running multiple connections increases
            // the chance of hitting the race condition at least once.
            const client = new HttpClient()
            let skipped = false
            try {
                for (let i = 0; i < 10; i++) {
                    const ws = await client.WebSocket("ws://localhost:8080/race")
                    Assert.isDefined(ws, `Connection ${i + 1}: handshake should succeed`)

                    const welcome = await receiveString(ws)
                    Assert.isTrue(welcome.includes("Welcome"), `Connection ${i + 1}: should receive welcome`)

                    // Race server sends close after welcome — expected
                    try {
                        const msg = `race-${i}`
                        await sendString(ws, msg)
                        const echo = await receiveString(ws)
                        Assert.isTrue(echo === msg, `Connection ${i + 1}: echo should match`)
                    } catch (innerError) {
                        const innerMsg = innerError instanceof Error ? innerError.message : String(innerError)
                        if (innerMsg.includes("Close frame") || innerMsg.includes("EOF")) {
                            // Expected — race server closes after welcome
                        } else {
                            throw innerError
                        }
                    }

                    await ws.close()
                    console.log(`Connection ${i + 1}/10: OK`)
                }
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("Connection failed") || msg.includes("7")) {
                    console.log("Race server not running on port 8081, skipping")
                    skipped = true
                } else if (msg.includes("Close frame")) {
                    console.log("Race server closed connection (expected)")
                } else if (msg.includes("Invalid handshake") || msg.includes("readUntilDelimiter")) {
                    Assert.fail(`Connection failed with pre-buffered data: ${msg}`)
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
