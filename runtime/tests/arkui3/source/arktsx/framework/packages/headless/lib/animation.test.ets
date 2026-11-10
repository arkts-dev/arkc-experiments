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
import {
    ApplicationContext,
    ApplicationControl,
    Column,
    Text,
    Collapsible,
    indents,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function CollapsibleContent(): void {
    Column({
        padding: indents(8, 4),
    }) {
        Text("Hidden content revealed", { fontSize: 14 })
        Text("Second line of content", { fontSize: 14 })
        Text("Third line of content", { fontSize: 14 })
    }
}

@memo
function AnimationTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 8,
        padding: indents(16, 16),
    }) {
        Text("Animation Test", { fontSize: 20 })
        Collapsible({
            duration: 200,
        }, () => {
            Text("Click to expand", { fontSize: 16 })
        }, CollapsibleContent)
    }
}

export function testAnimation(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        // Click the header to start expanding animation
        {
            name: "expand-click",
            action: (control) => {
                control.injectClick(200, 55)
            },
        },
        // Advance a few frames to let animation progress
        {
            name: "expand-mid",
            action: undefined,
        },
        // More frames — animation should be complete
        {
            name: "expand-done",
            action: undefined,
        },
        // Click again to collapse
        {
            name: "collapse-click",
            action: (control) => {
                control.injectClick(200, 55)
            },
        },
        // Advance frames for collapse animation
        {
            name: "collapse-done",
            action: undefined,
        },
    ]
    runHeadlessTest(AnimationTestApp, steps, {
        testName: "animation",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 300,
        captureSemantics: true,
    })
}
