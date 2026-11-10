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
import {
    // encodeURIComponent,
    // decodeURIComponent,
    decodeURIComponentLenient,
} from "arktsx.io"

export function main(): void {
    suite("URI encoding/decoding") {
        test("decodeURIComponent handles empty string") {
            const result = decodeURIComponent("")
            Assert.equal(result, "")
        }

        test("decodeURIComponent decodes simple percent-encoded characters") {
            // %20 = space, %3D = '=', %26 = '&'
            const encoded = "hello%20world%3Dtest%26more"
            const result = decodeURIComponent(encoded)
            Assert.equal(result, "hello world=test&more")
        }

        test("decodeURIComponent leaves non-encoded characters unchanged") {
            const input = "abc123-._~!*'()"
            const result = decodeURIComponent(input)
            Assert.equal(result, input)
        }

        test("decodeURIComponent handles multiple percent-encoded sequences") {
            // %41 = 'A', %42 = 'B', %43 = 'C'
            const encoded = "%41%42%43"
            const result = decodeURIComponent(encoded)
            Assert.equal(result, "ABC")
        }

        test("decodeURIComponent handles mixed encoded and plain text") {
            const encoded = "test%20string%3Dvalue%26other"
            const result = decodeURIComponent(encoded)
            Assert.equal(result, "test string=value&other")
        }

        test("decodeURIComponentLenient handles invalid hex sequences") {
            // %2g is not valid hex (g is not hex digit)
            const encoded = "test%2g"
            console.log("[URI test] encoded: '" + encoded + "' length: " + encoded.length)
            const result = decodeURIComponentLenient(encoded)
            console.log("[URI test] result: '" + result + "' length: " + result.length)
            // Should leave invalid percent sequence as-is
            Assert.equal(result, "test%2g")
        }

        test("decodeURIComponentLenient handles incomplete percent sequence") {
            // % followed by only one character
            const encoded = "test%2"
            console.log("[URI test] encoded: '" + encoded + "' length: " + encoded.length)
            const result = decodeURIComponentLenient(encoded)
            console.log("[URI test] result: '" + result + "' length: " + result.length)
            // Should leave percent as literal (not enough hex digits)
            Assert.equal(result, "test%2")
        }

        test("decodeURIComponent throws on invalid hex sequences") {
            // %2g is not valid hex (g is not hex digit)
            const encoded = "test%2g"
            let threw = false
            try {
                decodeURIComponent(encoded)
            } catch (e) {
                threw = true
                // Should be URIError
                console.log("[URI test] caught error: " + e.toString())
            }
            Assert.isTrue(threw, "decodeURIComponent should throw on invalid hex")
        }

        test("decodeURIComponent throws on incomplete percent sequence") {
            // % followed by only one character
            const encoded = "test%2"
            let threw = false
            try {
                decodeURIComponent(encoded)
            } catch (e) {
                threw = true
                console.log("[URI test] caught error: " + e.toString())
            }
            Assert.isTrue(threw, "decodeURIComponent should throw on incomplete percent sequence")
        }

        test("encodeURIComponent handles empty string") {
            const result = encodeURIComponent("")
            Assert.equal(result, "")
        }

        test("encodeURIComponent encodes unsafe characters") {
            const input = "hello world=test&more"
            const result = encodeURIComponent(input)
            // space -> %20, = -> %3D, & -> %26
            Assert.equal(result, "hello%20world%3Dtest%26more")
        }

        test("encodeURIComponent leaves safe characters unchanged") {
            // Safe: A-Z, a-z, 0-9, '-', '_', '.', '~', '!', '*', ''', '(', ')'
            const input = "abc123-._~!*'()"
            const result = encodeURIComponent(input)
            Assert.equal(result, input)
        }

        test("encodeURIComponent encodes special characters") {
            const input = "test@example.com/path?query=value#section"
            const result = encodeURIComponent(input)
            // @ -> %40, . -> . (safe), / -> %2F, ? -> %3F, = -> %3D, # -> %23
            // Let's check it produces something encoded
            Assert.notEqual(result, input)
            Assert.isTrue(result.includes("%"))
        }

        test("encodeURIComponent produces uppercase hex digits") {
            const input = "hello world"
            const result = encodeURIComponent(input)
            // Should be "hello%20world" with uppercase hex
            Assert.equal(result, "hello%20world")
        }

        test("encodeURIComponent then decodeURIComponent returns original") {
            const original = "test string with @symbols&more"
            const encoded = encodeURIComponent(original)
            const decoded = decodeURIComponent(encoded)
            Assert.equal(decoded, original)
        }

        test("decodeURIComponent then encodeURIComponent may not return original for already encoded") {
            const encoded = "hello%20world"
            const decoded = decodeURIComponent(encoded)
            const reencoded = encodeURIComponent(decoded)
            // decoded is "hello world", reencoded is "hello%20world"
            Assert.equal(reencoded, encoded)
        }
    }
}
