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

import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { getHeadlessTestExitCode } from "arktsx.ui"
import { testButtonClicks } from "./button-clicks.test"
import { testTextInput } from "./text-input.test"
import { testScroll } from "./scroll.test"
import { testCheckbox } from "./checkbox.test"
import { testTabs } from "./tabs.test"
import { testKeyboard } from "./keyboard.test"
import { testAnimation } from "./animation.test"
import { testScrollbar } from "./scrollbar.test"
import { testLayer } from "./layer.test"
import { testProgressBar } from "./progressbar.test"
import { testStroke } from "./stroke.test"
import { testSVGImage } from "./svg-image.test"
import { testAnimatedSvg } from "./animated-svg.test"
import { testAnimatedSvgComponent } from "./animated-svg-component.test"
import { testTextDecoration } from "./text-decoration.test"
import { testFontAutoScale } from "./font-autoscale.test"
import { testFontScale } from "./font-scale.test"
import { testQaTestId } from "./qa-testid.test"
import { testZOrder } from "./z-order.test"
import { testMarkdown } from "./markdown.test"
import { testMarkdownCodeHighlight } from "./markdown-code-highlight.test"
import { testAnimationPacing } from "./animation-pacing.test"
import { testPopupMenu } from "./popup-menu.test"
import { testAdaptiveGrid } from "./adaptive-grid.test"
import { testAdaptiveGridCardsNarrow, testAdaptiveGridCardsMid, testAdaptiveGridCardsWide } from "./adaptive-grid-cards.test"
import { testAdaptiveGridSpans } from "./adaptive-grid-spans.test"
import { testTileCard, testTileCardWide } from "./tile-card.test"
import { testTextFieldPadding } from "./textfield-padding.test"

export function main(): void {
    Libc.initCrashHandlers()
    const testName = Process.current().getEnv("HEADLESS_TEST")
    console.log(`[HEADLESS TEST] Running test: ${testName.length > 0 ? testName : "button-clicks"}`)
    if (testName === "text-input") {
        testTextInput()
    } else if (testName === "scroll") {
        testScroll()
    } else if (testName === "checkbox") {
        testCheckbox()
    } else if (testName === "tabs") {
        testTabs()
    } else if (testName === "keyboard") {
        testKeyboard()
    } else if (testName === "animation") {
        testAnimation()
    } else if (testName === "scrollbar") {
        testScrollbar()
    } else if (testName === "layer") {
        testLayer()
    } else if (testName === "progressbar") {
        testProgressBar()
    } else if (testName === "stroke") {
        testStroke()
    } else if (testName === "svg-image") {
        testSVGImage()
    } else if (testName === "animated-svg") {
        testAnimatedSvg()
    } else if (testName === "animated-svg-component") {
        testAnimatedSvgComponent()
    } else if (testName === "text-decoration") {
        testTextDecoration()
    } else if (testName === "font-autoscale") {
        testFontAutoScale()
    } else if (testName === "font-scale") {
        testFontScale()
    } else if (testName === "qa-testid") {
        testQaTestId()
    } else if (testName === "z-order") {
        testZOrder()
    } else if (testName === "markdown") {
        testMarkdown()
    } else if (testName === "markdown-code-highlight") {
        testMarkdownCodeHighlight()
    } else if (testName === "animation-pacing") {
        testAnimationPacing()
    } else if (testName === "popup-menu") {
        testPopupMenu()
    } else if (testName === "adaptive-grid") {
        testAdaptiveGrid()
    } else if (testName === "adaptive-grid-cards-narrow") {
        testAdaptiveGridCardsNarrow()
    } else if (testName === "adaptive-grid-cards-mid") {
        testAdaptiveGridCardsMid()
    } else if (testName === "adaptive-grid-cards-wide") {
        testAdaptiveGridCardsWide()
    } else if (testName === "adaptive-grid-spans") {
        testAdaptiveGridSpans()
    } else if (testName === "tile-card") {
        testTileCard()
    } else if (testName === "tile-card-wide") {
        testTileCardWide()
    } else if (testName === "textfield-padding") {
        testTextFieldPadding()
    } else {
        testButtonClicks()
    }
    new StdProcess.ProcessManager().exit(getHeadlessTestExitCode())
}
