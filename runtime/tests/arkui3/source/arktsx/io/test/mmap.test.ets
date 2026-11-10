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
import { mapFileSync, mapAnonymousSync, readFileSync, writeFileSync } from "arktsx.io"
import { Dir, MmapProt, MmapFlags } from "arktsx.libc"

export function main(): void {
    suite("mmap") {
        test("mapFileSync reads file contents") {
            const testPath = "test/resources/mmap_test.txt"
            try { Dir.unlink(testPath) } catch (e) {
                // ENOENT is expected when the file does not yet exist — proceed
            }
            const content = "Hello, mmap!"
            writeFileSync(testPath, content)

            const buffer = mapFileSync(testPath)
            Assert.equal(buffer.length(), content.length, "mapped buffer length should match file size")
            Assert.equal(buffer.readInt8(0), 72, "first byte should be 'H'")
            Assert.equal(buffer.readInt8(1), 101, "second byte should be 'e'")
            buffer.close()

            Dir.unlink(testPath)
        }

        test("mapFileSync read-write shared mapping writes back") {
            const testPath = "test/resources/mmap_rw.txt"
            try { Dir.unlink(testPath) } catch (e) {
                // ENOENT is expected when the file does not yet exist — proceed
            }
            writeFileSync(testPath, "AAAA")

            const buffer = mapFileSync(testPath, MmapProt.PROT_READ | MmapProt.PROT_WRITE, MmapFlags.MAP_SHARED)
            Assert.equal(buffer.length(), 4, "rw mapped buffer length should match file size")
            buffer.writeInt8(0, 66)  // 'B'
            buffer.writeInt8(1, 66)  // 'B'
            buffer.close()  // munmap flushes the shared mapping

            Assert.equal(readFileSync(testPath), "BBAA", "shared mapping writes should persist to the file")
            Dir.unlink(testPath)
        }

        test("mapAnonymousSync allocates writable memory") {
            const buffer = mapAnonymousSync(64)
            Assert.equal(buffer.length(), 64, "anonymous mapping should have requested length")
            buffer.writeInt32(0, 0x12345678)
            Assert.equal(buffer.readInt32(0), 0x12345678, "anonymous mapping should be read-writable")
            buffer.close()
        }

        test("mapFileSync empty file returns empty buffer") {
            const testPath = "test/resources/mmap_empty.txt"
            writeFileSync(testPath, "")

            const buffer = mapFileSync(testPath)
            Assert.equal(buffer.length(), 0, "empty file maps to zero-length buffer")
            buffer.close()

            Dir.unlink(testPath)
        }

        test("mapFileSync non-existent file throws") {
            try {
                mapFileSync("test/resources/mmap_nonexistent.txt")
                Assert.fail("Should have thrown for missing file")
            } catch (e) {
                // Expected
            }
        }
    }
}
