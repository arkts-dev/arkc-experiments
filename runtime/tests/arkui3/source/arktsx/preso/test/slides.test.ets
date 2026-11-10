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

import { memo } from "arkui.incremental.runtime.annotations"
import { rememberMutableState } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    Color,
    Text,
    runHeadlessTest,
    getHeadlessTestExitCode,
    HeadlessTestOptions,
    HeadlessTestStep,
} from "arktsx.ui"
import { Assert } from "@koalaui/harness"
import {
    AgendaSlide,
    Callout,
    Card,
    Code,
    CodeSlide,
    MIDNIGHT_THEME,
    Panels,
    SlideCursor,
    ProvidePresoCursor,
    ProvidePresoSlideIndex,
    ProvideSlideTheme,
    StepsSlide,
} from "../lib/index"

// Each new scaffold renders in its own headless app at the full design space,
// wrapped in the scopes its implementation reads: the four surface/panel
// primitives (Card, Callout, Code, CodeSlide) need only a theme; AgendaSlide
// and StepsSlide gate their rows behind RevealFrom, so they also need a
// fully-advanced cursor and a slide index. Each scaffold is asserted twice:
// a PNG golden (visual, font-shadowed via HarmonyOS_Sans) and a semantics
// golden (structural — the captured text/bounds tree).

// fragment 99 is beyond any scaffold's reveal steps, so every RevealFrom group
// renders visible on the first frame.
const FULLY_REVEALED_CURSOR = 99

@memo
function CardBody(): void {
    Text("The card body", { fontSize: 24, color: Color.White })
}

@memo
function CardApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        Card("Panel title", CardBody)
    }
}

@memo
function CalloutApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        Callout("A note for the audience", "Tip")
    }
}

@memo
function CodeApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        Code("const deck = deckOf(\"talk\", [])", "arkts")
    }
}

@memo
function CodeSlideApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        CodeSlide("Code slide", "export function main(): void {}", "arkts")
    }
}

@memo
function AgendaApp(context: ApplicationContext): void {
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_CURSOR))
    ProvideSlideTheme(MIDNIGHT_THEME) {
        ProvidePresoCursor(cursor) {
            ProvidePresoSlideIndex(0) {
                AgendaSlide("Agenda", ["One", "Two", "Three"])
            }
        }
    }
}

@memo
function StepsApp(context: ApplicationContext): void {
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_CURSOR))
    ProvideSlideTheme(MIDNIGHT_THEME) {
        ProvidePresoCursor(cursor) {
            ProvidePresoSlideIndex(0) {
                StepsSlide([
                    { label: "Author", detail: "Write it" },
                    { label: "Ship", detail: "One binary" },
                ], "How it ships", "arktsx.preso")
            }
        }
    }
}

@memo
function PanelsLeft(): void {
    Text("First panel", { fontSize: 24, color: Color.White })
}

@memo
function PanelsCenter(): void {
    Text("Second panel", { fontSize: 24, color: Color.White })
}

@memo
function PanelsRight(): void {
    Text("Third panel", { fontSize: 24, color: Color.White })
}

@memo
function PanelsApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        Panels([
            { title: "One", content: PanelsLeft },
            { title: "Two", content: PanelsCenter },
            { title: "Three", content: PanelsRight },
        ])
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
        // Shadow the platform font manager so PNG goldens render identically
        // on CI (HarmonyOS_Sans ships with the framework, one level up).
        fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
    }
}

export function main(): void {
    runHeadlessTest(CardApp, captureStep("card"), headlessOptions("preso-card"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-card headless run failed")
    runHeadlessTest(CalloutApp, captureStep("callout"), headlessOptions("preso-callout"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-callout headless run failed")
    runHeadlessTest(CodeApp, captureStep("code"), headlessOptions("preso-code"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-code headless run failed")
    runHeadlessTest(CodeSlideApp, captureStep("code-slide"), headlessOptions("preso-code-slide"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-code-slide headless run failed")
    runHeadlessTest(AgendaApp, captureStep("agenda"), headlessOptions("preso-agenda"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-agenda headless run failed")
    runHeadlessTest(StepsApp, captureStep("steps"), headlessOptions("preso-steps"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-steps headless run failed")
    runHeadlessTest(PanelsApp, captureStep("panels"), headlessOptions("preso-panels"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-panels headless run failed")
}
