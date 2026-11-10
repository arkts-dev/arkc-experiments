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
    FontScaleMode,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

/**
 * Font scale multiplier test — runs with an application font scale of 1.5
 * (set via HeadlessTestOptions.fontScale) to verify the accessibility
 * text-size multiplier and its per-component custom clamp.
 */
@memo
function FontScaleTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        contentGap: 16,
        padding: indents(20, 20),
    }) {
        // followSystem (default): text scaled by the app font scale (1.5).
        Text("Follow system scale", { fontSize: 16 })

        // custom clamp: app scale 1.5 clamped to a max of 1.0 => rendered at 1.0.
        Text("Custom clamp 1.0", {
            fontSize: 16,
            fontScaleMode: FontScaleMode.Custom,
            minFontScale: 0.5,
            maxFontScale: 1.0,
        })

        // custom clamp: app scale 1.5 clamped up to a min of 2.0 => rendered at 2.0.
        Text("Custom clamp 2.0", {
            fontSize: 16,
            fontScaleMode: FontScaleMode.Custom,
            minFontScale: 2.0,
            maxFontScale: 3.0,
        })
    }
}

export function testFontScale(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
    ]
    runHeadlessTest(FontScaleTestApp, steps, {
        testName: "font-scale",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 320,
        frameHeight: 320,
        fontScale: 1.5,
    })
}
