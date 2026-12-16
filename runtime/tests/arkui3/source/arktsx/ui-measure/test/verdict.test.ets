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
    AestheticViolation,
    featureVectorNames,
    JudgementReport,
    repairPrompt,
} from "arktsx.aesthetics"
import { MeasureVerdict, STATUS_OK, sortedSuggestions, summarizeVerdict, verdictToJSON } from "../lib/verdict"

function violation(
    componentId: string,
    severity: AestheticSeverity,
    rule: string,
    directive: string
): AestheticViolation {
    return new AestheticViolation(
        componentId, AestheticAxis.SPACING, severity, rule,
        `observed ${componentId}`, "within 1px of a theme step", directive)
}

/** A judgement with mixed severities and two axes assessed. */
function syntheticReport(): JudgementReport {
    const axes = new Map<string, double>()
    const names = featureVectorNames()
    for (let i = 0; i < names.length; i++) axes.set(names[i], -1.0)
    axes.set("alignment", 1.0)
    axes.set("spacing", 0.5)
    const violations: AestheticViolation[] = [
        violation("c-warn-1", AestheticSeverity.WARN, "spacing-on-grid", "warn one"),
        violation("c-info-1", AestheticSeverity.INFO, "token-override", "info one"),
        violation("c-gate-1", AestheticSeverity.GATE, "wcag-contrast", "gate one"),
        violation("c-warn-2", AestheticSeverity.WARN, "spacing-on-grid", "warn two"),
    ]
    const layers = new Map<string, string>()
    layers.set("l0", "ran")
    layers.set("l1", "ran")
    layers.set("l2", "skipped")
    layers.set("l3", "skipped")
    return new JudgementReport(
        "synthetic", "US — bold hierarchy", axes, violations, [], "", 0,
        -1.0, -1.0, -1.0, ["wcag-contrast on c-gate-1"], 0.75, layers)
}

export function main(): void {
    suite("Measure verdict") {
        test("suggestions sort most severe first, stable within a severity") {
            const sorted = sortedSuggestions(syntheticReport())
            Assert.equal(sorted.length, 4)
            // both record types carry .severity — no narrowing needed
            // @SuppressWarnings("union-property")
            Assert.equal(sorted[0].severity, AestheticSeverity.GATE)
            // @SuppressWarnings("union-property")
            Assert.equal(sorted[1].severity, AestheticSeverity.WARN)
            // @SuppressWarnings("union-property")
            Assert.equal(sorted[2].severity, AestheticSeverity.WARN)
            // @SuppressWarnings("union-property")
            Assert.equal(sorted[3].severity, AestheticSeverity.INFO)
        }
        test("verdict JSON carries the schema, the vector, the score block and the text dialect") {
            const verdict = new MeasureVerdict(
                "01-buttons", "us", "light", STATUS_OK, "", syntheticReport(),
                "out/01-buttons.png", "out/01-buttons.tree.json")
            const parsed = JSON.parseJsonElement(verdictToJSON(verdict))
            Assert.equal(parsed.tryGetElement("schema")!.asString(), "ui-measure-verdict/1")
            Assert.equal(parsed.tryGetElement("case")!.asString(), "01-buttons")
            Assert.equal(parsed.tryGetElement("status")!.asString(), "OK")
            const vector = parsed.tryGetElement("featureVector")!
            Assert.equal(vector.tryGetElement("names")!.asArray().length, featureVectorNames().length)
            // alignment (index 0) assessed -> mask 1; typography unassessed -> mask 0
            const mask = vector.tryGetElement("mask")!.asArray()
            Assert.equal(mask[0].tryAsLong(), 1)
            const typographyIndex = featureVectorNames().indexOf("typography")
            Assert.equal(mask[typographyIndex].tryAsLong(), 0)
            const overall = parsed.tryGetElement("overall")!
            Assert.isTrue(overall.tryGetElement("composite")!.tryAsDouble()! >= 0.0)
            Assert.isTrue(overall.tryGetElement("regionalComposites")!.tryGetElement("us") !== undefined)
            const suggestions = parsed.tryGetElement("suggestions")!.asArray()
            Assert.equal(suggestions.length, 4)
            Assert.equal(suggestions[0].tryGetElement("severity")!.asString(), "gate")
            Assert.equal(suggestions[0].tryGetElement("directive")!.asString(), "gate one")
            const gates = parsed.tryGetElement("gates")!.asArray()
            Assert.equal(gates.length, 1)
            Assert.isTrue(gates[0].asString().indexOf("wcag-contrast") >= 0)
            // the text dialect is repairPrompt verbatim — one source of truth
            Assert.equal(
                parsed.tryGetElement("suggestionsText")!.asString(),
                repairPrompt(syntheticReport()))
        }
        test("status-only verdict (PARSE_ERROR) still emits the full schema shape") {
            const verdict = new MeasureVerdict(
                "broken", "us", "light", "PARSE_ERROR", "read: gone",
                undefined, "out/broken.png", "out/broken.tree.json")
            const parsed = JSON.parseJsonElement(verdictToJSON(verdict))
            Assert.equal(parsed.tryGetElement("status")!.asString(), "PARSE_ERROR")
            Assert.equal(parsed.tryGetElement("reason")!.asString(), "read: gone")
            const vector = parsed.tryGetElement("featureVector")!
            Assert.equal(vector.tryGetElement("values")!.asArray().length, featureVectorNames().length)
            Assert.equal(parsed.tryGetElement("suggestions")!.asArray().length, 0)
        }
        test("human summary names the case, the composite and the top suggestions") {
            const verdict = new MeasureVerdict(
                "01-buttons", "us", "light", STATUS_OK, "", syntheticReport(),
                "out/01-buttons.png", "out/01-buttons.tree.json")
            const summary = summarizeVerdict(verdict)
            Assert.isTrue(summary.indexOf("01-buttons") >= 0)
            Assert.isTrue(summary.indexOf("gate one") >= 0)
            Assert.isTrue(summary.indexOf("composite") >= 0)
        }
    }
}
