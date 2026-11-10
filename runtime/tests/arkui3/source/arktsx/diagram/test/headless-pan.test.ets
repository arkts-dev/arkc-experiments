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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Assert, Async } from "@koalaui/harness"
import {
    ApplicationContext,
    ApplicationControl,
    Column,
    HeadlessTestStep,
    getHeadlessTestExitCode,
    SizePolicy,
    runHeadlessTest,
} from "arktsx.ui"
import { PannableDiagram } from "arktsx.diagram"
import { useGoldenFonts } from "./helpers"

// A tall narrow diagram: overflows the 500x400 frame vertically only, so the
// golden frames show exactly one (vertical) scrollbar whose thumb length is
// the viewport fraction of the content and whose position follows the pan.
const TALL_DIAGRAM: string = `flowchart TD
    A[Start] --> B[Parse source]
    B --> C[Measure text]
    C --> D[Assign ranks]
    D --> E[Order within ranks]
    E --> F[Assign centers]
    F --> G[Route edges]
    G --> H[Draw shapes]
    H --> I[Draw arrows]
    I --> J[Draw labels]
    J --> K[Done]`

@memo
function PanTestApp(context: ApplicationContext): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        PannableDiagram(TALL_DIAGRAM)
    }
}

export async function main(): Promise<void> {
    useGoldenFonts()

    await Async.test("scrollbar tracks the panned content", async () => {
        // Thumb sits in the bar at the right edge (width 14, alignment
        // EndBottom): x ≈ 493 in a 500-wide frame.
        // Each step advances one frame before the next runs, which lets
        // zero-duration scroll animations tick between the injected
        // pointer events (a real user always has frames in between).
        // Only the outcome frames are captured as goldens.
        const steps: HeadlessTestStep[] = [
            { name: "initial" },
            {
                // A Move first: scroll events dispatch to the hovered
                // component, which headless injection never establishes
                // on its own.
                name: "hover",
                captureFrame: false,
                action: (control: ApplicationControl): void => {
                    control.injectMove(250, 200)
                },
            },
            {
                // Small delta takes the instant (duration-0) scroll path;
                // positive deltaY scrolls forward (offset grows).
                name: "wheel-down",
                action: (control: ApplicationControl): void => {
                    control.injectScroll(250, 200, 0, 80)
                },
            },
            {
                name: "thumb-down",
                captureFrame: false,
                action: (control: ApplicationControl): void => {
                    control.injectPointer(492, 60, 1)
                },
            },
            {
                name: "thumb-move",
                captureFrame: false,
                action: (control: ApplicationControl): void => {
                    control.injectMove(492, 300)
                },
            },
            {
                name: "thumb-up",
                action: (control: ApplicationControl): void => {
                    control.injectPointer(492, 300, 0)
                },
            },
            {
                // Drag the content downward (offset shrinks from the
                // thumb-drag's near-maximum, so the change is visible).
                name: "pan-down",
                captureFrame: false,
                action: (control: ApplicationControl): void => {
                    control.injectPointer(250, 150, 1)
                },
            },
            {
                name: "pan-move",
                captureFrame: false,
                action: (control: ApplicationControl): void => {
                    control.injectMove(250, 300)
                },
            },
/*
            {
                name: "pan-up",
                action: (control: ApplicationControl): void => {
                    control.injectPointer(250, 300, 0)
                },
            },
*/
        ]
        await runHeadlessTest(PanTestApp, steps, {
            testName: "diagram-pan",
            fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
            frameWidth: 500,
            frameHeight: 400,
        })
        // runHeadlessTest records golden/app failures in a global exit code
        // instead of throwing; surface them as this test's result.
        Assert.equal(getHeadlessTestExitCode(), 0, "diagram-pan headless run failed")
    })
}
