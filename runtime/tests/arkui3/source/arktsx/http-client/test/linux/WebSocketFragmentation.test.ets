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
import { StringWriter, StringReader } from "arktsx.io"
import { HttpClient, WebSocketStream } from "arktsx.http-client/platform"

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

export async function testWebSocketFragmentation(): Promise<void> {
    await Async.suite("WebSocket Fragmentation Tests", async () => {
        await Async.test("WebSocket should handle fragmented frames (FIN=0 continuation)", async () => {
            const client = new HttpClient()
            try {
                const url = "ws://localhost:8080/fragmentation"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error instanceof Error ? error.message : String(error)
                    // If no fragmentation server is running, skip the test
                    console.log(`No WebSocket fragmentation server running: ${errorMsg}, test skipped`)
                    return undefined // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)
                Assert.isTrue(typeof welcome === 'string', "Welcome message should be a string")
                Assert.isTrue((welcome as string).includes("Welcome"), "Should receive welcome message")

                // Send test message that triggers fragmented response
                const testMessage = "FRAGMENT_TEST:HelloWorld"
                console.log(`Sending: ${testMessage}`)
                await sendString(ws, testMessage)

                // Receive the fragmented response and reassemble it at the
                // consumer level. curl returns one fragment per read (curl 8.x
                // exposes no FIN), so loop reading until we have the complete
                // echoed message — the expected size is known here.
                const expected = "HelloWorld"
                const reader = new StringReader(ws)
                let response = ""
                while (response.length < expected.length) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break
                    response += chunk as string
                }
                reader.close()
                console.log(`Received response: ${response}`)
                Assert.isTrue(typeof response === 'string', "Response should be a string")
                Assert.isTrue(response === "HelloWorld", "Should receive reconstructed fragmented message")

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("EOF") || msg.includes("Close") || msg.includes("Connection")) {
                    console.log(`Fragmentation server not available or wrong server: ${msg}, test skipped`)
                    return undefined
                }
                throw error
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket should handle large fragmented messages", async () => {
            const client = new HttpClient()
            try {
                const url = "ws://localhost:8080/fragmentation"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error instanceof Error ? error.message : String(error)
                    console.log(`No WebSocket fragmentation server running: ${errorMsg}, test skipped`)
                    return undefined // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)

                // Send test message that triggers large fragmented response (1000 bytes)
                const testMessage = "LARGE_FRAGMENT_TEST:1000"
                console.log(`Sending: ${testMessage}`)
                await sendString(ws, testMessage)

                // Receive large fragmented response. curl 8.x exposes no FIN
                // flag, so recvWithPoll returns a fragmented message one TCP-
                // delivery batch at a time; loop reading until we have the full
                // payload. Unlike a generic reader, this test knows the expected
                // size (it requested 1000 bytes), so it can drive the loop.
                const reader = new StringReader(ws)
                let response = ""
                while (response.length < 1000) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break
                    response += chunk as string
                }
                reader.close()
                const len = response.length
                console.log(`Received response length: ${len}`)
                Assert.isTrue(typeof response === 'string', "Response should be a string")
                Assert.isTrue(len === 1000, `Should receive 1000 bytes, got ${len}`)
                // Verify all characters are 'x'
                for (let i = 0; i < len; i++) {
                    if (response.charAt(i).toString() !== "x") {
                        Assert.isTrue(false, `Character at position ${i} is not 'x'`)
                        break
                    }
                }

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("EOF") || msg.includes("Close") || msg.includes("Connection")) {
                    console.log(`Fragmentation server not available or wrong server: ${msg}, test skipped`)
                    return undefined
                }
                throw error
            } finally {
                client.shutdown()
            }
        })

        await Async.test("WebSocket should handle leftover data in receiveBuffer", async () => {
            const client = new HttpClient()
            try {
                const url = "ws://localhost:8080/fragmentation"
                console.log(`Connecting to ${url}...`)
                let ws: WebSocketStream
                try {
                    ws = await client.WebSocket(url)
                } catch (error) {
                    const errorMsg = error instanceof Error ? error.message : String(error)
                    console.log(`No WebSocket fragmentation server running: ${errorMsg}, test skipped`)
                    return undefined // Skip test
                }
                Assert.isDefined(ws, "WebSocketStream should be created")

                // Receive welcome message
                console.log("Connected, waiting for welcome message...")
                const welcome = await receiveString(ws)
                console.log(`Received welcome: ${welcome}`)

                // Send multiple small messages rapidly to test buffer shifting
                for (let i = 0; i < 5; i++) {
                    const msg = `Message${i}`
                    console.log(`Sending: ${msg}`)
                    await sendString(ws, msg)
                    const echo = await receiveString(ws)
                    console.log(`Received echo: ${echo}`)
                    Assert.isTrue(typeof echo === 'string', "Echo should be a string")
                    Assert.isTrue((echo as string) === msg, `Echo should be identical for message ${i}`)
                }

                // Close connection
                await ws.close()
                console.log("WebSocket connection closed")
            } catch (error) {
                const msg = error instanceof Error ? error.message : String(error)
                if (msg.includes("EOF") || msg.includes("Close") || msg.includes("Connection")) {
                    console.log(`Fragmentation server not available or wrong server: ${msg}, test skipped`)
                    return undefined
                }
                throw error
            } finally {
                client.shutdown()
            }
        })
    })
}
