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
    backgroundKindToString,
    formatStatValue,
    parseBackgroundKind,
    parseStatValue,
    PresoBackgroundKind,
} from "../lib/index"

// Pure parse/format helpers — the shader/gradient backdrops render live, so the
// unit surface is the name round-trip and the count-up number splitting.

export function main(): void {
    suite("preso backgrounds + count-up helpers", () => {
        test("parseBackgroundKind maps names and rejects unknown ones", () => {
            Assert.equal(parseBackgroundKind("none"), PresoBackgroundKind.None)
            Assert.equal(parseBackgroundKind("gradient"), PresoBackgroundKind.Gradient)
            Assert.equal(parseBackgroundKind("aurora"), PresoBackgroundKind.Aurora)
            Assert.equal(parseBackgroundKind("fluid"), PresoBackgroundKind.Fluid)
            let threw = false
            try {
                parseBackgroundKind("sparkles")
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw)
        })

        test("backgroundKindToString renders wire names (blank for none)", () => {
            Assert.equal(backgroundKindToString(PresoBackgroundKind.None), "")
            Assert.equal(backgroundKindToString(PresoBackgroundKind.Gradient), "gradient")
            Assert.equal(backgroundKindToString(PresoBackgroundKind.Aurora), "aurora")
            Assert.equal(backgroundKindToString(PresoBackgroundKind.Fluid), "fluid")
        })

        test("parseStatValue splits value, suffix, and precision", () => {
            const pct = parseStatValue("92%")
            Assert.isTrue(pct.value == 92.0)
            Assert.equal(pct.suffix, "%")
            Assert.equal(pct.decimals, 0)

            const grouped = parseStatValue("1,234")
            Assert.isTrue(grouped.value == 1234.0)
            Assert.equal(grouped.suffix, "")
            Assert.equal(grouped.decimals, 0)

            const decimal = parseStatValue("3.5x")
            Assert.isTrue(decimal.value == 3.5)
            Assert.equal(decimal.suffix, "x")
            Assert.equal(decimal.decimals, 1)
        })

        test("formatStatValue groups thousands and appends the suffix", () => {
            Assert.equal(formatStatValue(1234.0, 0, ""), "1,234")
            Assert.equal(formatStatValue(92.0, 0, "%"), "92%")
            Assert.equal(formatStatValue(3.5, 1, "x"), "3.5x")
            Assert.equal(formatStatValue(1000000.0, 0, "+"), "1,000,000+")
        })
    })
}
