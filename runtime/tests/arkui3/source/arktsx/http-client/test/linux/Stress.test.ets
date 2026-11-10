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

// Number of concurrent connections to test
const CONCURRENT_CONNECTIONS = 100
// Timeout for each connection attempt (ms)
const CONNECTION_TIMEOUT = 5000
// Default retry count for test requests
const DEFAULT_RETRIES = 3

/**
 * Stress test for concurrent opening and immediate closing of HTTP connections.
 * This test aims to expose race conditions where connections are used after being closed.
 */
export async function testStressConcurrentOpenClose(): Promise<void> {
    await Async.suite("Stress Test: Concurrent Open/Close", async () => {
        await Async.test("Open HTTP connections and immediately close them", async () => {
            // Use example.com as a test target (external)
            const HTTP_URL = "http://huawei.com"
            const client = new HttpClient()
            const options: RequestOptions = { timeout: CONNECTION_TIMEOUT, maxRetries: DEFAULT_RETRIES }

            // Define helper function once to avoid duplicate catch parameter declarations
            const httpConnectAndClose = async (index: number): Promise<void> => {
                try {
                    const response = await client.Get(HTTP_URL, options)
                    const reader = response.reader
                    Libc.usleep(Math.floor(Math.random() * 100000).toInt())
                    reader.close()
                } catch (e) {
                    // Ignore errors - stress test
                    console.log(`HTTP connection ${index} failed: ${e.message}`)
                }
            }

            const promises: Promise<void>[] = []
            for (let i = 0; i < CONCURRENT_CONNECTIONS; i++) {
                promises.push(httpConnectAndClose(i))
            }

            await Promise.allSettled(promises)
            client.shutdown()
            client.dumpState()
            // Small delay to allow cleanup
            Libc.usleep(100000) // 100ms
            Assert.isTrue(true, "HTTP stress test completed without crash")
        })
    })
}
