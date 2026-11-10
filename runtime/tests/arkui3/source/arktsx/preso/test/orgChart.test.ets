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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    ApplicationContext,
    HeadlessTestOptions,
    HeadlessTestStep,
    runHeadlessTest,
} from "arktsx.ui"
import { Assert, suite, test } from "@koalaui/harness"
import {
    DENSE_HUAWEI_THEME,
    DenseOrgSlide,
    fitCardWidth,
    HUAWEI_THEME,
    measuredCardHeight,
    OrgChartSlide,
    OrgNode,
    orgFace,
    orgLevelHeights,
    orgSubtreeWidth,
    orgTypeScale,
    ProvideSlideTheme,
    registerHuaweiFonts,
    resolveOrgLayout,
    SlideTheme,
} from "../lib/index"

// The org chart's geometry is computed in plain functions rather than left to
// the flow layout (see lib/orgChart.ets), so the tree's shape is unit-testable
// and the two scaffolds render in their own headless apps — asserted via PNG +
// semantics goldens, like the other preso scaffolds.

const CARD_WIDTH = 200
const CARD_GAP = 12
const LEAD_WIDTH = 208

/** A two-line unit: four leaves under two lines, plus a support unit. */
const TEAM: OrgNode = {
    name: "Platform",
    role: "Static ArkTS",
    kind: "lead",
    metric: "18",
    children: [
        {
            name: "Runtime",
            role: "Runtime & Interop",
            children: [
                { name: "Memo", role: "Incremental engine", metric: "3" },
                { name: "Interop", role: "ANI bindings", metric: "2" },
            ],
        },
        {
            name: "UI",
            role: "UI Framework",
            children: [
                { name: "Components", role: "Widgets", metric: "3" },
                { name: "Theming", role: "Design tokens", metric: "2" },
            ],
        },
        { name: "Quality", role: "Quality & Engineering", kind: "support", metric: "2" },
    ],
}

/** The same team in the corporate role grammar: abbreviation chip + headcount. */
const PROJECT: OrgNode = {
    name: "Joint Project Team",
    role: "Delivery",
    kind: "lead",
    children: [
        { name: "Account", role: "Account Responsible", abbr: "AR", metric: "2" },
        { name: "Solution", role: "Solution Responsible", abbr: "SR", metric: "3" },
        { name: "Fulfillment", role: "Fulfillment Responsible", abbr: "FR", metric: "2" },
        { name: "Platform", role: "Platform Support", abbr: "PS", kind: "support", metric: "1" },
    ],
}

@memo
function OrgChartApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        DenseOrgSlide("Team structure", TEAM, "delivery and support lines", "Org", "01")
    }
}

@memo
function OrgRoleChartApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        OrgChartSlide("Project roles", PROJECT, "Project Team", "Abbreviations and headcount")
    }
}

function captureStep(name: string): HeadlessTestStep[] {
    return [
        {
            name: name,
            captureFrame: true,
            captureSemantics: true,
        },
    ]
}

function headlessOptions(testName: string): HeadlessTestOptions {
    return {
        testName: testName,
        frameWidth: 1280,
        frameHeight: 720,
        goldenDir: "test/golden",
        captureSemantics: true,
        fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
    }
}

/** The theme the face tests read, projected the way a slide does. */
function huaweiSlideTheme(): SlideTheme {
    return SlideTheme.fromTheme(HUAWEI_THEME)
}

// `main` is the name the generated test entry imports from every test file
// (`arkui3 test` aggregates them as `import { main as <file> } from ...`), so
// a suite exported under any other name is simply never run — the aggregator
// fails to compile before that, on the missing export.
export function main(): void {
    // The slides below are set in HUAWEI_THEME, whose family is "HarmonyOS Sans
    // SC". The harness registers a font file aliased to the *default* family,
    // which is a different thing: it does nothing for text that names this one.
    // The player and both exporters call this for exactly that reason, so the
    // headless runs have to as well — without it the family falls back to the
    // system sans and every golden recorded with the real face misses.
    registerHuaweiFonts()
    suite("preso org chart geometry", () => {
        test("a card occupies its own width plus the gutter on both sides", () => {
            Assert.equal(orgSubtreeWidth({ name: "Solo" }, CARD_WIDTH, CARD_GAP), CARD_WIDTH + CARD_GAP * 2)
        })

        test("a band sums its reports and a subtree is never narrower than its own card", () => {
            const twoLeaves: OrgNode = { name: "Line", children: [{ name: "A" }, { name: "B" }] }
            const cell = CARD_WIDTH + CARD_GAP * 2
            Assert.equal(orgSubtreeWidth(twoLeaves, CARD_WIDTH, CARD_GAP), cell * 2)

            // Two leaves under each of two lines: the lines' own cards are far
            // narrower than their reports, so the reports decide the width.
            const four: OrgNode = {
                name: "Root",
                children: [
                    { name: "L1", children: [{ name: "A" }, { name: "B" }] },
                    { name: "L2", children: [{ name: "C" }, { name: "D" }] },
                ],
            }
            Assert.equal(orgSubtreeWidth(four, CARD_WIDTH, CARD_GAP), cell * 4)
        })

        test("fitting keeps the preferred width when the tree already fits", () => {
            Assert.equal(fitCardWidth({ name: "Solo" }, CARD_GAP, 1200, CARD_WIDTH), CARD_WIDTH)
        })

        test("fitting narrows a wide tree until it fits, and never below the floor", () => {
            const wide: OrgNode = {
                name: "Root",
                children: [{ name: "A" }, { name: "B" }, { name: "C" }, { name: "D" }],
            }
            const fitted = fitCardWidth(wide, CARD_GAP, 1200, 480)
            Assert.isTrue(fitted < 480, `expected a narrower card, got ${fitted}`)
            Assert.isTrue(orgSubtreeWidth(wide, fitted, CARD_GAP) <= 1200)

            // Ten columns cannot be squeezed into 1200dp at a legible width, so
            // the search stops at the floor rather than returning a zero card.
            const many: Array<OrgNode> = []
            for (let i: int = 0; i < 10; i++) {
                many.push({ name: `Unit ${i}` })
            }
            Assert.equal(fitCardWidth({ name: "Root", children: many }, CARD_GAP, 1200, 480), 96)
        })

        test("a zero target lays the tree out at the preferred width", () => {
            const wide: OrgNode = { name: "Root", children: [{ name: "A" }, { name: "B" }, { name: "C" }] }
            Assert.equal(fitCardWidth(wide, CARD_GAP, 0, CARD_WIDTH), CARD_WIDTH)
        })

        test("the line owner's card is wider than a unit's", () => {
            const layout = resolveOrgLayout(huaweiSlideTheme(), TEAM, { cardWidth: CARD_WIDTH })
            Assert.equal(layout.cardWidth, CARD_WIDTH)
            Assert.isTrue(layout.leadWidth > layout.cardWidth)
        })
    })

    suite("preso org chart card sizes", () => {
        test("a level's height is set by its tallest card, so its boxes match", () => {
            const type = orgTypeScale(huaweiSlideTheme())
            const terse: OrgNode = { name: "A", children: [{ name: "B" }] }
            const wordy: OrgNode = {
                name: "A",
                children: [{ name: "B", detail: "a scope line long enough to wrap inside a narrow card" }],
            }
            const terseHeights = orgLevelHeights(terse, 200, 208, type)
            const wordyHeights = orgLevelHeights(wordy, 200, 208, type)
            Assert.equal(terseHeights.length, 2)
            Assert.equal(wordyHeights.length, 2)
            // One sibling's copy lifts the whole level — that is the whole
            // point: departments on the same level get the same box.
            Assert.isTrue(wordyHeights[1] > terseHeights[1], `expected ${wordyHeights[1]} > ${terseHeights[1]}`)
            // …and only its own level.
            Assert.equal(wordyHeights[0], terseHeights[0])
        })

        test("a card's measured height grows with its fields and ignores empty ones", () => {
            const type = orgTypeScale(huaweiSlideTheme())
            const bare = measuredCardHeight({ name: "Unit" }, 200, type)
            Assert.isTrue(bare > 0)
            Assert.equal(measuredCardHeight({ name: "Unit", role: "", detail: "" }, 200, type), bare)
            Assert.isTrue(measuredCardHeight({ name: "Unit", role: "Runtime" }, 200, type) > bare)
            Assert.isTrue(measuredCardHeight({ name: "Unit", abbr: "SR", metric: "3" }, 200, type) > bare)
        })

        test("a narrower card wraps, so its measured height grows", () => {
            const type = orgTypeScale(huaweiSlideTheme())
            const node: OrgNode = { name: "A unit name that is long", role: "Runtime & Interop" }
            Assert.isTrue(measuredCardHeight(node, 120, type) > measuredCardHeight(node, 400, type))
        })
    })

    suite("preso org chart level grammar", () => {
        test("the line owner is the solid brand card", () => {
            const theme = huaweiSlideTheme()
            const face = orgFace(theme, 0, "")
            Assert.equal(face.fill.value, theme.accent.value)
            Assert.equal(face.border.value, theme.accent.value)
            Assert.equal(face.name.value, theme.onAccent.value)
        })

        test("direct reports take a wash of the same hue with the hue as their name", () => {
            const theme = huaweiSlideTheme()
            const face = orgFace(theme, 1, "")
            Assert.isTrue(face.fill.value != theme.accent.value, "the wash must not be the solid accent")
            Assert.isTrue(face.fill.value != theme.surface.value, "the wash must not be the plain panel")
            Assert.equal(face.name.value, theme.accent.value)
        })

        test("deeper levels are plain panels and step their rule toward the page", () => {
            const theme = huaweiSlideTheme()
            const second = orgFace(theme, 2, "")
            Assert.equal(second.fill.value, theme.surface.value)
            Assert.equal(second.name.value, theme.textPrimary.value)
            Assert.equal(second.border.value, theme.surfaceBorder.value)
            // Level 3+ fades the hairline; the deep bands recede rather than
            // brighten against the page.
            Assert.isTrue(orgFace(theme, 3, "").border.value != second.border.value)
            Assert.equal(orgFace(theme, 3, "").border.value, orgFace(theme, 9, "").border.value)
        })

        test("a support unit carries the secondary hue at any level", () => {
            const theme = huaweiSlideTheme()
            const face = orgFace(theme, 1, "support")
            Assert.equal(face.name.value, theme.accentAlt.value)
            Assert.isTrue(face.name.value != theme.accent.value)
            // A lead-tagged support unit is still solid, but in that hue.
            const lead = orgFace(theme, 0, "support")
            Assert.equal(lead.fill.value, theme.accentAlt.value)
        })
    })

    runHeadlessTest(OrgChartApp, captureStep("orgchart"), headlessOptions("preso-orgchart"))
    runHeadlessTest(OrgRoleChartApp, captureStep("org-roles"), headlessOptions("preso-org-roles"))
}
