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
    Color,
    indents,
    roundedCorners,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"

@memo
function StrokeTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 12,
        padding: indents(20, 20),
    }) {
        // Red stroke around bold text
        Text("Stroke Test - Red Outline", {
            fontSize: 22,
            fontStyle: FontStyle.BOLD,
            textStroke: Color.Red,
            textStrokeWidth: 2,
        })

        // Blue stroke around white text
        Text("Blue Stroke on White", {
            fontSize: 20,
            color: Color.White,
            textStroke: Color.Blue,
            textStrokeWidth: 3,
        })

        // No stroke (default behavior)
        Text("No Stroke - Default", {
            fontSize: 18,
            fontStyle: FontStyle.NORMAL,
        })

        // Thin stroke
        Text("Thin Green Stroke", {
            fontSize: 16,
            textStroke: Color.Green,
            textStrokeWidth: 1,
        })

        // Wide stroke
        Text("Wide Orange Stroke", {
            fontSize: 24,
            fontStyle: FontStyle.BOLD,
            textStroke: Color.Orange,
            textStrokeWidth: 4,
        })

        // Rounded stroke
        Text("Rounded Stroke", {
            fontSize: 18,
            textStroke: Color.Black,
            textStrokeWidth: 2,
            corners: roundedCorners(8),
        })
    }
}

export function testStroke(goldenDir?: string): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
    ]
    const options: HeadlessTestOptions = {
        testName: "stroke",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(StrokeTestApp, steps, options)
}
