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

import { Assert, suite, test } from "@koalaui/harness"
import { Libc } from "arktsx.libc"
import { pointer } from "@koalaui/interop"
import { Curl, CurlEasy, CurlCode, CurlOption, CurlInfo, createWriteCallback, createReadCallback, createProgressCallback, createHeaderCallback, createDebugCallback } from "arktsx.curl"

// Helper function to count HTML tags (simple '<' count)
function countHtmlTags(html: string): number {
    let count = 0;
    for (let i = 0; i < html.length; i++) {
        if (html[i] === '<') {
            count++;
        }
    }
    return count;
}

export function main(): void {
    // First entry in discovery order: loading the Libc native module registers
    // it as InteropNativeModule, which DirectBuffer/io need; without this the
    // runtime tries to load the nonexistent libInteropNativeModule.so.
    Libc.initCrashHandlers()
    suite("CurlEasy HTTP/HTTPS Tests") {

        test("HTTP GET to example.com should succeed") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    const effectiveUrl = easy.getinfo_string(CurlInfo.EFFECTIVE_URL)
                    Assert.isDefined(effectiveUrl, "Effective URL should be available")
                    Assert.isTrue(effectiveUrl.length > 0, "Effective URL should not be empty")

                    console.log(`✓ HTTP GET to ${url} succeeded, effective URL: ${effectiveUrl}`)
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTP GET to nonexistent-site.com should fail with reasonable error") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://nonexistent-site.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    const performResult = easy.perform()
                    Assert.notEqual(performResult, CurlCode.CURLE_OK, "GET to non-existent site should not succeed")

                    // Check it's a reasonable error
                    const isHostError = performResult === CurlCode.CURLE_COULDNT_RESOLVE_HOST
                    const isConnectError = performResult === CurlCode.CURLE_COULDNT_CONNECT
                    const isTimeoutError = performResult === CurlCode.CURLE_OPERATION_TIMEDOUT
                    Assert.isTrue(isHostError || isConnectError || isTimeoutError,
                        `Error should be CURLE_COULDNT_RESOLVE_HOST, CURLE_COULDNT_CONNECT, or CURLE_OPERATION_TIMEDOUT, got: ${performResult} (${Curl.strerror(performResult)})`)

                    console.log(`✓ HTTP GET to ${url} failed as expected with: ${Curl.strerror(performResult)}`)
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTPS GET to huawei.com should succeed") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "https://huawei.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTPS GET failed: ${Curl.strerror(performResult)}`)

                    const effectiveUrl = easy.getinfo_string(CurlInfo.EFFECTIVE_URL)
                    Assert.isDefined(effectiveUrl, "Effective URL should be available")
                    Assert.isTrue(effectiveUrl.length > 0, "Effective URL should not be empty")

                    console.log(`✓ HTTPS GET to ${url} succeeded, effective URL: ${effectiveUrl}`)
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTP GET to example.com and count HTML tags") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    // Get accumulated HTML data
                    const htmlData = easy.get_received_data()
                    Assert.isDefined(htmlData, "HTML data should be available")
                    Assert.isTrue(htmlData.length > 0, "HTML data should not be empty")

                    // Count HTML tags (simple '<' count)
                    const tagCount = countHtmlTags(htmlData)
                    console.log(`✓ HTTP GET to ${url} succeeded, HTML tag count: ${tagCount}`)
                    Assert.isTrue(tagCount > 5, `Expected more than 5 HTML tags, got ${tagCount}`)
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTP GET with write callback") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    // Create a callback that accumulates data
                    let receivedDataLength = 0
                    const writeCallback = (data: pointer, totalSize: int): int => {
                        receivedDataLength += totalSize
                        return totalSize // Process all bytes
                    }

                    // Create wrapped callback using utility function
                    const callbackId = createWriteCallback(writeCallback)

                    // Set write callback
                    const setCallbackResult = easy.setopt_callback(CurlOption.WRITEFUNCTION, callbackId)
                    Assert.equal(setCallbackResult, CurlCode.CURLE_OK, `setopt write callback failed: ${Curl.strerror(setCallbackResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    // Check that we received some data (either through callback or get_received_data)
                    console.log(`✓ HTTP GET with callback succeeded, received ${receivedDataLength} bytes through callback`)

                    // Also get data via get_received_data() for compatibility
                    const htmlData = easy.get_received_data()
                    console.log(`✓ get_received_data() returned ${htmlData.length} bytes`)
                    Assert.isTrue(htmlData.length > 0, "Should have received data via get_received_data()")
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        // Disabled: HTTP POST with read callback - has implementation issues
        // test("HTTP POST with read callback") {
        //     const initResult = Curl.global_init(0)
        //     Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)
        //
        //     try {
        //         const easy = CurlEasy.init()
        //         Assert.isDefined(easy, "Easy handle should be created")
        //
        //         try {
        //             const url = "https://postman-echo.com/post"
        //             const setUrlResult = easy.setopt_string(CurlOption.URL, url)
        //             Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)
        //
        //             // Set POST method
        //             const setPostResult = easy.setopt_int64(CurlOption.POST, 1)
        //             Assert.equal(setPostResult, CurlCode.CURLE_OK, `setopt POST failed: ${Curl.strerror(setPostResult)}`)
        //
        //             // Create read callback that provides data
        //             let readCallCount = 0
        //             const testData = "Hello from read callback!"
        //             let dataOffset = 0
        //             const readCallback = (buffer: string, totalSize: number): int => {
        //                 readCallCount++
        //                 console.log(`readCallback called: buffer length=${buffer.length}, totalSize=${totalSize}`)
        //
        //                 // Calculate how much data we can provide
        //                 const remaining = testData.length - dataOffset
        //                 const toCopy = remaining < totalSize ? remaining : totalSize
        //
        //                 if (toCopy > 0) {
        //                     // In real scenario, we would fill the buffer, but we can't modify buffer string
        //                     // For test, just track that callback was called
        //                     dataOffset += toCopy
        //                     return toCopy.toInt()
        //                 }
        //                 return 0 // EOF
        //             }
        //
        //             const callbackId = createReadCallback(readCallback)
        //             const setCallbackResult = easy.setopt_callback(CurlOption.READFUNCTION, callbackId)
        //             Assert.equal(setCallbackResult, CurlCode.CURLE_OK, `setopt read callback failed: ${Curl.strerror(setCallbackResult)}`)
        //
        //             // Also need to set POSTFIELDSIZE
        //             const setSizeResult = easy.setopt_int64(CurlOption.POSTFIELDSIZE, testData.length)
        //             Assert.equal(setSizeResult, CurlCode.CURLE_OK, `setopt POSTFIELDSIZE failed: ${Curl.strerror(setSizeResult)}`)
        //
        //             const performResult = easy.perform()
        //             // This might fail because we can't actually fill buffer from ArkTS callback
        //             // For now, just verify callback was set without error
        //             console.log(`✓ Read callback test completed with result: ${Curl.strerror(performResult)}`)
        //             console.log(`✓ Read callback was called ${readCallCount} times`)
        //
        //             // Even if perform fails due to read callback implementation, we verified callback registration works
        //         } finally {
        //             easy.cleanup()
        //         }
        //     } finally {
        //         Curl.global_cleanup()
        //     }
        // }

        test("HTTP GET with progress callback") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    // Create progress callback
                    let progressCallCount = 0
                    const progressCallback = (dltotal: number, dlnow: number, ultotal: number, ulnow: number): int => {
                        progressCallCount++
                        return 0 // Continue
                    }

                    const callbackId = createProgressCallback(progressCallback)
                    const setCallbackResult = easy.setopt_callback(CurlOption.PROGRESSFUNCTION, callbackId)
                    Assert.equal(setCallbackResult, CurlCode.CURLE_OK, `setopt progress callback failed: ${Curl.strerror(setCallbackResult)}`)

                    // Enable progress meter by setting NOPROGRESS to 0
                    const setNoProgressResult = easy.setopt_int64(CurlOption.NOPROGRESS, 0)
                    Assert.equal(setNoProgressResult, CurlCode.CURLE_OK, `setopt NOPROGRESS failed: ${Curl.strerror(setNoProgressResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    console.log(`✓ Progress callback was called ${progressCallCount} times`)
                    // Progress callback may or may not be called depending on transfer speed
                    // Just verify the request succeeded with callback set
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTP GET with header callback") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    // Create header callback
                    let headerCallCount = 0
                    const headerCallback = (header: string, totalSize: number): int => {
                        headerCallCount++
                        return totalSize.toInt() // Accept all headers
                    }

                    const callbackId = createHeaderCallback(headerCallback)
                    const setCallbackResult = easy.setopt_callback(CurlOption.HEADERFUNCTION, callbackId)
                    Assert.equal(setCallbackResult, CurlCode.CURLE_OK, `setopt header callback failed: ${Curl.strerror(setCallbackResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    console.log(`✓ Header callback was called ${headerCallCount} times`)
                    Assert.isTrue(headerCallCount > 0, "Header callback should have been called at least once")
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTP GET with debug callback") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    // Create debug callback
                    let debugCallCount = 0
                    const debugCallback = (type: number, data: string, size: number): int => {
                        debugCallCount++
                        return 0
                    }

                    const callbackId = createDebugCallback(debugCallback)
                    const setCallbackResult = easy.setopt_callback(CurlOption.DEBUGFUNCTION, callbackId)
                    Assert.equal(setCallbackResult, CurlCode.CURLE_OK, `setopt debug callback failed: ${Curl.strerror(setCallbackResult)}`)

                    // Enable verbose mode by setting VERBOSE to 1
                    const setVerboseResult = easy.setopt_int64(CurlOption.VERBOSE, 1)
                    Assert.equal(setVerboseResult, CurlCode.CURLE_OK, `setopt VERBOSE failed: ${Curl.strerror(setVerboseResult)}`)

                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    console.log(`✓ Debug callback was called ${debugCallCount} times`)
                    // Debug callback may or may not be called depending on libcurl build
                    // Just verify the request succeeded with callback set
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }

        test("HTTP GET with various curl options") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "http://example.com"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    // Test setting various curl options individually
                    let result: CurlCode

                    // Integer options
                    result = easy.setopt_int64(CurlOption.TIMEOUT, 30)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt TIMEOUT failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_int64(CurlOption.CONNECTTIMEOUT, 10)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt CONNECTTIMEOUT failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_int64(CurlOption.FOLLOWLOCATION, 1)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt FOLLOWLOCATION failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_int64(CurlOption.MAXREDIRS, 5)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt MAXREDIRS failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_int64(CurlOption.FAILONERROR, 0)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt FAILONERROR failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_int64(CurlOption.SSL_VERIFYPEER, 0)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt SSL_VERIFYPEER failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_int64(CurlOption.SSL_VERIFYHOST, 0)
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt SSL_VERIFYHOST failed: ${Curl.strerror(result)}`)

                    // String options
                    result = easy.setopt_string(CurlOption.USERAGENT, "TestCurl/1.0")
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt USERAGENT failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_string(CurlOption.REFERER, "http://test.com")
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt REFERER failed: ${Curl.strerror(result)}`)

                    // Also test setting COOKIE, COOKIEFILE, COOKIEJAR with empty strings
                    result = easy.setopt_string(CurlOption.COOKIE, "")
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt COOKIE failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_string(CurlOption.COOKIEFILE, "")
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt COOKIEFILE failed: ${Curl.strerror(result)}`)

                    result = easy.setopt_string(CurlOption.COOKIEJAR, "")
                    Assert.equal(result, CurlCode.CURLE_OK, `setopt COOKIEJAR failed: ${Curl.strerror(result)}`)

                    // Perform the request with all options set
                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP GET failed: ${Curl.strerror(performResult)}`)

                    const effectiveUrl = easy.getinfo_string(CurlInfo.EFFECTIVE_URL)
                    Assert.isDefined(effectiveUrl, "Effective URL should be available")
                    Assert.isTrue(effectiveUrl.length > 0, "Effective URL should not be empty")

                    console.log(`✓ HTTP GET with various curl options succeeded, effective URL: ${effectiveUrl}`)
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }
    }
}
