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

import { Curl, CurlEasy, CurlCode, CurlOption, CurlInfo } from './generated'
import { createWriteCallback } from './curl-utils'
import { pointer } from '@koalaui/interop'

export function main(): void {

  console.log("libcurl version:", Curl.version())

  // Initialize libcurl globally
  const initResult = Curl.global_init(0)
  if (initResult !== CurlCode.CURLE_OK.valueOf()) {
    console.error("curl_global_init() failed:", Curl.strerror(initResult))
    return
  }

  // Create easy handle
  const easy = CurlEasy.init()
  console.log("Easy handle created")

  // Set URL
  const url = "https://example.com"
  const setUrlResult = easy.setopt_string(CurlOption.URL, url)
  if (setUrlResult !== CurlCode.CURLE_OK) {
    console.error("Failed to set URL:", Curl.strerror(setUrlResult))
    easy.cleanup()
    Curl.global_cleanup()
    return
  }

  // Set write callback
  let callbackData = ""
  const writeCallback = (data: pointer, totalSize: int): int => {
    console.log("Write callback invoked with data ", data.toString(16), "totalSize", totalSize)
    return totalSize
  }
  // Create wrapped callback using utility function
  const callbackId = createWriteCallback(writeCallback)
  const setCallbackResult = easy.setopt_callback(CurlOption.WRITEFUNCTION, callbackId)
  if (setCallbackResult !== CurlCode.CURLE_OK) {
    console.error("Failed to set write callback:", Curl.strerror(setCallbackResult))
  } else {
    console.log("Write callback set successfully")
  }

  // Perform transfer (uses write callback that accumulates data)
  console.log("Performing HTTP GET to", url)
  const performResult = easy.perform()
  if (performResult !== CurlCode.CURLE_OK) {
    console.error("curl_easy_perform() failed:", Curl.strerror(performResult))
  } else {
    console.log("Transfer succeeded")
    // Get effective URL
    const effectiveUrl = easy.getinfo_string(CurlInfo.EFFECTIVE_URL)
    console.log("Effective URL:", effectiveUrl)

    // Get downloaded HTML data via callback
    console.log("Callback accumulated data length:", callbackData.length)

    // Also get data via get_received_data() for comparison
    const htmlData = easy.get_received_data()
    console.log("get_received_data() length:", htmlData.length)
    // Print first 200 characters as a sample
    const sampleLength = Double.toInt(Math.min(200, htmlData.length))
    if (sampleLength > 0) {
        console.log("HTML sample:", htmlData.substring(0, sampleLength))
    }
  }

  // Cleanup
  easy.cleanup()
  Curl.global_cleanup()
  console.log("Cleanup done")
}