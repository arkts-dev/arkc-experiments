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
import { memo } from "arkui.incremental.runtime.annotations"
import { rememberMutableState } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    runHeadlessTest,
    getHeadlessTestExitCode,
    HeadlessTestOptions,
    HeadlessTestStep,
} from "arktsx.ui"
import {
    AURORA_THEME,
    DENSE_HUAWEI_THEME,
    DENSE_MIDNIGHT_THEME,
    deckFromData,
    HUAWEI_DARK_THEME,
    HUAWEI_THEME,
    LIGHT_THEME,
    MIDNIGHT_THEME,
    SlideCursor,
    ProvidePresoCursor,
    ProvidePresoSlideIndex,
    ProvideSlideTheme,
    SlideTransitionKind,
    themeByName,
    transitionByName,
} from "../lib/index"

// deckFromData turns plain structured data into a deck: semantic kinds map onto
// the scaffolds, and the `custom` kind renders a generic primitive tree. The
// unit test asserts the structural mapping (titles, reveal counts); the golden
// tests render a semantic slide and a bespoke custom slide end-to-end. Each
// golden app builds its own deck so the shared data-deck registry always holds
// the deck being rendered.

const FLOW_SOURCE = "flowchart TD\n    A --> B --> C"

// fragment 99 fully reveals every scaffold (see slides.test.ets).
const FULLY_REVEALED_CURSOR = 99

@memo
function DataBulletsApp(context: ApplicationContext): void {
    const deck = deckFromData({
        title: "data",
        slides: [
            { kind: "bullets", title: "Why data", items: ["One", "Two", "Three"], kicker: "deckFromData" },
        ],
    })
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_CURSOR))
    ProvideSlideTheme(MIDNIGHT_THEME) {
        ProvidePresoCursor(cursor) {
            ProvidePresoSlideIndex(0) {
                deck.slideAt(0).content()
            }
        }
    }
}

@memo
function DataCustomApp(context: ApplicationContext): void {
    const deck = deckFromData({
        title: "data",
        slides: [
            {
                kind: "custom",
                title: "A bespoke slide",
                kicker: "generic primitives",
                nodes: [
                    {
                        type: "row",
                        gap: 24,
                        children: [
                            {
                                type: "card",
                                title: "Panel",
                                children: [
                                    { type: "text", value: "Structured data", size: "subtitle" },
                                ],
                            },
                            { type: "text", value: "No @memo function", color: "secondary" },
                        ],
                    },
                    { type: "callout", title: "Tip", text: "Semantic kinds first." },
                    { type: "diagram", source: FLOW_SOURCE, height: 96 },
                ],
            },
        ],
    })
    const cursor = rememberMutableState(new SlideCursor(0, 0))
    ProvideSlideTheme(MIDNIGHT_THEME) {
        ProvidePresoCursor(cursor) {
            ProvidePresoSlideIndex(0) {
                deck.slideAt(0).content()
            }
        }
    }
}

function captureStep(name: string): HeadlessTestStep[] {
    return [{ name: name, captureFrame: true, captureSemantics: true }]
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

export function main(): void {
    suite("preso data-driven decks", () => {
        test("deckFromData maps structured data onto scaffolds", () => {
            const deck = deckFromData({
                title: "test",
                slides: [
                    { kind: "cover", title: "Hello" },
                    { kind: "section", num: "01", title: "Premise" },
                    { kind: "bullets", title: "Why", items: ["a", "b", "c"] },
                    { kind: "agenda", title: "Agenda", items: ["x", "y"] },
                    {
                        kind: "stats",
                        title: "By numbers",
                        stats: [{ value: "1", label: "one" }, { value: "2", label: "two" }],
                    },
                    { kind: "steps", title: "Steps", steps: [{ label: "A", detail: "a" }] },
                    { kind: "quote", quote: "Say it", attribution: "— someone" },
                    { kind: "code", title: "Code", code: "const x = 1", language: "arkts" },
                    { kind: "diagram", title: "Flow", source: "flowchart TD\nA --> B" },
                    { kind: "image", title: "Pic", src: "demo/cat.jpg", width: 320, height: 240, caption: "a cat" },
                    {
                        kind: "orgchart",
                        title: "Team",
                        org: { name: "Root", kind: "lead", children: [{ name: "Unit" }] },
                    },
                    { kind: "custom", title: "Bespoke", nodes: [{ type: "text", value: "hi" }] },
                ],
            })
            Assert.equal(deck.slideCount, 12)
            Assert.equal(deck.title, "test")

            // Reveal count is derived from item lists, else 0.
            Assert.equal(deck.slideAt(0).title, "Hello")
            Assert.equal(deck.slideAt(0).fragmentCount, 0)
            Assert.equal(deck.slideAt(2).title, "Why")
            Assert.equal(deck.slideAt(2).fragmentCount, 3)
            Assert.equal(deck.slideAt(3).fragmentCount, 2)
            Assert.equal(deck.slideAt(4).fragmentCount, 2)
            Assert.equal(deck.slideAt(5).fragmentCount, 1)
            Assert.equal(deck.slideAt(8).fragmentCount, 0)
            Assert.equal(deck.slideAt(10).fragmentCount, 0)
            Assert.equal(deck.slideAt(11).fragmentCount, 0)

            // An explicit fragments field overrides the derivation.
            const explicit = deckFromData({
                title: "t",
                slides: [{ kind: "bullets", title: "x", items: ["a", "b", "c"], fragments: 1 }],
            })
            Assert.equal(explicit.slideAt(0).fragmentCount, 1)
        })

        test("themeByName and transitionByName map names", () => {
            Assert.equal(themeByName("midnight"), MIDNIGHT_THEME)
            Assert.equal(themeByName("light"), LIGHT_THEME)
            Assert.equal(themeByName("aurora"), AURORA_THEME)
            Assert.equal(themeByName("huawei"), HUAWEI_THEME)
            Assert.equal(themeByName("huawei-dark"), HUAWEI_DARK_THEME)
            Assert.equal(themeByName("dense-midnight"), DENSE_MIDNIGHT_THEME)
            Assert.equal(themeByName("dense-huawei"), DENSE_HUAWEI_THEME)
            Assert.equal(transitionByName("fade"), SlideTransitionKind.Fade)
            Assert.equal(transitionByName("slide"), SlideTransitionKind.Slide)
            try {
                themeByName("unknown")
                Assert.fail("should have thrown for an unknown theme name")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown theme"), e.message)
            }
            try {
                transitionByName("unknown")
                Assert.fail("should have thrown for an unknown transition name")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown transition"), e.message)
            }
        })

        test("deckFromData fails loudly on invalid slide data", () => {
            try {
                deckFromData({ title: "t", slides: [{ kind: "mystery" }] })
                Assert.fail("should have thrown for an unknown slide kind")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown slide kind"), e.message)
            }
            try {
                deckFromData({ title: "t", slides: [{ kind: "cover", theme: "dark" }] })
                Assert.fail("should have thrown for an unknown theme name")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown theme"), e.message)
            }
            try {
                deckFromData({ title: "t", slides: [{ kind: "cover", background: "sparkles" }] })
                Assert.fail("should have thrown for an unknown background name")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown background"), e.message)
            }
        })
    })

    runHeadlessTest(DataBulletsApp, captureStep("data-bullets"), headlessOptions("preso-data-bullets"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-data-bullets headless run failed")
    runHeadlessTest(DataCustomApp, captureStep("data-custom"), headlessOptions("preso-data-custom"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-data-custom headless run failed")
}
