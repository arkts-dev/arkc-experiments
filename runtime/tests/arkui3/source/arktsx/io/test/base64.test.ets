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
import { Base64, base64DecodeToBuffer, DirectBuffer } from "arktsx.io"
import { Libc } from "arktsx.libc"

export function main(): void {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    suite("Base64") {
        test("encode empty array returns empty string") {
            const empty = new ValueArray<byte>(0)
            const result = Base64.encode(empty)
            Assert.equal(result, "")
        }

        test("encode basic bytes") {
            // "Man" -> "TWFu"
            const bytes = new ValueArray<byte>(3)
            bytes[0] = (77).toByte() // 'M'
            bytes[1] = (97).toByte()  // 'a'
            bytes[2] = (110).toByte() // 'n'
            const result = Base64.encode(bytes)
            Assert.equal(result, "TWFu")
        }

        test("encode with padding") {
            // "Ma" -> "TWE=" (2 bytes -> 3 chars + 1 padding)
            const bytes = new ValueArray<byte>(2)
            bytes[0] = (77).toByte() // 'M'
            bytes[1] = (97).toByte()  // 'a'
            const result = Base64.encode(bytes)
            Assert.equal(result, "TWE=")
        }

        test("encode single byte") {
            // "M" -> "TQ==" (1 byte -> 2 chars + 2 padding)
            const bytes = new ValueArray<byte>(1)
            bytes[0] = (77).toByte() // 'M'
            const result = Base64.encode(bytes)
            Assert.equal(result, "TQ==")
        }

        test("encode all byte values") {
            const bytes = new ValueArray<byte>(256)
            for (let i: int = 0; i < 256; i++) {
                bytes[i] = i.toByte()
            }
            const result = Base64.encode(bytes)
            const decoded = base64DecodeToBuffer(result)
            Assert.equal(decoded.length(), 256)
            for (let i: int = 0; i < 256; i++) {
                Assert.equal(decoded.readInt8(i), i)
            }
        }

        test("encodeString with ASCII") {
            const text = "Hello World!"
            const result = Base64.encodeString(text)
            Assert.equal(result, "SGVsbG8gV29ybGQh")
        }

        test("encodeString with empty string") {
            const result = Base64.encodeString("")
            Assert.equal(result, "")
        }

        test("decodeToBuffer basic string") {
            const decoded = base64DecodeToBuffer("TWFu")
            Assert.equal(decoded.length(), 3)
            Assert.equal(decoded.readInt8(0), 77)
            Assert.equal(decoded.readInt8(1), 97)
            Assert.equal(decoded.readInt8(2), 110)
        }

        test("decodeToBuffer with padding") {
            const decoded = base64DecodeToBuffer("TWE=")
            Assert.equal(decoded.length(), 2)
            Assert.equal(decoded.readInt8(0), 77)
            Assert.equal(decoded.readInt8(1), 97)
        }

        test("decodeToBuffer with double padding") {
            const decoded = base64DecodeToBuffer("TQ==")
            Assert.equal(decoded.length(), 1)
            Assert.equal(decoded.readInt8(0), 77)
        }

        test("decodeToBuffer with whitespace ignored") {
            const decoded = base64DecodeToBuffer("TWF u\nTQ==")
            Assert.equal(decoded.length(), 4)
            Assert.equal(decoded.readInt8(0), 77)
            Assert.equal(decoded.readInt8(1), 97)
            Assert.equal(decoded.readInt8(2), 110)
            Assert.equal(decoded.readInt8(3), 77)
        }

        test("decodeToString") {
            const decoded = Base64.decodeToString("SGVsbG8gV29ybGQh")
            Assert.equal(decoded, "Hello World!")
        }

        test("decodeToBuffer empty string returns empty buffer") {
            const decoded = base64DecodeToBuffer("")
            Assert.equal(decoded.length(), 0)
        }

        test("decodeToBuffer invalid length throws error") {
            try {
                base64DecodeToBuffer("TWF")
                Assert.fail("Should have thrown error for invalid length")
            } catch (e) {
                Assert.isTrue(e.message.includes("Invalid Base64"))
            }
        }

        test("decodeToBuffer invalid character throws error") {
            try {
                base64DecodeToBuffer("TWF@")
                Assert.fail("Should have thrown error for invalid character")
            } catch (e) {
                Assert.isTrue(e.message.includes("Invalid Base64"))
            }
        }

        test("round trip encodeString/decodeToString") {
            const text = "The quick brown fox jumps over the lazy dog 1234567890!@#$%^&*()"
            const encoded = Base64.encodeString(text)
            const decoded = Base64.decodeToString(encoded)
            Assert.equal(decoded, text)
        }

        test("encodeBuffer with empty buffer") {
            const buffer = new DirectBuffer(0)
            const result = Base64.encodeBuffer(buffer)
            Assert.equal(result, "")
        }

        test("encodeBuffer with basic bytes") {
            const buffer = new DirectBuffer(3)
            buffer.writeInt8(0, 77)  // 'M'
            buffer.writeInt8(1, 97)   // 'a'
            buffer.writeInt8(2, 110)  // 'n'
            const result = Base64.encodeBuffer(buffer)
            Assert.equal(result, "TWFu")
        }

        test("round trip encodeBuffer/decodeToBuffer") {
            const size = 100
            const original = new DirectBuffer(size)
            for (let i: int = 0; i < size; i++) {
                original.writeInt8(i, (i * 3).toByte())
            }
            const encoded = Base64.encodeBuffer(original)
            const decoded = Base64.decodeToBuffer(encoded)
            Assert.equal(decoded.length(), size)
            for (let i: int = 0; i < size; i++) {
                Assert.equal(decoded.readInt8(i), original.readInt8(i))
            }
            original.close()
            decoded.close()
        }

        test("encodeBuffer matches encode for same data") {
            const size = 50
            const fixedArray = new ValueArray<byte>(size)
            const buffer = new DirectBuffer(size)
            for (let i: int = 0; i < size; i++) {
                const val = (i * 7).toByte()
                fixedArray[i] = val
                buffer.writeInt8(i, val)
            }
            const encodedFromFixed = Base64.encode(fixedArray)
            const encodedFromBuffer = Base64.encodeBuffer(buffer)
            Assert.equal(encodedFromBuffer, encodedFromFixed)
            buffer.close()
        }
    }
}
