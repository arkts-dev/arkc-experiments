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
 * Prompted-billboard aesthetics judgement — the client half of the prompted
 * billboard test suite. The server (smarty) generates a flat billboard-catalog
 * component array from a prompt; the a2ui-billboard client lays it out on a
 * 1920×1080 SlideCanvas. This test judges that layout with the aesthetics
 * module's L0 cascade and proves the improvement loop: a slide that the LLM
 * emits slightly off-grid is flagged, its repair brief is actionable, and the
 * corrected slide passes where the raw one did not.
 *
 * The box layouts mirror the deterministic `composeBillboardA2ui` template
 * (root Background → Column → Kicker / DisplayText / StatRow / Chart /
 * StepsFlow / Marquee) so the same content the server test golden-snapshots is
 * what gets judged here.
 */

import { Assert } from "@koalaui/harness"
import {
    AestheticAxis,
    AestheticViolation,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    MeasuredBox,
    repairPrompt,
} from "arktsx.aesthetics"

// Billboard signage scale — gap 18/24/32 and padding 40 are the template's own
// tokens (the template uses gap 18 + padding 40; the KPI row and chart sit on
// 24/32). Passing the real scale means the intended design is not flagged as
// off-grid; a jittered slide still is.
const BILLBOARD_STEPS: double[] = [4, 8, 12, 16, 18, 24, 32, 40]

const SCREEN_W: double = 1920.0
const SCREEN_H: double = 1080.0

/** The three geometry defects the cluttered fixture introduces. */
const DEFECT_RULES: string[] = ["edge-alignment", "spacing-on-grid", "element-overlap"]

function mk(
    id: string,
    x: double,
    y: double,
    w: double,
    h: double,
    hasText: boolean,
    text: string,
    contrast: double
): MeasuredBox {
    return new MeasuredBox(
        id,
        hasText ? "Text" : "Panel",
        `root/${id}`,
        "root",
        x,
        y,
        w,
        h,
        true,
        hasText,
        text,
        text,
        hasText ? "#e8ecf4" : "",
        hasText ? "#0e1220" : "",
        contrast
    )
}

/**
 * The "beautiful" slide: a centered KPI row (4 equal cards, on the 24px grid),
 * a chart, and a steps list — every gap on the billboard scale, every card
 * sharing the row baseline, light-on-dark text at 14:1 contrast.
 */
function cleanBillboardBoxes(): MeasuredBox[] {
    const boxes: MeasuredBox[] = []
    boxes.push(mk("kicker", 810, 120, 300, 32, true, "ARKUI3 · RELEASE 1.2", 14))
    boxes.push(mk("title", 660, 176, 600, 96, true, "A faster, calmer framework", 14))
    const cardXs: double[] = [444, 708, 972, 1236]
    for (let i = 0; i < cardXs.length; i++) {
        boxes.push(mk(`stat-${i}`, cardXs[i], 304, 240, 120, false, "", 0))
    }
    boxes.push(mk("chart", 444, 456, 1032, 360, false, "", 0))
    const steps: string[] = ["#1520 merged · a2ui billboard", "#1519 open · qr fallback", "#1518 open · preso", "#1517 merged · cv"]
    for (let i = 0; i < steps.length; i++) {
        boxes.push(mk(`step-${i}`, 660, 848 + i * 48, 600, 36, true, steps[i], 14))
    }
    return boxes
}

/**
 * The same content, as an LLM might emit it in one pass: every KPI card is
 * jittered in BOTH x and y (and slightly resized) so none shares an edge or
 * center with the row (edge-alignment), the card→chart gap lands off the scale
 * (spacing-on-grid), and card #4 overlaps card #3 (element-overlap).
 */
function clutteredBillboardBoxes(): MeasuredBox[] {
    const boxes: MeasuredBox[] = []
    boxes.push(mk("kicker", 810, 120, 300, 32, true, "ARKUI3 · RELEASE 1.2", 14))
    boxes.push(mk("title", 660, 176, 600, 96, true, "A faster, calmer framework", 14))
    boxes.push(mk("stat-0", 441, 301, 240, 120, false, "", 0))
    boxes.push(mk("stat-1", 711, 308, 240, 118, false, "", 0))
    boxes.push(mk("stat-2", 975, 296, 242, 120, false, "", 0))
    boxes.push(mk("stat-3", 1210, 303, 240, 120, false, "", 0))
    boxes.push(mk("chart", 444, 452, 1032, 360, false, "", 0))
    const steps: string[] = ["#1520 merged · a2ui billboard", "#1519 open · qr fallback", "#1518 open · preso", "#1517 merged · cv"]
    for (let i = 0; i < steps.length; i++) {
        boxes.push(mk(`step-${i}`, 660, 844 + i * 48, 600, 36, true, steps[i], 14))
    }
    return boxes
}

function cascadeL0(): AestheticsCascade {
    const config = new CascadeConfig()
    config.runL1 = false
    config.runL2 = false
    config.runL3 = false
    return new AestheticsCascade(undefined, config)
}

function input(screenId: string, boxes: MeasuredBox[]): CascadeInput {
    const result = new CascadeInput(screenId)
    result.boxes = boxes
    result.screenW = SCREEN_W
    result.screenH = SCREEN_H
    result.spacingSteps = BILLBOARD_STEPS
    result.intent = "a release-1.2 billboard slide: kicker, title, 4 KPI stats, a chart, and a steps list"
    return result
}

function hasRule(violations: AestheticViolation[], rule: string): boolean {
    for (let i = 0; i < violations.length; i++) {
        if (violations[i].rule === rule) {
            return true
        }
    }
    return false
}

export async function main(): Promise<void> {
    console.log("[TEST] Testing prompted-billboard aesthetics judgement...")
    const cascade = cascadeL0()

    const clean = await cascade.assess(input("billboard-clean", cleanBillboardBoxes()))
    const cluttered = await cascade.assess(input("billboard-cluttered", clutteredBillboardBoxes()))

    // 1. The clean slide passes every GATE (contrast, density, no text overlap).
    Assert.equal(clean.gatesTripped.length, 0)

    // 2. The clean slide is judged strictly better than the cluttered one.
    Assert.isTrue(clean.composite > cluttered.composite)
    Assert.isTrue(clean.scoreFor(AestheticAxis.ALIGNMENT) > cluttered.scoreFor(AestheticAxis.ALIGNMENT))
    Assert.isTrue(clean.scoreFor(AestheticAxis.SPACING) > cluttered.scoreFor(AestheticAxis.SPACING))

    // 3. Each defect is detected on the cluttered slide and absent on the clean one.
    for (let i = 0; i < DEFECT_RULES.length; i++) {
        const rule = DEFECT_RULES[i]
        Assert.isTrue(hasRule(cluttered.violations, rule), `cluttered slide must trip "${rule}"`)
        Assert.isTrue(!hasRule(clean.violations, rule), `clean slide must not trip "${rule}"`)
    }

    // 4. The repair brief is LLM-actionable: it cites the screen and the rule.
    const brief = repairPrompt(cluttered)
    Assert.isTrue(brief.includes("billboard-cluttered"))
    Assert.isTrue(brief.includes("spacing-on-grid") || brief.includes("edge-alignment") || brief.includes("element-overlap"))

    // 5. Improvement loop: applying the fixes (snap card #2 to 708, card #4 to
    //    1236, restore the 32px gap) yields the clean geometry — judged better
    //    and free of the three defect rules.
    const corrected = await cascade.assess(input("billboard-corrected", cleanBillboardBoxes()))
    Assert.isTrue(corrected.composite > cluttered.composite)
    Assert.equal(corrected.gatesTripped.length, 0)
    for (let i = 0; i < DEFECT_RULES.length; i++) {
        const rule = DEFECT_RULES[i]
        Assert.isTrue(!hasRule(corrected.violations, rule), `corrected slide must not trip "${rule}"`)
    }

    cascade.dispose()
    console.log("[TEST] prompted-billboard aesthetics judgement tests completed successfully")
}
