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
import {
    ApplicationContext,
    Container,
    HeadlessTestOptions,
    HeadlessTestStep,
    getHeadlessTestExitCode,
    lerpRGB,
    runHeadlessTest,
    SizePolicy,
} from "arktsx.ui"
import {
    Diagram,
    DiagramSlide,
    diagramTheme,
    MIDNIGHT_THEME,
    ProvideSlideTheme,
    SlideTheme,
} from "../lib/index"

// The Diagram component is a thin fit-to-frame wrapper over arktsx.diagram;
// its own logic is the SlideTheme → DiagramTheme projection (unit-tested below)
// plus the 100%-canvas composition (golden-tested against the two public entry
// points, the reusable block and the full slide).

const FLOWCHART_SOURCE = "flowchart TD\n    A[Author] --> B[Build]\n    B --> C[Present]\n    C --> D[Ship]"

@memo
function DiagramApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Diagram(FLOWCHART_SOURCE)
        }
    }
}

@memo
function DiagramSlideApp(context: ApplicationContext): void {
    ProvideSlideTheme(MIDNIGHT_THEME) {
        DiagramSlide("From source to stage", FLOWCHART_SOURCE, "arktsx.preso")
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
        // Shadow the platform font manager so PNG goldens render identically
        // on CI (HarmonyOS_Sans ships with the framework, one level up).
        fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
    }
}

export function main(): void {
    suite("preso diagram component", () => {
        test("diagramTheme projects slide roles onto the diagram palette", () => {
            const slideTheme = SlideTheme.fromTheme(MIDNIGHT_THEME)
            const theme = diagramTheme(slideTheme)
            // Transparent background: the slide paints its own.
            Assert.equal(theme.background, 0)
            // Boxes read as filled panels: a wash from the page toward the
            // border hue (flat palettes set surface == background).
            Assert.equal(theme.nodeFill, lerpRGB(0.2, slideTheme.background, slideTheme.surfaceBorder).value)
            Assert.equal(theme.nodeStroke, slideTheme.surfaceBorder.value)
            Assert.equal(theme.edgeColor, slideTheme.textSecondary.value)
            Assert.equal(theme.textColor, slideTheme.textPrimary.value)
            // Icons read as emphasis — accent by default.
            Assert.equal(theme.iconColor, slideTheme.accent.value)
            // Diagrams sit slightly above caption size: large enough to read,
            // small enough that many nodes and edge labels fit without crowding.
            Assert.equal(theme.fontSize, Math.max(slideTheme.captionSize.toFloat() * 1.2, 20).toFloat())
            Assert.equal(theme.strokeWidth, 2.5)
        })
    })

    runHeadlessTest(DiagramApp, captureStep("diagram"), headlessOptions("preso-diagram"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-diagram headless run failed")
    runHeadlessTest(DiagramSlideApp, captureStep("diagram-slide"), headlessOptions("preso-diagram-slide"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-diagram-slide headless run failed")
}
