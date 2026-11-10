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
import { Dir, File, Libc } from "arktsx.libc"
import { FileMode } from "./test-utils"

// First test file in discovery order: loading the Libc native module registers
// it as InteropNativeModule, which later suites rely on.
export function main(): void {
    Libc.initCrashHandlers()
    suite("Dir") {
        test("mkdir and rmdir") {
            let path = "test/resources/testdir"
            let result = Dir.mkdir(path, FileMode.S_IRWXU)
            Assert.equal(result, 0, "mkdir should succeed")
            // Directory should exist
            // Try to create again with O_EXCL? Not needed
            result = Dir.rmdir(path)
            Assert.equal(result, 0, "rmdir should succeed")
        }

        test("opendir and readdir") {
            // Create a temporary directory with a file
            let dirPath = "test/resources/dir_test"
            Dir.mkdir(dirPath, FileMode.S_IRWXU)
            // Create a file inside
            // Use File.open to create a file
            // For simplicity, we'll just read existing directory (test/resources)
            let dir = Dir.opendir("test/resources")
            Assert.isNotNull(dir, "opendir should succeed")
            let entries: String[] = []
            while (true) {
                let entry = dir.readdir()
                if (entry.length == 0) break
                entries.push(entry)
            }
            // Should contain at least test.txt
            Assert.isTrue(entries.includes("test.txt"), "Directory should contain test.txt")
            dir.closedir()
            Dir.rmdir(dirPath)
        }

        test("rewinddir") {
            let dir = Dir.opendir("test/resources")
            let firstEntries: String[] = []
            for (let i = 0; i < 3; i++) {
                let entry = dir.readdir()
                if (entry.length == 0) break
                firstEntries.push(entry)
            }
            dir.rewinddir()
            let entryAfterRewind = dir.readdir()
            // Should be the first entry again
            if (firstEntries.length > 0) {
                Assert.equal(entryAfterRewind, firstEntries[0], "rewinddir should reset to first entry")
            }
            dir.closedir()
        }

        test("stat and lstat") {
            let stat = Dir.stat("test/resources/test.txt")
            Assert.notEqual(stat.ino, 0, "stat should return valid inode number")
            Assert.isTrue(stat.size > 0, "File size should be positive")

            // lstat on same file (not a symlink) should also succeed
            let lst = Dir.lstat("test/resources/test.txt")
            Assert.notEqual(lst.ino, 0, "lstat should return valid inode number")
            Assert.equal(stat.ino, lst.ino, "stat and lstat should return same inode for regular file")
            Assert.equal(stat.size, lst.size, "stat and lstat should return same size for regular file")
        }

        test("stat returns zeros for non-existent file") {
            let stat = Dir.stat("test/resources/non_existent_file.txt")
            // stat should return FileStat with all zeros for non-existent file
            Assert.equal(stat.ino, 0, "ino should be 0 for non-existent file")
            Assert.equal(stat.size, 0, "size should be 0 for non-existent file")
        }

        test("unlink") {
            // Create a temporary file
            let filePath = "test/resources/to_delete.txt"
            // Use File.open to create
            // We'll use Dir.mkdir? Actually need a file. Let's use Stdio.fopen for simplicity.
            // Since we don't want to import Stdio here, we'll use File.
            let file = File.open(filePath, 0x40 | 0x200, 0o600) // O_CREAT | O_TRUNC, mode
            if (file.getFd() != -1) {
                file.close()
                let unlinkResult = Dir.unlink(filePath)
                Assert.equal(unlinkResult, 0, "unlink should succeed")
            } else {
                Assert.fail("Failed to create test file for unlink")
            }
        }

        test("rename") {
            // Create source file
            let src = "test/resources/rename_src.txt"
            let dst = "test/resources/rename_dst.txt"
            let file = File.open(src, 0x40 | 0x200, 0o600)
            if (file.getFd() != -1) {
                file.close()
                let renameResult = Dir.rename(src, dst)
                Assert.equal(renameResult, 0, "rename should succeed")
                // Verify destination exists
                let stat = Dir.stat(dst)
                Assert.notEqual(stat.ino, 0, "Destination should exist after rename")
                // Clean up
                Dir.unlink(dst)
            } else {
                Assert.fail("Failed to create source file for rename")
            }
        }

        test("closedir returns zero") {
            let dir = Dir.opendir("test/resources")
            let result = dir.closedir()
            Assert.equal(result, 0, "closedir should return 0")
        }
    }
}
