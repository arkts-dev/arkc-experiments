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
import { Curl, CurlEasy, CurlCode, CurlOption, CurlInfo, createWriteCallback } from "arktsx.curl"
import { pointer } from "@koalaui/interop"


export function main(): void {
    suite("CurlEasy POST Tests") {
        test("HTTP POST with JSON data should succeed") {
            const initResult = Curl.global_init(0)
            Assert.equal(initResult, CurlCode.CURLE_OK.valueOf(), `global_init failed: ${Curl.strerror(initResult)}`)

            try {
                const easy = CurlEasy.init()
                Assert.isDefined(easy, "Easy handle should be created")

                try {
                    const url = "https://postman-echo.com/post"
                    const setUrlResult = easy.setopt_string(CurlOption.URL, url)
                    Assert.equal(setUrlResult, CurlCode.CURLE_OK, `setopt URL failed: ${Curl.strerror(setUrlResult)}`)

                    // Set HTTP headers using Array<string>
                    const headers = ["Content-Type: application/json", "Accept: application/json"]
                    const setHeaderResult = easy.setopt_headers(headers)
                    Assert.equal(setHeaderResult, CurlCode.CURLE_OK, `setopt_headers failed: ${Curl.strerror(setHeaderResult)}`)

                    // Set POST data
                    const postData = '{"name": "arkui3", "message": "Hello from ArkTS!"}'
                    const setPostResult = easy.setopt_string(CurlOption.POSTFIELDS, postData)
                    Assert.equal(setPostResult, CurlCode.CURLE_OK, `setopt POSTFIELDS failed: ${Curl.strerror(setPostResult)}`)

                    // Create write callback to capture response
                    const writeCallback = (_data: pointer, totalSize: int): int => {
                        return totalSize // Process all bytes
                    }

                    const callbackId = createWriteCallback(writeCallback)
                    const setCallbackResult = easy.setopt_callback(CurlOption.WRITEFUNCTION, callbackId)
                    Assert.equal(setCallbackResult, CurlCode.CURLE_OK, `setopt write callback failed: ${Curl.strerror(setCallbackResult)}`)

                    // Perform POST request
                    const performResult = easy.perform()
                    Assert.equal(performResult, CurlCode.CURLE_OK, `HTTP POST failed: ${Curl.strerror(performResult)}`)

                    // Get HTTP response code (should be 200)
                    const responseCode = easy.getinfo_long(CurlInfo.RESPONSE_CODE)
                    console.log(`✓ HTTP POST to ${url} succeeded, response code: ${responseCode}`)
                    Assert.equal(responseCode, 200, `Expected 200, got ${responseCode}`)

                    // Verify response contains our POST data
                    const receivedData = easy.get_received_data()
                    Assert.isTrue(receivedData.length > 0, "Response data should not be empty")
                    // httpbin returns JSON with data field; check for key parts of our POST data
                    Assert.isTrue(receivedData.indexOf("arkui3") >= 0, "Response should contain 'arkui3'")
                    Assert.isTrue(receivedData.indexOf("Hello from ArkTS") >= 0, "Response should contain 'Hello from ArkTS'")
                } finally {
                    easy.cleanup()
                }
            } finally {
                Curl.global_cleanup()
            }
        }
    }
}
