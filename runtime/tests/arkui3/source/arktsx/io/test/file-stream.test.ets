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
import { readFileToBuffer, writeBufferToFile, DirectBuffer } from "arktsx.io"

export function main(): void {
    suite("FileStream utilities") {
        test("readFileToBuffer and writeBufferToFile") {
            const testPath = "test/resources/test_buffer_utils.txt"
            const data = "Buffer utilities test"
            const buffer = new DirectBuffer(data.length)
            for (let i = 0; i < data.length; i++) {
                buffer.writeInt8(i, data.charCodeAt(i))
            }
            // Write using utility
            writeBufferToFile(testPath, buffer)
            // Read using utility
            const readBuffer = readFileToBuffer(testPath)
            Assert.equal(readBuffer.length(), data.length, "Buffer size should match")
            for (let i = 0; i < data.length; i++) {
                Assert.equal(readBuffer.readInt8(i), data.charCodeAt(i))
            }
            readBuffer.close()
            buffer.close()
            // Clean up later
        }
    }
}
