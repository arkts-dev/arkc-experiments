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
    Column,
    Text,
    indents,
    SizePolicy,
    FontScaleMode,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function FontAutoScaleTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 16,
        padding: indents(20, 20),
    }) {
        // Shrink: long text must fit within 2 lines in a narrow box.
        Column({ widthPolicy: SizePolicy.Fixed, width: 180, heightPolicy: SizePolicy.Wrapped }) {
            Text("This is a very long sentence that must shrink down to fit in two lines", {
                fontSize: 16,
                minFontSize: 8,
                maxFontSize: 16,
                maxLines: 2,
            })
        }

        // Grow: short text grows toward maxFontSize (still fits in one line).
        Text("Hi", {
            fontSize: 10,
            minFontSize: 8,
            maxFontSize: 40,
            maxLines: 1,
        })

        // No-op: minFontSize <= 0 disables adaptive sizing.
        Text("No adaptation", {
            fontSize: 14,
            minFontSize: 0,
            maxFontSize: 20,
            maxLines: 1,
        })

        // No-op: maxFontSize < minFontSize disables adaptive sizing.
        Text("Also no adaptation", {
            fontSize: 14,
            minFontSize: 20,
            maxFontSize: 8,
            maxLines: 1,
        })

        // Custom clamp: with the app font scale at 1.0 the clamp is a no-op here
        // (covered by the dedicated font-scale test at a non-default scale).
        Text("Clamped scale", {
            fontSize: 14,
            fontScaleMode: FontScaleMode.Custom,
            minFontScale: 0.5,
            maxFontScale: 2.0,
        })
    }
}

export function testFontAutoScale(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
    ]
    runHeadlessTest(FontAutoScaleTestApp, steps, {
        testName: "font-autoscale",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 320,
        frameHeight: 320,
    })
}
