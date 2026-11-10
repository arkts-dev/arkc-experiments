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
import {
    AestheticAxis,
    AestheticSeverity,
    parseJudgeVerdict,
    parsePairwiseVerdict
} from "arktsx.aesthetics"

const IDS: string[] = ["card-1", "card-2", "title-1"]

export function main(): void {
    suite("Judge verdict parsing") {
        test("clean reply: axes normalized from 1..5 anchors, findings kept") {
            const content = "{\"axes\":{\"hierarchy\":5,\"alignment\":3,\"color\":2},"
                + "\"findings\":[{\"id\":\"card-1\",\"axis\":\"spacing\",\"severity\":\"warn\","
                + "\"rule\":\"gaps on grid\",\"observed\":\"gap 13px\",\"expected\":\"12px\","
                + "\"directive\":\"Set gap of card-1 to 12.\"}],\"summary\":\"decent\"}"
            const verdict = parseJudgeVerdict(content, IDS)
            Assert.equal(verdict.axes.get("hierarchy"), 1.0)
            Assert.equal(verdict.axes.get("alignment"), 0.5)
            Assert.equal(verdict.axes.get("color"), 0.25)
            Assert.equal(verdict.findings.length, 1)
            Assert.equal(verdict.findings[0].id, "card-1")
            Assert.equal(verdict.findings[0].axis, AestheticAxis.SPACING)
            Assert.equal(verdict.findings[0].severity, AestheticSeverity.WARN)
            Assert.equal(verdict.discardedFindings, 0)
        }
        test("markdown-fenced reply is unwrapped") {
            const content = "```json\n{\"axes\":{\"hierarchy\":4},\"findings\":[],\"summary\":\"\"}\n```"
            const verdict = parseJudgeVerdict(content, IDS)
            Assert.equal(verdict.axes.get("hierarchy"), 0.75)
        }
        test("findings citing unknown ids are discarded and counted") {
            const content = "{\"axes\":{\"hierarchy\":1},\"findings\":["
                + "{\"id\":\"nope-9\",\"axis\":\"color\",\"severity\":\"warn\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"darken by 15%\"},"
                + "{\"id\":\"title-1\",\"axis\":\"affordance\",\"severity\":\"gate\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"raise contrast to 4.5:1\"}],\"summary\":\"\"}"
            const verdict = parseJudgeVerdict(content, IDS)
            Assert.equal(verdict.findings.length, 1)
            Assert.equal(verdict.findings[0].id, "title-1")
            Assert.equal(verdict.discardedFindings, 1)
        }
        test("findings without a directive are discarded; unknown axis names fall back") {
            const content = "{\"axes\":{\"vibes\":5,\"balance\":2},\"findings\":["
                + "{\"id\":\"card-2\",\"axis\":\"nonsense\",\"severity\":\"info\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"\"}],\"summary\":\"\"}"
            const verdict = parseJudgeVerdict(content, IDS)
            Assert.isTrue(verdict.axes.get("vibes") === undefined)
            Assert.equal(verdict.axes.get("balance"), 0.25)
            Assert.equal(verdict.findings.length, 0)
            Assert.equal(verdict.discardedFindings, 1)
        }
        test("unquantified directives are discarded — no magnitude, no action") {
            const content = "{\"axes\":{\"hierarchy\":1},\"findings\":["
                + "{\"id\":\"card-1\",\"axis\":\"contrast\",\"severity\":\"warn\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"darken the text\"},"
                + "{\"id\":\"card-2\",\"axis\":\"spacing\",\"severity\":\"warn\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"improve the spacing\"},"
                + "{\"id\":\"title-1\",\"axis\":\"hierarchy\",\"severity\":\"info\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"enlarge the title by 20%\"}],\"summary\":\"\"}"
            const verdict = parseJudgeVerdict(content, IDS)
            Assert.equal(verdict.findings.length, 1)
            Assert.equal(verdict.findings[0].id, "title-1")
            Assert.equal(verdict.discardedFindings, 2)
        }
        test("no ids given keeps region-citing findings (pixel judging)") {
            const content = "{\"axes\":{\"hierarchy\":2},\"findings\":["
                + "{\"id\":\"top-left card\",\"axis\":\"spacing\",\"severity\":\"warn\",\"rule\":\"r\","
                + "\"observed\":\"o\",\"expected\":\"e\",\"directive\":\"raise the gap from 6px to 12px\"}],\"summary\":\"\"}"
            const verdict = parseJudgeVerdict(content, [])
            Assert.equal(verdict.findings.length, 1)
            Assert.equal(verdict.findings[0].id, "top-left card")
        }
        test("garbage with nothing citable throws") {
            let threw = false
            try {
                parseJudgeVerdict("the screen looks nice I guess", IDS)
            } catch (unusable) {
                threw = true
            }
            Assert.isTrue(threw)
        }
        test("pairwise winner maps back through the swapped order") {
            const straight = parsePairwiseVerdict("{\"winner\":\"a\",\"reason\":\"cleaner\"}", false)
            Assert.equal(straight.winner, "a")
            // Swapped presentation: the model's "b" (second image shown) was logical a.
            const swapped = parsePairwiseVerdict("{\"winner\":\"b\",\"reason\":\"cleaner\"}", true)
            Assert.equal(swapped.winner, "a")
            Assert.isTrue(swapped.orderSwapped)
            const tie = parsePairwiseVerdict("{\"winner\":\"tie\",\"reason\":\"same\"}", false)
            Assert.equal(tie.winner, "tie")
        }
    }
}
