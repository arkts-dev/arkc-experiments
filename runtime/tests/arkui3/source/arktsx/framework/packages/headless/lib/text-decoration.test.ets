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
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function TextDecorationTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 12,
        padding: indents(20, 20),
    }) {
        // Underline
        Text("Underlined text", {
            fontSize: 20,
            underline: true,
        })

        // Strikethrough
        Text("Strikethrough text", {
            fontSize: 20,
            strikeThrough: true,
        })

        // Both decorations with thicker line
        Text("Both decorations", {
            fontSize: 20,
            underline: true,
            strikeThrough: true,
            thicknessMultiplier: 2,
        })

        // No decoration (default)
        Text("Plain text", {
            fontSize: 20,
        })
    }
}

export function testTextDecoration(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
    ]
    runHeadlessTest(TextDecorationTestApp, steps, {
        testName: "text-decoration",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 200,
    })
}
