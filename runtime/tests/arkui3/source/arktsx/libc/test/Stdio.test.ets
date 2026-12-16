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
import { Stdio } from "arktsx.libc"
import { StdioMode, SeekFlags } from "./test-utils"

export function main(): void {
    suite("Stdio") {
        test("fopen read existing file") {
            let stream = Stdio.fopen("test/resources/test.txt", StdioMode.READ)
            Assert.isNotNull(stream, "fopen should succeed")
            Assert.equal(stream.feof(), 0, "EOF should not be set initially")
            Assert.equal(stream.ferror(), 0, "Error flag should be zero")
            stream.fclose()
        }

        test("fread from file") {
            let stream = Stdio.fopen("test/resources/test.txt", StdioMode.READ)
            let buffer = new ArrayBuffer(64)
            let itemsRead = stream.fread(buffer, 1, 64)
            Assert.isTrue(itemsRead > 0, "Should read some items")
            // Convert first few bytes to string
            // Verify first bytes match "Hello, world!"
            let expected = "Hello, world!"
            for (let i = 0; i < expected.length; i++) {
                Assert.equal(new Uint8Array(buffer)[i], expected.charCodeAt(i))
            }
            stream.fclose()
        }

        test("fwrite and fread roundtrip") {
            let testPath = "test/resources/test_stdio.txt"
            // Write
            let writeStream = Stdio.fopen(testPath, StdioMode.WRITE)
            Assert.isNotNull(writeStream)
            let data = "Stdio test content"
            let buffer = new ArrayBuffer(data.length)
            for (let i = 0; i < data.length; i++) {
                new Uint8Array(buffer)[i] = data.charCodeAt(i)
            }
            let itemsWritten = writeStream.fwrite(buffer, 1, data.length)
            Assert.equal(itemsWritten, data.length, "Should write all items")
            writeStream.fclose()
            // Read back
            let readStream = Stdio.fopen(testPath, StdioMode.READ)
            let readBuffer = new ArrayBuffer(data.length)
            let itemsRead = readStream.fread(readBuffer, 1, data.length)
            Assert.equal(itemsRead, data.length, "Should read all items")
            // Verify bytes match original data
            for (let i = 0; i < data.length; i++) {
                Assert.equal(new Uint8Array(readBuffer)[i], data.charCodeAt(i))
            }
            readStream.fclose()
            // Clean up later
        }

        test("fseek and ftell") {
            let stream = Stdio.fopen("test/resources/test.txt", StdioMode.READ)
            let pos = stream.ftell()
            Assert.equal(pos, 0, "Initial position should be 0")
            // Seek to offset 7
            let seekResult = stream.fseek(7, SeekFlags.SEEK_SET)
            Assert.equal(seekResult, 0, "fseek should succeed")
            Assert.equal(stream.ftell(), 7, "ftell should return new position")
            // Seek from current
            stream.fseek(3, SeekFlags.SEEK_CUR)
            Assert.equal(stream.ftell(), 10)
            // Seek from end
            stream.fseek(-6, SeekFlags.SEEK_END)
            let endPos = stream.ftell()
            Assert.isTrue(endPos > 0)
            stream.fclose()
        }

        test("feof after reading entire file") {
            let stream = Stdio.fopen("test/resources/test.txt", StdioMode.READ)
            let buffer = new ArrayBuffer(1024)
            let totalRead = 0
            while (true) {
                let read = stream.fread(buffer, 1, 1024)
                if (read == 0) break
                totalRead = (totalRead.toLong() + read).toInt()
            }
            Assert.equal(stream.feof(), 1, "EOF should be set after reading entire file")
            stream.clearerr()
            Assert.equal(stream.feof(), 0, "clearerr should clear EOF flag")
            stream.fclose()
        }

        test("ferror and clearerr") {
            // Try to write to a read-only stream to cause error
            let stream = Stdio.fopen("test/resources/test.txt", StdioMode.READ)
            let buffer = new ArrayBuffer(10)
            let written = stream.fwrite(buffer, 1, 10) // Should fail
            // ferror should be non-zero
            Assert.notEqual(stream.ferror(), 0, "Error flag should be set after failed write")
            stream.clearerr()
            Assert.equal(stream.ferror(), 0, "clearerr should clear error flag")
            stream.fclose()
        }

        test("fflush") {
            let stream = Stdio.fopen("test/resources/test_flush.txt", StdioMode.WRITE)
            let data = "Flush test"
            let buffer = new ArrayBuffer(data.length)
            for (let i = 0; i < data.length; i++) {
                new Uint8Array(buffer)[i] = data.charCodeAt(i)
            }
            stream.fwrite(buffer, 1, data.length)
            let flushResult = stream.fflush()
            Assert.equal(flushResult, 0, "fflush should succeed")
            stream.fclose()
            // Clean up later
        }

        test("fileno returns file descriptor") {
            let stream = Stdio.fopen("test/resources/test.txt", StdioMode.READ)
            let fd = stream.fileno()
            Assert.notEqual(fd, -1, "fileno should return valid file descriptor")
            stream.fclose()
        }
    }
}
