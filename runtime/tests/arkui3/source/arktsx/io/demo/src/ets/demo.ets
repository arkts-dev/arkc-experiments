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

import { readFileSync, writeFileSync } from "arktsx.io"
import { Dir } from "arktsx.libc"

export function main(): void {
    console.log("io demo started")

    // Write a test file
    let testPath = "demo_test.txt"
    let content = "Hello from ArkTS io module!\nThis is a test of writeFileSync and readFileSync."
    console.log("Writing file:", testPath)
    writeFileSync(testPath, content)
    console.log("Write successful")

    // Read it back
    console.log("Reading file back...")
    let readBack = readFileSync(testPath)
    console.log("Read content length:", readBack.length)
    console.log("First line:", readBack.split('\n')[0])

    // Compare
    if (readBack === content) {
        console.log("SUCCESS: Read content matches written content")
    } else {
        console.log("FAIL: Content mismatch")
    }

    // Demonstrate reading this demo file itself
    console.log("\nReading this demo file:")
    try {
        let demoContent = readFileSync("demo/src/ets/demo.ets")
        console.log("Demo file size:", demoContent.length)
        // Show first 80 characters
        let preview = demoContent.substring(0, Math.min(demoContent.length, 80).toInt())
        console.log("Preview:", preview)
    } catch (e) {
        console.log("Failed to read demo file:", e.message)
    }

    // Clean up test file (using libc Dir.unlink)
    // We need to import Dir from arktsx.libc
    Dir.unlink(testPath)
    console.log("Cleaned up test file")

    console.log("io demo completed")
}