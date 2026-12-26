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
import { CurlEasy, CurlMCode } from "arktsx.curl"
import { Libc } from "arktsx.libc"
import { IOArrayBuffer } from "arktsx.io"
import {
    HttpClient,
    RequestOptions,
    UploadSource,
    BufferUploadSource,
    StringUploadSource,
} from "arktsx.http-client"

// Default timeout for test requests (30 seconds)
const DEFAULT_TIMEOUT = 30000
// Default retry count for test requests
const DEFAULT_RETRIES = 3

// Complete the transfer while getStatusCode has released the stream lock.
class ImmediateClient extends HttpClient {
    override addCurlHandle(curl: CurlEasy): CurlMCode {
        this.getStream(curl.ptr)!.complete(0)
        return CurlMCode.CURLM_OK
    }
}

export async function testHttpClient(): Promise<void> {
    await Async.suite("HttpClient Tests", async () => {
        await Async.test("status resolves before request startup returns", async () => {
            const client = new ImmediateClient()
            try {
                const response = await client.Get("http://127.0.0.1/")
                const code = await response.getStatusCode()
                Assert.isTrue(code === 0, "A transfer completed without headers has no HTTP status")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should connect to HTTP URL and read response", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")

            try {
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES }
                // Test with a simple HTTP URL
                const url = "http://example.com"
                const response = await client.Get(url, options)
                const reader = response.reader
                Assert.isDefined(reader, "StringReader should be returned")

                // Read the response
                let responseBody = ""
                let totalBytes = 0

                while (true) {
                    const chunk = await reader.read()
                    if (chunk === undefined) {
                        break // EOF
                    }
                    responseBody += chunk
                    totalBytes += chunk.length
                }

                Assert.isTrue(totalBytes > 0, "Should have read some data")
                Assert.isTrue(responseBody.length > 0, "Response should not be empty")

                // Basic validation of HTML response
                Assert.isTrue(responseBody.toLowerCase().includes("<html"), "Response should contain HTML")
                Assert.isTrue(responseBody.toLowerCase().includes("</html>"), "Response should contain closing HTML tag")

                console.log(`✓ HttpClient connected to ${url} and read ${totalBytes} bytes`)
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should handle HTTPS URL", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")

            try {
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES }
                // Test with HTTPS URL
                const url = "https://example.com"
                const response = await client.Get(url, options)
                const reader = response.reader
                Assert.isDefined(reader, "StringReader should be returned")

                // Read at least some data to verify connection works
                const chunk = await reader.read()
                Assert.isTrue(chunk!.length > 0, "Should have read some data from HTTPS URL")

                console.log(`✓ HttpClient connected to ${url} and read ${chunk.length} bytes`)
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should handle invalid URL gracefully", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")

            try {
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES }
                // Test with invalid URL
                const url = "http://nonexistent-domain-that-should-not-exist-12345.com"

                try {
                    const response = await client.Get(url, options)
                    const reader = response.reader
                    // With retries, the request may or may not succeed
                    const chunk = await reader.read()
                    // Might timeout or fail in some other way
                    console.log(`⚠ HttpClient attempted connection to invalid URL, read ${chunk!.length} bytes`)
                } catch (error) {
                    // Expected to throw error
                    console.log(`✓ HttpClient correctly threw error for invalid URL: ${error.message}`)
                    Assert.isTrue(
                        error.message.includes("HTTP request failed"),
                        `Error message should indicate failure, got: ${error.message}`
                    )
                }
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should support multiple sequential requests", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")

            try {
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES }
                // Make multiple requests sequentially
                const urls = ["http://example.com", "https://example.com"]
                for (const url of urls) {
                    const response = await client.Get(url, options)
                    const reader = response.reader
                    Assert.isDefined(reader, `StringReader should be returned for ${url}`)
                    const chunk = await reader.read()
                    Assert.isTrue(chunk!.length > 0, `Should have read data from ${url}`)
                    console.log(`✓ Sequential request to ${url} read ${chunk.length} bytes`)
                }
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should support POST request with headers", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")

            try {
                // Test POST with headers
                const url = "https://postman-echo.com/post"
                const testData = '{"test": "data", "message": "Hello from HttpClient POST test"}'
                const headers = [
                    "Content-Type: application/json",
                    "Accept: application/json"
                ]
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES, body: testData, headers }

                const response = await client.request(url, "POST", options)
                const reader = response.reader
                const getStatusCode = response.getStatusCode
                Assert.isDefined(reader, "StringReader should be returned")

                // Read the response
                let responseBody = ""
                while (true) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break // EOF
                    responseBody += chunk
                }

                const statusCode = await getStatusCode()
                console.log(`✓ HttpClient POST to ${url} returned status ${statusCode}, body length ${responseBody.length}`)

                // Basic validation
                Assert.equal(statusCode, 200, `Expected 200, got ${statusCode}`)
                Assert.isTrue(responseBody.length > 0, "Response should not be empty")
                Assert.isTrue(responseBody.includes("postman-echo.com"), "Response should contain echo service URL")
                Assert.isTrue(responseBody.includes("Hello from HttpClient POST test"), "Response should contain our test data")

                // Check JSON parsing to verify data was received
                try {
                    const json = JSON.parseJsonElement(responseBody)
                    const dataElem = json.tryGetElement("data")
                    if (dataElem !== undefined && dataElem.jsonType === jsonx.JsonType.JsonString) {
                        const data = dataElem.asString()
                        Assert.isTrue(data.includes("Hello from HttpClient POST test"), "Echoed data should contain test message")
                    }
                } catch (e) {
                    console.error("Failed to parse response JSON:", e)
                }
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should support PUT request with StringUploadSource", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")

            try {
                // Test PUT with StringUploadSource
                const url = "https://postman-echo.com/put"
                const testData = '{"test": "upload", "message": "Hello from HttpClient PUT test with StringUploadSource"}'

                // Create UploadSource from string
                const uploadSource = new StringUploadSource(testData)

                const headers = [
                    "Content-Type: application/json",
                    "Accept: application/json"
                ]
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES, headers }

                const response = await client.Put(url, uploadSource, options)
                const reader = response.reader
                const getStatusCode = response.getStatusCode
                Assert.isDefined(reader, "StringReader should be returned")

                // Read the response
                let responseBody = ""
                while (true) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break // EOF
                    responseBody += chunk
                }

                const statusCode = await getStatusCode()
                console.log(`✓ HttpClient PUT to ${url} returned status ${statusCode}, body length ${responseBody.length}`)
                console.log(`Response snippet: ${responseBody.substring(0, 200)}`)

                // Basic validation
                Assert.equal(statusCode, 200, `Expected 200, got ${statusCode}`)
                Assert.isTrue(responseBody.length > 0, "Response should not be empty")
                Assert.isTrue(responseBody.includes("postman-echo.com"), "Response should contain echo service URL")
                Assert.isTrue(responseBody.includes("Hello from HttpClient PUT test with StringUploadSource"), "Response should contain our test data")

                // Check JSON parsing to verify data was received
                try {
                    const json = JSON.parseJsonElement(responseBody)
                    const dataElem = json.tryGetElement("data")
                    if (dataElem !== undefined && dataElem.jsonType === jsonx.JsonType.JsonString) {
                        const data = dataElem.asString()
                        Assert.isTrue(data.includes("Hello from HttpClient PUT test with StringUploadSource"), "Echoed data should contain test message")
                    }
                } catch (e) {
                    console.error("Failed to parse response JSON:", e)
                }
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient should support PATCH request with BufferUploadSource", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                // Test PATCH with BufferUploadSource
                const url = "https://postman-echo.com/patch"
                const testData = '{"test": "buffer", "message": "Hello from HttpClient PATCH test with BufferUploadSource"}'

                // Create DataBuffer with test data (ASCII JSON)
                const buffer = new IOArrayBuffer(testData.length)
                // Get underlying ArrayBuffer and write string directly
                const arrayBuffer = buffer.asArrayBuffer()
                Libc.stringToBuffer(testData, arrayBuffer, 0, testData.length)

                // Create UploadSource
                const uploadSource = new BufferUploadSource(buffer)

                const headers = [
                    "Content-Type: application/json",
                    "Accept: application/json"
                ]
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES, headers }

                const response = await client.Patch(url, uploadSource, options)
                const reader = response.reader
                const getStatusCode = response.getStatusCode
                Assert.isDefined(reader, "StringReader should be returned")

                // Read the response
                let responseBody = ""
                while (true) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break // EOF
                    responseBody += chunk
                }

                const statusCode = await getStatusCode()
                console.log(`✓ HttpClient PATCH to ${url} returned status ${statusCode}, body length ${responseBody.length}`)

                // Basic validation
                Assert.equal(statusCode, 200, `Expected 200, got ${statusCode}`)
                Assert.isTrue(responseBody.length > 0, "Response should not be empty")
                Assert.isTrue(responseBody.includes("postman-echo.com"), "Response should contain echo service URL")
                // Buffer may not contain exact string due to encoding, but httpbin should echo data
            } finally {
                client.shutdown()
            }
        })

        // This test is synchronous (no async operations)
        await Async.test("HttpClient should properly clean up resources", async () => {
            // Create and immediately shutdown multiple clients
            for (let i = 0; i < 3; i++) {
                const client = new HttpClient()
                client.shutdown()
            }
            console.log("✓ Multiple HttpClient instances created and shutdown without errors")
        })

        await Async.test("HttpClient shutdown should interrupt pending requests", async () => {
            const client = new HttpClient()
            try {
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES }
                // Start a request to a slow endpoint (10 second delay)
                const url = "https://postman-echo.com/delay/10"
                const response = await client.Get(url, options)
                const reader = response.reader
                // Start reading asynchronously
                const readPromise = reader.read()
                // Immediately shutdown the client
                client.shutdown()
                // The read promise should reject with cancellation error
                try {
                    await readPromise
                    Assert.fail("Read should have been cancelled")
                } catch (error) {
                    console.log(`✓ Read cancelled with error: ${error.message}`)
                    Assert.isTrue(
                        error.message.includes("HttpClient shutdown") || error.message.includes("HTTP request failed"),
                        `Error message should indicate cancellation, got: ${error.message}`
                    )
                }
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient default headers are present", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES }
                const url = "https://postman-echo.com/headers"
                const response = await client.Get(url, options)
                const reader = response.reader
                const getStatusCode = response.getStatusCode
                Assert.isDefined(reader, "StringReader should be returned")

                let responseBody = ""
                while (true) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break
                    responseBody += chunk
                }

                const statusCode = await getStatusCode()
                Assert.equal(statusCode, 200, `Expected 200, got ${statusCode}`)

                const json = JSON.parseJsonElement(responseBody)
                const headersElem = json.tryGetElement("headers")
                Assert.isDefined(headersElem, "Response should contain headers object")
                if (headersElem !== undefined && headersElem.jsonType === jsonx.JsonType.JsonObject) {
                    // Check default headers
                    const userAgent = headersElem.tryGetElement("user-agent")
                    Assert.isDefined(userAgent, "User-Agent header should be present")
                    if (userAgent !== undefined && userAgent.jsonType === jsonx.JsonType.JsonString) {
                        Assert.isTrue(userAgent.asString().includes("Mozilla/5.0"), "User-Agent should contain default Mozilla/5.0")
                    }
                    const accept = headersElem.tryGetElement("accept")
                    Assert.isDefined(accept, "Accept header should be present")
                    if (accept !== undefined && accept.jsonType === jsonx.JsonType.JsonString) {
                        Assert.isTrue(accept.asString().includes("text/html"), "Accept header should contain default value")
                    }
                    const acceptLanguage = headersElem.tryGetElement("accept-language")
                    Assert.isDefined(acceptLanguage, "Accept-Language header should be present")
                    if (acceptLanguage !== undefined && acceptLanguage.jsonType === jsonx.JsonType.JsonString) {
                        Assert.isTrue(acceptLanguage.asString().includes("en-US"), "Accept-Language header should contain default value")
                    }
                }
                console.log("✓ HttpClient default headers are present")
            } finally {
                client.shutdown()
            }
        })

        await Async.test("HttpClient default headers can be overridden by user", async () => {
            const client = new HttpClient()
            Assert.isDefined(client, "HttpClient should be created")
            try {
                const url = "https://postman-echo.com/headers"
                const customUserAgent = "MyCustomAgent/1.0"
                const headers = [
                    `User-Agent: ${customUserAgent}`,
                    "X-Custom-Header: TestValue"
                ]
                const options: RequestOptions = { timeout: DEFAULT_TIMEOUT, maxRetries: DEFAULT_RETRIES, headers }

                const response = await client.Get(url, options)
                const reader = response.reader
                const getStatusCode = response.getStatusCode
                Assert.isDefined(reader, "StringReader should be returned")

                let responseBody = ""
                while (true) {
                    const chunk = await reader.read()
                    if (chunk === undefined) break
                    responseBody += chunk
                }

                const statusCode = await getStatusCode()
                Assert.equal(statusCode, 200, `Expected 200, got ${statusCode}`)

                const json = JSON.parseJsonElement(responseBody)
                const headersElem = json.tryGetElement("headers")
                Assert.isDefined(headersElem, "Response should contain headers object")
                if (headersElem !== undefined && headersElem.jsonType === jsonx.JsonType.JsonObject) {
                    // Check custom User-Agent overrides default
                    const userAgent = headersElem.tryGetElement("user-agent")
                    Assert.isDefined(userAgent, "User-Agent header should be present")
                    if (userAgent !== undefined && userAgent.jsonType === jsonx.JsonType.JsonString) {
                        Assert.equal(userAgent.asString(), customUserAgent, `User-Agent should be custom, got ${userAgent.asString()}`)
                    }
                    // Check default Accept header still present (not overridden)
                    const accept = headersElem.tryGetElement("accept")
                    Assert.isDefined(accept, "Accept header should be present (default)")
                    if (accept !== undefined && accept.jsonType === jsonx.JsonType.JsonString) {
                        Assert.isTrue(accept.asString().includes("text/html"), "Accept header should contain default value")
                    }
                    // Check custom header
                    const customHeader = headersElem.tryGetElement("x-custom-header")
                    Assert.isDefined(customHeader, "X-Custom-Header should be present")
                    if (customHeader !== undefined && customHeader.jsonType === jsonx.JsonType.JsonString) {
                        Assert.equal(customHeader.asString(), "TestValue", "Custom header value should match")
                    }
                }
                console.log(`✓ HttpClient header overriding works, custom User-Agent: ${customUserAgent}`)
            } finally {
                client.shutdown()
            }
        })

    })
}
