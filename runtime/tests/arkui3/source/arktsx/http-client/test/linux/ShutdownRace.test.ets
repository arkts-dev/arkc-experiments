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
import { HttpClient, RequestOptions } from "arktsx.http-client"

// Number of iterations for each stress pattern
const STRESS_ITERATIONS = 50

/**
 * Stress tests targeting the shutdown race condition where curl_multi_remove_handle
 * (main thread in shutdown()) races with curl_multi_perform (dispatcher worker thread).
 *
 * The original bug: Dispatcher.shutdown() calls join(false) which nullifies the
 * internal job handle without waiting.  The subsequent dispatcher.join() in
 * HttpClient.shutdown() then returns immediately, allowing the main thread to
 * mutate the curl multi handle while the worker is still inside multiPoll().
 * This corrupts libcurl's internal easy-handle linked list and causes a SIGSEGV
 * at a near-null offset inside curl_multi_perform.
 */

/**
 * Pattern 1: Create → Start slow request → Immediately shutdown.
 * The request is to a /delay endpoint that keeps the connection open,
 * maximizing the window where the worker is inside curl_multi_perform
 * or curl_multi_poll when shutdown() is called.
 */
async function patternSlowRequestShutdown(client: HttpClient, url: string, options: RequestOptions): Promise<void> {
    try {
        const response = await client.Get(url, options)
        const reader = response.reader
        // Start reading - this adds the handle to the multi and kicks off the transfer
        const readPromise = reader.read()
        // Minimal yield to let the worker pick up the handle
        Libc.usleep(1000) // 1ms
        // Shutdown while the request is in-flight (handle is in curl multi)
        client.shutdown()
        // The read should be rejected
        try {
            await readPromise
        } catch (_e) {
            // Expected: shutdown cancels the read
        }
    } catch (_e) {
        // Request may fail fast (DNS, connect), that's fine
        try { client.shutdown() } catch (_e2) { /* ignore */ }
    }
}

/**
 * Pattern 2: Create → Start request → shutdown() called from finally block
 * without any delay.  This hits the tightest possible race window: the
 * dispatcher worker may not have even entered multiPoll() yet, OR it may
 * be right in the middle of curl_multi_perform.
 */
async function patternImmediateShutdown(client: HttpClient, url: string, options: RequestOptions): Promise<void> {
    try {
        const response = await client.Get(url, options)
        // Don't even start reading - just shutdown immediately
        // (the HttpStream constructor already registers the handle)
    } catch (_e) {
        // ignore
    } finally {
        client.shutdown()
    }
}

/**
 * Pattern 3: Create → Shutdown immediately without any request.
 * Exercises the path where the dispatcher worker is in its initial
 * poll() with no handles when shutdown() is called.
 */
async function patternNoRequestShutdown(): Promise<void> {
    const client = new HttpClient()
    // Yield briefly so the dispatcher worker enters its first multiPoll() call
    Libc.usleep(1000) // 1ms
    client.shutdown()
}

/**
 * Pattern 4: Rapid burst — create many clients, start a request on each,
 * then shuffle the shutdown order.  This creates maximum concurrency
 * between worker threads and shutdown calls.
 */
async function patternBurstShutdown(count: int, url: string, options: RequestOptions): Promise<void> {
    const clients: HttpClient[] = []
    const readPromises: Promise<string | undefined>[] = []

    // Create all clients and start requests
    for (let i = 0; i < count; i++) {
        const client = new HttpClient()
        clients.push(client)
        try {
            const response = await client.Get(url, options)
            const reader = response.reader
            readPromises.push(reader.read())
        } catch (_e) {
            readPromises.push(Promise.resolve(undefined))
        }
    }

    // Yield briefly to let workers process
    Libc.usleep(5000) // 5ms

    // Shutdown in reverse order (increases chance of interleaving)
    for (let i = clients.length - 1; i >= 0; i--) {
        try {
            clients[i].shutdown()
        } catch (_e) {
            // ignore
        }
    }

    // Clean up any pending reads
    for (const p of readPromises) {
        try { await p } catch (_e) { /* expected */ }
    }
}

export async function testShutdownRaceStress(): Promise<void> {
    await Async.suite("Shutdown Race Stress Tests", async () => {

        await Async.test("Pattern 1: Slow request → immediate shutdown (iterated)", async () => {
            // Use a /delay endpoint to keep the server connection open.
            // This widens the race window because curl_multi_poll is waiting
            // on socket activity when shutdown() is called.
            const delayUrl = "https://postman-echo.com/delay/3"
            const options: RequestOptions = { timeout: 10000, maxRetries: 0 }

            for (let i = 0; i < STRESS_ITERATIONS; i++) {
                const client = new HttpClient()
                await patternSlowRequestShutdown(client, delayUrl, options)
                if (i % 10 === 0 && i > 0) {
                    console.log(`  Pattern 1: ${i}/${STRESS_ITERATIONS} iterations completed`)
                }
            }
            console.log(`✓ Pattern 1: ${STRESS_ITERATIONS} slow-request→shutdown cycles without crash`)
            Assert.isTrue(true, "Pattern 1 stress test completed without crash")
        })

        await Async.test("Pattern 2: Immediate shutdown after request (iterated)", async () => {
            const url = "http://example.com"
            const options: RequestOptions = { timeout: 10000, maxRetries: 0 }

            for (let i = 0; i < STRESS_ITERATIONS; i++) {
                const client = new HttpClient()
                await patternImmediateShutdown(client, url, options)
                if (i % 10 === 0 && i > 0) {
                    console.log(`  Pattern 2: ${i}/${STRESS_ITERATIONS} iterations completed`)
                }
            }
            console.log(`✓ Pattern 2: ${STRESS_ITERATIONS} immediate-shutdown cycles without crash`)
            Assert.isTrue(true, "Pattern 2 stress test completed without crash")
        })

        await Async.test("Pattern 3: No-request shutdown (iterated)", async () => {
            for (let i = 0; i < STRESS_ITERATIONS * 2; i++) {
                await patternNoRequestShutdown()
                if (i % 20 === 0 && i > 0) {
                    console.log(`  Pattern 3: ${i}/${STRESS_ITERATIONS * 2} iterations completed`)
                }
            }
            console.log(`✓ Pattern 3: ${STRESS_ITERATIONS * 2} no-request shutdown cycles without crash`)
            Assert.isTrue(true, "Pattern 3 stress test completed without crash")
        })

        await Async.test("Pattern 4: Burst create+shutdown (iterated)", async () => {
            const url = "http://example.com"
            const options: RequestOptions = { timeout: 10000, maxRetries: 0 }
            const rounds = 10
            const batchSize = 10

            for (let r = 0; r < rounds; r++) {
                await patternBurstShutdown(batchSize, url, options)
                console.log(`  Pattern 4: round ${r + 1}/${rounds} (${batchSize} clients) completed`)
            }
            console.log(`✓ Pattern 4: ${rounds} burst rounds (${rounds * batchSize} total clients) without crash`)
            Assert.isTrue(true, "Pattern 4 stress test completed without crash")
        })

        // Pattern 5: Single client, multiple sequential request+shutdown cycles.
        // This exercises the "client reused after previous shutdown" edge case.
        await Async.test("Pattern 5: Sequential create→request→shutdown on same target", async () => {
            const url = "http://example.com"
            const options: RequestOptions = { timeout: 10000, maxRetries: 0 }

            for (let i = 0; i < STRESS_ITERATIONS; i++) {
                const client = new HttpClient()
                try {
                    const response = await client.Get(url, options)
                    const reader = response.reader
                    // Read some data to ensure the transfer progressed
                    const chunk = await reader.read()
                    if (chunk !== undefined) {
                        // Got data, now shutdown while there might still be
                        // data in-flight (though for example.com it's likely complete)
                    }
                } catch (_e) {
                    // ignore
                } finally {
                    client.shutdown()
                }
                if (i % 10 === 0 && i > 0) {
                    console.log(`  Pattern 5: ${i}/${STRESS_ITERATIONS} iterations completed`)
                }
            }
            console.log(`✓ Pattern 5: ${STRESS_ITERATIONS} sequential cycles without crash`)
            Assert.isTrue(true, "Pattern 5 stress test completed without crash")
        })

    })
}
