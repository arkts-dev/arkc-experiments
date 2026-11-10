/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
import { writeFileSync, readFileSync } from "arktsx.io"
import { Dir } from "arktsx.libc"

export function main(): void {
    suite("UTF-8 File I/O", () => {
        test("should correctly write and read ASCII text") {
            const testPath = "/tmp/test-ascii.txt"
            const original = "Hello World"

            writeFileSync(testPath, original)
            const read = readFileSync(testPath)

            Assert.equal(read, original, "ASCII text should round-trip correctly")

            // Cleanup
            try { Dir.unlink(testPath) } catch (_) {}
        }

        test("should correctly write and read Cyrillic text") {
            const testPath = "/tmp/test-cyrillic.txt"
            const original = "Нарисуй"

            writeFileSync(testPath, original)
            const read = readFileSync(testPath)

            Assert.equal(read, original, "Cyrillic text should round-trip correctly")

            // Cleanup
            try { Dir.unlink(testPath) } catch (_) {}
        }

        test("should correctly write and read mixed ASCII and Cyrillic") {
            const testPath = "/tmp/test-mixed.txt"
            const original = "Hello Нарисуй мир"

            writeFileSync(testPath, original)
            const read = readFileSync(testPath)

            Assert.equal(read, original, "Mixed text should round-trip correctly")

            // Cleanup
            try { Dir.unlink(testPath) } catch (_) {}
        }

        test("should correctly write and read emoji (surrogate pairs)") {
            const testPath = "/tmp/test-emoji.txt"
            const original = "Hello 😀 🎉 World"

            writeFileSync(testPath, original)
            const read = readFileSync(testPath)

            Assert.equal(read, original, "Emoji text should round-trip correctly")

            // Cleanup
            try { Dir.unlink(testPath) } catch (_) {}
        }

        test("should correctly write and read various Unicode characters") {
            const testPath = "/tmp/test-unicode.txt"
            const original = "中文 日本語 한글 العربية עברית"

            writeFileSync(testPath, original)
            const read = readFileSync(testPath)

            Assert.equal(read, original, "Various Unicode text should round-trip correctly")

            // Cleanup
            try { Dir.unlink(testPath) } catch (_) {}
        }

        test("should handle chat history with Cyrillic correctly") {
            const testPath = "/tmp/test-chat-history.json"
            const history = [
                "Нарисуй кота",
                "Привет, как дела?",
                "Hello World",
                "тест тест тест"
            ]

            // Write as JSON array
            const json = JSON.stringify(history)
            writeFileSync(testPath, json)

            // Read back
            const readJson = readFileSync(testPath)
            const parsed = JSON.parseJsonElement(readJson)

            Assert.equal(parsed.jsonType, jsonx.JsonType.JsonArray, "Should parse as JSON array")
            const arr = parsed.asArray()
            Assert.equal(arr.length, 4, "Should have 4 entries")
            Assert.equal(arr[0].asString(), "Нарисуй кота", "First entry should match")
            Assert.equal(arr[1].asString(), "Привет, как дела?", "Second entry should match")
            Assert.equal(arr[2].asString(), "Hello World", "Third entry should match")
            Assert.equal(arr[3].asString(), "тест тест тест", "Fourth entry should match")

            // Cleanup
            try { Dir.unlink(testPath) } catch (_) {}
        }
    })
}
