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

import { testButtonClicks, testTextInput, testStroke } from "arktsx.ui.test.headless"
import { getHeadlessTestExitCode } from "arktsx.ui"
import { Libc } from "arktsx.libc"
import { testComponentHierarchyDumper } from "./grasp/component-hierarchy.test"
import { testRememberReader } from "./remember-reader.test"
import { testMapStateCoordinateTransformations } from "./map-state.test"
import { testGestureRecognizers } from "./gesture-recognizer.test"
import { testTileLoaderPriority } from "./tile-loader.test"
import { testColor } from "./graphics/color.test"
import { testStyleLiterals } from "./style.test"
import { testLayout } from "./layout/index.test"
import { testLazyScroll } from "./lazy-scroll.test"
import { testLazyScrollE2E } from "./lazy-scroll-e2e.test"
import { testGrid } from "./grid.test"
import { testI18n } from "./i18n.test"
import { testSemanticDrawer } from "./accessibility/semantic-drawer.test"
import { testSemanticsBuilder } from "./accessibility/semantics-builder.test"
import { testSelectors } from "./testing/selectors.test"
import { testAnimatedSvg } from "./svg/animatedSvg.test"
import { testPalette } from "./theme/palette.test"
import { testDamageRegionTransform } from "./damage-region.test"

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async (): Promise<void> => {
        let failed: boolean = false

        // Unit tests (no window needed):
        await testI18n()
        await testPalette()
        await testComponentHierarchyDumper()
        await testSemanticDrawer()
        await testSemanticsBuilder()
        await testSelectors()
        await testRememberReader()
        await testMapStateCoordinateTransformations()
        await testGestureRecognizers()
        await testTileLoaderPriority()
        testDamageRegionTransform()

        // Headless tests (each creates/destroys its own window). The single
        // canonical golden tree lives in packages/headless/golden — the
        // harness resolves goldenDir against the process cwd, so point these
        // sibling-package runs at it explicitly.
        testButtonClicks("../headless/golden")
        testTextInput("../headless/golden")
        testStroke("../headless/golden")

        // NOTE: DataLoader tests require both a test HTTP server AND a running
        // Application (AppImpl.getSharedHttpClient()). Run with:
        //   npm run test:with-server
        // FIXME: make DataLoader not depend on AppImpl for its HttpClient
        // await testLoader()

        testColor()
        testStyleLiterals()
        testLayout()
        await testLazyScroll()
        await testLazyScrollE2E()
        await testGrid()
        await testAnimatedSvg()

        // Headless tests track their own exit code
        if (getHeadlessTestExitCode() !== 0) failed = true

        if (failed) {
            console.log("[TEST] Some tests failed")
            new StdProcess.ProcessManager().exit(1)
        } else {
            console.log("[TEST] All tests completed successfully")
            new StdProcess.ProcessManager().exit(0)
        }
    })
}
