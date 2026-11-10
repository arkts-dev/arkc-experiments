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

import { Assert } from "@koalaui/harness"
import {
    AestheticAxis,
    AestheticViolation,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    MeasuredBox,
    spearmanRankCorrelation
} from "arktsx.aesthetics"

/**
 * Validity, not just determinism: the composite must rank screens the way a
 * human would. Each pair here is the *same* content at a worse level of craft,
 * so the ordering is unambiguous — a clean grid beats a jittered one, and both
 * beat a screen whose elements overlap. The negative controls lock in the
 * sparse/1-D fixes: a lone text or a single-column list is "fine but sparse",
 * not "asymmetric/unbalanced", so those axes stay unassessed.
 */

const SCREEN_W: double = 200.0
const SCREEN_H: double = 200.0
const STEPS: double[] = [4, 8, 12, 16, 24, 32]

function card(id: string, x: double, y: double, w: double, h: double): MeasuredBox {
    return new MeasuredBox(
        id, "Card", `root/${id}`, "root", x, y, w, h, true, false, "", "",
        "#111111", "#D0D0DA", 0.0
    )
}

function text(id: string, x: double, y: double, w: double, h: double, contrast: double): MeasuredBox {
    return new MeasuredBox(
        id, "Text", `root/${id}`, "root", x, y, w, h, true, true, `text of ${id}`,
        `text of ${id}`, "#000000", "#FFFFFF", contrast
    )
}

/** A centered 2×2 card grid — every edge aligned, every gap on the 16px step. */
function cleanGrid(): MeasuredBox[] {
    return [
        card("a", 52, 52, 40, 40),
        card("b", 108, 52, 40, 40),
        card("c", 52, 108, 40, 40),
        card("d", 108, 108, 40, 40)
    ]
}

/** The same grid, jittered off the lattice (misaligned edges, off-grid gaps). */
function jitteredGrid(): MeasuredBox[] {
    return [
        card("a", 55, 50, 40, 40),
        card("b", 111, 55, 40, 40),
        card("c", 49, 107, 40, 40),
        card("d", 105, 105, 40, 40)
    ]
}

/** Two low-contrast text boxes that partially overlap — unambiguously broken. */
function overlappingText(): MeasuredBox[] {
    return [
        text("t1", 40, 40, 60, 60, 2.0),
        text("t2", 80, 80, 60, 60, 2.0)
    ]
}

function cascadeL0(): AestheticsCascade {
    const config = new CascadeConfig()
    config.runL1 = false
    config.runL2 = false
    config.runL3 = false
    return new AestheticsCascade(undefined, config)
}

function input(screenId: string, boxes: MeasuredBox[], w: double = SCREEN_W, h: double = SCREEN_H): CascadeInput {
    const result = new CascadeInput(screenId)
    result.boxes = boxes
    result.screenW = w
    result.screenH = h
    result.spacingSteps = STEPS
    return result
}

function hasRule(violations: AestheticViolation[], rule: string): boolean {
    for (let i = 0; i < violations.length; i++) {
        if (violations[i].rule === rule) return true
    }
    return false
}

export async function main(): Promise<void> {
    console.log("[TEST] Testing metric validity (human-ranked)...")

    const cascade = cascadeL0()
    const clean = await cascade.assess(input("clean", cleanGrid()))
    const jittered = await cascade.assess(input("jittered", jitteredGrid()))
    const overlapping = await cascade.assess(input("overlapping", overlappingText()))

    // A clean grid is ranked strictly better than the same content jittered.
    Assert.equal(clean.gatesTripped.length, 0)
    Assert.equal(jittered.gatesTripped.length, 0)
    Assert.isTrue(clean.composite > jittered.composite,
        `clean ${clean.composite.toFixed(2)} should beat jittered ${jittered.composite.toFixed(2)}`)
    Assert.isTrue(clean.scoreFor(AestheticAxis.ALIGNMENT) > jittered.scoreFor(AestheticAxis.ALIGNMENT))
    // Spacing is NOT asserted here: a 2×2 grid leaves the adjacency-based gap
    // detector unassessed (-1) on both screens, so the composite — which masks
    // unassessed axes — is the meaningful ranking. Spacing validity is covered
    // directly in metrics.test.ets.

    // Overlapping elements trip a gate and rank below both crafted screens.
    Assert.isTrue(overlapping.gatesTripped.length > 0, "overlapping text must trip a gate")
    Assert.isTrue(clean.composite > overlapping.composite)
    Assert.isTrue(jittered.composite > overlapping.composite)

    // The composite ordering correlates with the human ordering.
    const human: double[] = [3.0, 2.0, 1.0]
    const metric: double[] = [clean.composite, jittered.composite, overlapping.composite]
    const spearman = spearmanRankCorrelation(human, metric)
    Assert.isTrue(spearman > 0.8, `spearman ${spearman} should be > 0.8`)

    // Negative controls: sparse / 1-D layouts are not "broken", they are
    // simply outside the domain of the 2-D composition axes.
    const single = await cascade.assess(input("single", [text("t", 16, 16, 200, 24, 10.0)], 360, 800))
    const list = await cascade.assess(input("list", [
        card("a", 16, 16, 100, 20),
        card("b", 16, 44, 100, 20),
        card("c", 16, 72, 100, 20)
    ], 200, 100))

    Assert.equal(single.scoreFor(AestheticAxis.SYMMETRY), -1.0)
    Assert.equal(single.scoreFor(AestheticAxis.BALANCE), -1.0)
    Assert.equal(single.scoreFor(AestheticAxis.SPACING), -1.0)
    Assert.isTrue(!hasRule(single.violations, "mirror-symmetry"), "lone text must not be called asymmetric")
    Assert.isTrue(!hasRule(single.violations, "ngo-balance"), "lone text must not be called unbalanced")
    Assert.isTrue(!hasRule(single.violations, "spacing-on-grid"), "lone text must not trip spacing")

    Assert.equal(list.scoreFor(AestheticAxis.SYMMETRY), -1.0)
    Assert.equal(list.scoreFor(AestheticAxis.BALANCE), -1.0)
    Assert.equal(list.scoreFor(AestheticAxis.SPACING), 1.0)
    Assert.isTrue(!hasRule(list.violations, "mirror-symmetry"), "a single column is not asymmetric")
    Assert.isTrue(!hasRule(list.violations, "ngo-balance"), "a single column is not unbalanced")

    cascade.dispose()
    console.log("[TEST] metric validity tests completed successfully")
}
