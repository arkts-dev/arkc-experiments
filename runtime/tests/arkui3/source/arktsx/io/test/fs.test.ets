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
import { readFileSync, readFileBinarySync, writeFileSync, encodeStringToDirectBuffer, DirectBuffer, Base64, base64DecodeToBuffer, Process } from "arktsx.io"
import { Dir, File, OpenFlags } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"

export function main(): void {
    suite("fs") {
        test("readFileSync existing file") {
            let content = readFileSync("test/resources/test.txt")
            Assert.isTrue(content.length > 0, "Should read non-empty content")
            Assert.isTrue(content.includes("Hello, world!"), "Should contain expected text")
        }

        test("readFileSync non-existent file throws") {
            try {
                readFileSync("test/resources/nonexistent.txt")
                Assert.fail("Should have thrown")
            } catch (e) {
                // Expected
            }
        }

        test("readFileSync empty file") {
            let testPath = "test/resources/test_empty.txt"
            writeFileSync(testPath, "")
            let content = readFileSync(testPath)
            Assert.equal(content, "", "Empty file should return empty string")
            Dir.unlink(testPath)
        }

        test("readFileSync larger content") {
            let testPath = "test/resources/test_large.txt"
            // Build content larger than a single read chunk (4KB)
            let largeContent = ""
            for (let i = 0; i < 2000; i++) {
                largeContent += "Line " + i.toString() + "\n"
            }
            writeFileSync(testPath, largeContent)
            let readBack = readFileSync(testPath)
            Assert.equal(readBack, largeContent, "Large file roundtrip should match")
            Dir.unlink(testPath)
        }

        test("writeFileSync new file") {
            let testPath = "test/resources/test_write.txt"
            try { Dir.unlink(testPath) } catch (_) {}
            let content = "Hello, ArkTS!"
            let returned = writeFileSync(testPath, content)
            Assert.equal(returned, content, "Should return written content")
            let readBack = readFileSync(testPath)
            Assert.equal(readBack, content, "Read back should match written")
            Dir.unlink(testPath)
        }

        test("writeFileSync overwrites existing file") {
            let testPath = "test/resources/test_overwrite.txt"
            writeFileSync(testPath, "Initial content")
            let newContent = "New content"
            writeFileSync(testPath, newContent)
            let readBack = readFileSync(testPath)
            Assert.equal(readBack, newContent, "Should overwrite file")
            Dir.unlink(testPath)
        }

        test("writeFileSync to invalid path throws") {
            try {
                writeFileSync("/nonexistent/dir/file.txt", "test")
                Assert.fail("Should have thrown")
            } catch (e) {
                // Expected - parent directory doesn't exist
            }
        }

        test("writeFileSync and readFileSync unicode roundtrip") {
            let testPath = "test/resources/test_unicode.txt"
            let content = "Hello, \u0410\u0440\u043A\u0422\u0421! \u00e4\u00f6\u00fc\u00df"
            writeFileSync(testPath, content)
            let readBack = readFileSync(testPath)
            Assert.equal(readBack, content, "Read back should match written")
            Dir.unlink(testPath)
        }
    }

    suite("encodeStringToDirectBuffer") {
        test("encodes ASCII string") {
            let buffer = new DirectBuffer(64)
            let bytesWritten = encodeStringToDirectBuffer("Hello", buffer)
            Assert.isTrue(bytesWritten > 0, "Should write positive bytes")
            Assert.equal(bytesWritten, 5, "ASCII 'Hello' is 5 bytes")
            buffer.close()
        }

        test("encodes empty string") {
            let buffer = new DirectBuffer(64)
            let bytesWritten = encodeStringToDirectBuffer("", buffer)
            Assert.equal(bytesWritten, 0, "Empty string should write 0 bytes")
            buffer.close()
        }

        test("encodes multi-byte UTF-8") {
            let buffer = new DirectBuffer(64)
            let bytesWritten = encodeStringToDirectBuffer("\u0410\u0440\u043A", buffer)
            Assert.isTrue(bytesWritten > 0, "Should write positive bytes")
            // Cyrillic chars are 2 bytes each in UTF-8
            Assert.equal(bytesWritten, 6, "3 Cyrillic chars = 6 UTF-8 bytes")
            buffer.close()
        }
    }

    suite("readFileBinarySync") {
        test("reads text file as binary") {
            // Use existing test resource
            let buf = readFileBinarySync("test/resources/test.txt")
            Assert.isTrue(buf.length() > 0, "Should read non-zero bytes")
            // Decode and check content
            const used = new OutI32()
            let text = buf.decodeToString(0, buf.length(), used)
            Assert.isTrue(text.includes("Hello, world!"), "Should contain expected text")
            buf.close()
        }

        test("roundtrip binary data via base64") {
            const testPath = "test/resources/test_binary.bin"
            // Write 8 known bytes using File
            const buf = new DirectBuffer(8)
            buf.writeInt8(0, 0x89)
            buf.writeInt8(1, 0x50) // 'P'
            buf.writeInt8(2, 0x4E) // 'N'
            buf.writeInt8(3, 0x47) // 'G'
            buf.writeInt8(4, 0x0D)
            buf.writeInt8(5, 0x0A)
            buf.writeInt8(6, 0x1A)
            buf.writeInt8(7, 0x0A)
            const f = File.open(testPath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, 0x1A4)
            f.writePointer(buf.address(), 8)
            f.close()
            try {
                const read = readFileBinarySync(testPath)
                Assert.equal(read.length(), 8, "Should read 8 bytes")
                Assert.equal(read.readInt8(0), 0x89, "First byte should be 0x89")
                Assert.equal(read.readInt8(1), 0x50, "Second byte should be 0x50")
                Assert.equal(read.readInt8(2), 0x4E, "Third byte should be 0x4E")
                Assert.equal(read.readInt8(3), 0x47, "Fourth byte should be 0x47")
                const encoded = Base64.encodeBuffer(read)
                Assert.isTrue(encoded.length > 0, "Base64 should produce non-empty output")
                const decoded = base64DecodeToBuffer(encoded)
                Assert.equal(decoded.length(), 8, "Decoded should be 8 bytes")
                Assert.equal(decoded.readInt8(0), 0x89, "Decoded first byte")
                Assert.equal(decoded.readInt8(1), 0x50, "Decoded second byte")
                read.close()
                decoded.close()
            } finally {
                Dir.unlink(testPath)
            }
            buf.close()
        }

        test("throws for non-existent file") {
            try {
                let buf = readFileBinarySync("test/resources/nonexistent.bin")
                buf.close()
                Assert.fail("Should have thrown")
            } catch (e) {
                // Expected
            }
        }
    }
}
