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
import { parseEmphasis } from "../lib/index"

// parseEmphasis is the pure core of the 【…】 accent grammar; the scaffolds
// (RichText/EmphasizedText) only map its runs onto Text color and weight.

export function main(): void {
    suite("preso dense helpers", () => {
        test("parseEmphasis splits 【…】 spans into accent runs", () => {
            const runs = parseEmphasis("营收 【1,432 亿】 元")
            Assert.equal(runs.length, 3)
            Assert.equal(runs[0].text, "营收 ")
            Assert.isFalse(runs[0].accent)
            Assert.equal(runs[1].text, "1,432 亿")
            Assert.isTrue(runs[1].accent)
            Assert.equal(runs[2].text, " 元")
            Assert.isFalse(runs[2].accent)
        })

        test("parseEmphasis keeps stray brackets literal and skips empty spans", () => {
            // A closing bracket with no opener toggles nothing.
            const stray = parseEmphasis("a】b")
            Assert.equal(stray.length, 1)
            Assert.equal(stray[0].text, "a】b")
            Assert.isFalse(stray[0].accent)

            // Empty spans produce no runs; adjacent spans split cleanly.
            Assert.equal(parseEmphasis("【】").length, 0)
            const adjacent = parseEmphasis("【x】【y】")
            Assert.equal(adjacent.length, 2)
            Assert.equal(adjacent[0].text, "x")
            Assert.equal(adjacent[1].text, "y")

            // An unclosed span accents the rest of the line.
            const unclosed = parseEmphasis("a【b")
            Assert.equal(unclosed.length, 2)
            Assert.isTrue(unclosed[1].accent)
        })

        test("parseEmphasis returns one plain run for bracket-free text", () => {
            const plain = parseEmphasis("One executable ships the talk")
            Assert.equal(plain.length, 1)
            Assert.equal(plain[0].text, "One executable ships the talk")
            Assert.isFalse(plain[0].accent)
            Assert.equal(parseEmphasis("").length, 0)
        })
    })
}
