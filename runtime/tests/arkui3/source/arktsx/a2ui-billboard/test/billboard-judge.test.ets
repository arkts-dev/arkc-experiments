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

/**
 * Judge-feedback filtering: the walker's text-contrast and gap findings are
 * temporarily ignored (suspected false positives on the animated signage
 * backdrops and intrinsic catalog gaps), so the repair prompt smarty
 * regenerates from carries only the actionable rules. See
 * isIgnoredAestheticRule in billboardApp.ets.
 */
import { Assert } from "@koalaui/harness"
import { AestheticAxis, AestheticSeverity, AestheticViolation, JudgementReport, repairPrompt } from "arktsx.aesthetics"
import { reportWithoutIgnoredRules } from "../lib/billboardApp"

function violation(rule: string, axis: AestheticAxis): AestheticViolation {
    return new AestheticViolation("Root/Text[1]", axis, AestheticSeverity.WARN, rule, "observed", "expected", "directive")
}

function reportWith(violations: AestheticViolation[]): JudgementReport {
    return new JudgementReport(
        "billboard-channel",
        "US",
        new Map<string, double>(),
        violations,
        [],
        "",
        0,
        -1.0,
        -1.0,
        -1.0,
        [],
        -1.0,
        new Map<string, string>()
    )
}

export function testJudgeFeedbackDropsContrastAndGapRules(): void {
    const report = reportWith([
        violation("wcag-contrast", AestheticAxis.CONTRAST),
        violation("spacing-on-grid", AestheticAxis.SPACING),
    ])
    const actionable = reportWithoutIgnoredRules(report)
    Assert.equal(actionable.violations.length, 0)
    Assert.equal(actionable.judgeFindings.length, 0)
}

export function testJudgeFeedbackKeepsActionableRules(): void {
    const report = reportWith([
        violation("wcag-contrast", AestheticAxis.CONTRAST),
        violation("density-band", AestheticAxis.DENSITY),
        violation("mirror-symmetry", AestheticAxis.SYMMETRY),
    ])
    const actionable = reportWithoutIgnoredRules(report)
    Assert.equal(actionable.violations.length, 2)
    const prompt = repairPrompt(actionable)
    Assert.equal(prompt.includes("wcag-contrast"), false)
    Assert.equal(prompt.includes("density-band"), true)
    Assert.equal(prompt.includes("mirror-symmetry"), true)
}

export function main(): void {
    testJudgeFeedbackDropsContrastAndGapRules()
    testJudgeFeedbackKeepsActionableRules()
}
