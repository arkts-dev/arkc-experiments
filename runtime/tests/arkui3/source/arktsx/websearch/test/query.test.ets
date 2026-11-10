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
import { utf8PercentEncode, buildQuery } from "arktsx.websearch"

export function main(): void {
    suite("utf8PercentEncode", () => {
        test("cyrillic query is encoded as UTF-8 bytes", () => {
            Assert.strictEqual(utf8PercentEncode("кошка"), "%D0%BA%D0%BE%D1%88%D0%BA%D0%B0")
        })

        test("unreserved ascii passes through", () => {
            Assert.strictEqual(utf8PercentEncode("abcXYZ019-._~"), "abcXYZ019-._~")
        })

        test("reserved ascii is percent-encoded", () => {
            Assert.strictEqual(utf8PercentEncode(" "), "%20")
            Assert.strictEqual(utf8PercentEncode("+"), "%2B")
            Assert.strictEqual(utf8PercentEncode("a&b=c"), "a%26b%3Dc")
        })

        test("multi-byte and astral code points", () => {
            Assert.strictEqual(utf8PercentEncode("€"), "%E2%82%AC")
            Assert.strictEqual(utf8PercentEncode("😀"), "%F0%9F%98%80")
        })

        test("empty string encodes to empty", () => {
            Assert.strictEqual(utf8PercentEncode(""), "")
        })
    })

    suite("buildQuery", () => {
        test("joins non-empty pairs with ampersand", () => {
            Assert.strictEqual(buildQuery(["key=K", "q=a%20b"]), "key=K&q=a%20b")
        })

        test("skips empty entries", () => {
            Assert.strictEqual(buildQuery(["key=K", "", "q=x"]), "key=K&q=x")
            Assert.strictEqual(buildQuery([]), "")
        })
    })
}
