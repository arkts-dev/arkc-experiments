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
import { IOArrayBuffer, FileStream } from "arktsx.io"
import { OpenFlags, FileMode } from "./test-utils"

export async function main(): Promise<void> {
    await Async.suite("FileStream Async Tests", async () => {
        await Async.test("FileStream with IOArrayBuffer", async () => {
            const testPath = "test/resources/test_iobuffer_async.txt"
            const data = "Hello IOArrayBuffer!"

            // Create IOArrayBuffer and write data to it
            const writeBuffer = new IOArrayBuffer(data.length)
            for (let i = 0; i < data.length; i++) {
                writeBuffer.writeInt8(i, data.charCodeAt(i))
            }

            // Write to file using FileStream
            const writeStream = FileStream.open(testPath,
                OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
                FileMode.S_IRUSR | FileMode.S_IWUSR)
            try {
                const bytesWritten = await writeStream.write(writeBuffer, 0, data.length)
                Assert.equal(bytesWritten, data.length, "Should write all bytes")
            } finally {
                await writeStream.close()
            }

            // Read back using FileStream
            const readBuffer = new IOArrayBuffer(data.length)
            const readStream = FileStream.open(testPath, OpenFlags.O_RDONLY, 0)
            try {
                const bytesRead = await readStream.read(readBuffer, 0)
                Assert.equal(bytesRead, data.length, "Should read all bytes")

                // Verify content
                for (let i = 0; i < data.length; i++) {
                    Assert.equal(readBuffer.readInt8(i), data.charCodeAt(i))
                }
            } finally {
                await readStream.close()
                readBuffer.close()
                writeBuffer.close()
            }
        })
    })
}