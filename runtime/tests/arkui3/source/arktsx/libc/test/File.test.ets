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
import { File, Libc } from "arktsx.libc"
import { OpenFlags, SeekFlags, FileMode } from "./test-utils"

export function main(): void {
    suite("File") {
        test("open existing file") {
            let file = File.open("test/resources/test.txt", OpenFlags.O_RDONLY, 0)
            Assert.notEqual(file.getFd(), -1, "File should open successfully")
            file.close()
        }

        test("read from file") {
            let file = File.open("test/resources/test.txt", OpenFlags.O_RDONLY, 0)
            let buffer = new ArrayBuffer(64)
            let bytesRead = file.read(buffer, 64)
            Assert.isTrue(bytesRead > 0, "Should read some bytes")
            // Convert buffer to string for verification
            // Verify first bytes match "Hello, world!"
            let expected = "Hello, world!"
            for (let i = 0; i < expected.length; i++) {
                Assert.equal(new Uint8Array(buffer)[i], expected.charCodeAt(i))
            }
            file.close()
        }

        test("write to new file") {
            let testPath = "test/resources/test_write.txt"
            // First remove if exists (ignore error)
            // Use Dir.unlink later
            let file = File.open(testPath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
            Assert.notEqual(file.getFd(), -1, "File should be created")
            let data = "Test write content"
            let buffer = new ArrayBuffer(data.length)
            // Copy string to buffer
            for (let i = 0; i < data.length; i++) {
                new Uint8Array(buffer)[i] = data.charCodeAt(i)
            }
            let bytesWritten = file.write(buffer, data.length)
            Assert.equal(bytesWritten, data.length, "Should write all bytes")
            file.close()
            // Clean up later in Dir tests
        }

        test("seek and tell") {
            let file = File.open("test/resources/test.txt", OpenFlags.O_RDONLY, 0)
            let pos = file.tell()
            Assert.equal(pos, 0, "Initial position should be 0")
            // Seek to offset 5
            let newPos = file.seek(5, SeekFlags.SEEK_SET)
            Assert.equal(newPos, 5, "Seek should move to offset 5")
            Assert.equal(file.tell(), 5, "Tell should return current offset")
            // Seek from current
            file.seek(3, SeekFlags.SEEK_CUR)
            Assert.equal(file.tell(), 8)
            // Seek from end
            file.seek(-4, SeekFlags.SEEK_END)
            let endPos = file.tell()
            // Should be file size - 4
            // We'll just check it's > 0
            Assert.isTrue(endPos > 0)
            file.close()
        }

        test("truncate") {
            let testPath = "test/resources/test_truncate.txt"
            // Create a file with some content
            let file = File.open(testPath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
            let data = "This is some content"
            let buffer = new ArrayBuffer(data.length)
            for (let i = 0; i < data.length; i++) {
                new Uint8Array(buffer)[i] = data.charCodeAt(i)
            }
            file.write(buffer, data.length)
            file.close()
            // Reopen for read/write
            file = File.open(testPath, OpenFlags.O_RDWR, 0)
            let truncateResult = file.truncate(10)
            Assert.equal(truncateResult, 0, "truncate should succeed")
            // File size should now be 10
            let buffer2 = new ArrayBuffer(20)
            let bytesRead = file.read(buffer2, 20)
            Assert.equal(bytesRead, 10, "Should read only 10 bytes after truncate")
            file.close()
            // Clean up later
        }

        test("stat") {
            let file = File.open("test/resources/test.txt", OpenFlags.O_RDONLY, 0)
            let stat = file.stat()
            // Check that stat succeeded (ino should be > 0 for valid files)
            Assert.notEqual(stat.ino, 0, "stat should return valid inode number")
            Assert.isTrue(stat.size > 0, "File size should be positive")
            Assert.isTrue(stat.mtime > 0, "Modification time should be set")
            // Test other field accessors
            Assert.isTrue(stat.mode > 0, "File mode should be set")
            Assert.isTrue(stat.dev > 0, "Device ID should be positive")
            file.close()
        }

        test("stat returns zeros for invalid file") {
            let invalidFile = File.fromFd(-1)
            let stat = invalidFile.stat()
            // stat should return FileStat with all zeros for invalid file
            Assert.equal(stat.ino, 0, "ino should be 0 for invalid file")
            Assert.equal(stat.size, 0, "size should be 0 for invalid file")
            invalidFile.close()
        }

        test("dup") {
            let file = File.open("test/resources/test.txt", OpenFlags.O_RDONLY, 0)
            let fd2 = file.dup()
            Assert.notEqual(fd2, -1, "dup should return valid fd")
            // dup returns new fd, not a File object
            // Close original file, duplicated fd remains open
            file.close()
            // Need to close duplicated fd as well (create a File from fd)
            let file2 = File.fromFd(fd2)
            file2.close()
        }

        test("close returns zero") {
            let file = File.open("test/resources/test.txt", OpenFlags.O_RDONLY, 0)
            let result = file.close()
            Assert.equal(result, 0, "close should return 0")
        }
    }
}
