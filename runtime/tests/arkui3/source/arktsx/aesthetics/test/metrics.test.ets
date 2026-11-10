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

import {
    AestheticAxis,
    AestheticSeverity,
    AestheticThresholds,
    AestheticViolation,
    assessBoxes,
    MeasuredBox,
    reportFromGeometry,
    reportToJSON
} from "arktsx.aesthetics"

const STEPS: double[] = [4, 8, 12, 16, 24, 32]

function box(id: string, x: double, y: double, w: double, h: double): MeasuredBox {
    return new MeasuredBox(
        id,
        "Text",
        `Root/${id}`,
        "Root",
        x,
        y,
        w,
        h,
        true,
        false,
        "",
        "",
        "",
        "",
        0
    )
}

function textBox(id: string, x: double, y: double, w: double, h: double, contrast: double): MeasuredBox {
    return new MeasuredBox(
        id,
        "Text",
        `Root/${id}`,
        "Root",
        x,
        y,
        w,
        h,
        true,
        true,
        `text of ${id}`,
        `text of ${id}`,
        "#000000",
        "#ffffff",
        contrast
    )
}

function assertNear(actual: double, expected: double, label: string): void {
    if (Math.abs(actual - expected) > 0.01) {
        throw new Error(`${label}: expected ${expected}, got ${actual}`)
    }
}

function assertEqual(actual: int, expected: int, label: string): void {
    if (actual !== expected) {
        throw new Error(`${label}: expected ${expected}, got ${actual}`)
    }
}

function countViolations(rule: string, violations: AestheticViolation[]): int {
    let count = 0
    for (let i = 0; i < violations.length; i++) {
        if (violations[i].rule === rule) count++
    }
    return count
}

function statOrZero(value: int | undefined): int {
    if (value === undefined) return 0
    return value
}

export function main(): void {
    console.log("[TEST] Testing aesthetics metrics...")

    // --- Alignment: two stacked boxes share the left edge, one is 3px off ---
    const aligned: MeasuredBox[] = [
        box("a", 0, 0, 40, 20),
        box("b", 0, 28, 40, 20),
        box("c", 3, 56, 40, 20)
    ]
    const r1 = assessBoxes(aligned, 100, 100, STEPS)
    assertNear(r1.alignment, 2.0 / 3.0, "alignment.score")
    assertEqual(countViolations("edge-alignment", r1.violations), 1, "alignment.violations")
    assertNear(r1.spacing, 1.0, "aligned spacing (gaps of 8)")
    assertEqual(statOrZero(r1.stats.get("gaps")), 2, "alignment.gaps")
    const unaligned = r1.violations[0]
    if (unaligned.componentId !== "c") {
        throw new Error(`alignment violation should cite "c", got "${unaligned.componentId}"`)
    }

    // --- Spacing: a vertical gap of 6.5px is off the theme grid ---
    const gapped: MeasuredBox[] = [
        box("a", 0, 0, 40, 20),
        box("b", 0, 26.5, 40, 20)
    ]
    const r2 = assessBoxes(gapped, 100, 100, STEPS)
    assertNear(r2.spacing, 0.0, "spacing.score")
    assertEqual(countViolations("spacing-on-grid", r2.violations), 1, "spacing.violations")
    const gapViolation = r2.violations[0]
    if (gapViolation.directive.indexOf("8px") < 0) {
        throw new Error(`spacing directive should suggest the 8px step: "${gapViolation.directive}"`)
    }

    // --- Contrast: one passes, one warns, one gates ---
    const contrasted: MeasuredBox[] = [
        textBox("t1", 0, 0, 100, 20, 4.6),
        textBox("t2", 0, 28, 100, 20, 4.0),
        textBox("t3", 0, 56, 100, 20, 2.0)
    ]
    const r3 = assessBoxes(contrasted, 100, 100, STEPS)
    assertNear(r3.contrast, 1.0 / 3.0, "contrast.score")
    let gates = 0
    let warns = 0
    for (let i = 0; i < r3.violations.length; i++) {
        if (r3.violations[i].rule !== "wcag-contrast") continue
        if (r3.violations[i].severity === AestheticSeverity.GATE) gates++
        if (r3.violations[i].severity === AestheticSeverity.WARN) warns++
    }
    assertEqual(gates, 1, "contrast.gates")
    assertEqual(warns, 1, "contrast.warns")
    assertEqual(statOrZero(r3.stats.get("contrastPairs")), 3, "contrast.pairs")

    // --- Density: an effectively empty screen gates, a crowded screen warns ---
    const empty: MeasuredBox[] = [
        new MeasuredBox("Root", "Component", "Root", "", 0, 0, 100, 100, true, false, "", "", "", "", 0)
    ]
    const r4 = assessBoxes(empty, 100, 100, STEPS)
    assertNear(r4.density, 0.0, "empty.density")
    assertEqual(countViolations("empty-screen", r4.violations), 1, "empty.gate")
    assertNear(r4.balance, -1.0, "empty.balance.unassessed")

    const crowded: MeasuredBox[] = [
        box("q1", 0, 0, 45, 45),
        box("q2", 50, 0, 45, 45),
        box("q3", 0, 50, 45, 45),
        box("q4", 50, 50, 45, 45)
    ]
    const r5 = assessBoxes(crowded, 100, 100, STEPS)
    // coverage 0.81 -> score = 1 - (0.81 - 0.45) / (1 - 0.45) = 0.345
    assertNear(r5.density, 1 - (0.81 - AestheticThresholds.DENSITY_HIGH) / (1 - AestheticThresholds.DENSITY_HIGH), "crowded.density")
    assertEqual(countViolations("density-band", r5.violations), 1, "crowded.warn")

    // --- Balance: content confined to a half leaves balance unassessed; spread scores 1 ---
    const heavy: MeasuredBox[] = [box("a", 0, 0, 40, 40), box("b", 5, 45, 10, 10)]
    const r6 = assessBoxes(heavy, 100, 100, STEPS)
    assertNear(r6.balance, -1.0, "heavy.balance.unassessed")

    const spread: MeasuredBox[] = [
        box("a", 5, 5, 40, 40),
        box("b", 55, 5, 40, 40),
        box("c", 5, 55, 40, 40),
        box("d", 55, 55, 40, 40)
    ]
    const r7 = assessBoxes(spread, 100, 100, STEPS)
    assertNear(r7.balance, 1.0, "spread.balance")

    // --- Overlap: partially overlapping unrelated siblings warn ---
    const overlapped: MeasuredBox[] = [box("a", 0, 0, 50, 50), box("b", 40, 40, 50, 50)]
    const r8 = assessBoxes(overlapped, 100, 100, STEPS)
    assertEqual(statOrZero(r8.stats.get("overlaps")), 1, "overlap.count")
    assertEqual(countViolations("element-overlap", r8.violations), 1, "overlap.violations")

    // --- Negative controls: sparse / 1-D / distributed layouts are unassessed ---
    // A single left-aligned text is neither asymmetric nor unbalanced — it is
    // simply sparse, so the 2-D composition axes stay unassessed.
    const single: MeasuredBox[] = [box("t", 16, 16, 200, 24)]
    const r9 = assessBoxes(single, 360, 800, STEPS)
    assertNear(r9.symmetry, -1.0, "single.symmetry.unassessed")
    assertNear(r9.balance, -1.0, "single.balance.unassessed")
    assertNear(r9.spacing, -1.0, "single.spacing.unassessed")

    // A left-aligned list is a single column: spacing is on-grid, symmetry and
    // balance are not scored.
    const list: MeasuredBox[] = [
        box("a", 16, 16, 100, 20),
        box("b", 16, 44, 100, 20),
        box("c", 16, 72, 100, 20)
    ]
    const r10 = assessBoxes(list, 200, 100, STEPS)
    assertNear(r10.symmetry, -1.0, "list.symmetry.unassessed")
    assertNear(r10.balance, -1.0, "list.balance.unassessed")
    assertNear(r10.spacing, 1.0, "list.spacing.on-grid")

    // Large equal gaps in a spread row are distribution, not off-grid spacing.
    const spreadRow: MeasuredBox[] = [
        box("a", 0, 16, 20, 20),
        box("b", 90, 16, 20, 20),
        box("c", 180, 16, 20, 20)
    ]
    const r11 = assessBoxes(spreadRow, 200, 100, STEPS)
    assertNear(r11.spacing, -1.0, "spreadRow.spacing.unassessed")
    assertEqual(countViolations("spacing-on-grid", r11.violations), 0, "spreadRow.no-spacing-violation")

    // --- Report assembly and JSON shape ---
    const report = reportFromGeometry("smoke", r1)
    assertNear(report.scoreFor(AestheticAxis.SPACING), 1.0, "report.spacing")
    assertNear(report.scoreFor(AestheticAxis.TYPOGRAPHY), -1.0, "report.typography.unassessed")
    const json = reportToJSON(report)
    if (json.indexOf("\"screenId\": \"smoke\"") < 0) throw new Error("report JSON missing screenId")
    if (json.indexOf("\"axes\"") < 0) throw new Error("report JSON missing axes")
    if (json.indexOf("\"violations\"") < 0) throw new Error("report JSON missing violations")

    console.log("[TEST] aesthetics metrics tests completed successfully")
}
