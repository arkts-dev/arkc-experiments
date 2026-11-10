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
    Button,
    Column,
    Text,
    RunApplication,
} from "arktsx.ui"
import { MutableState, mutableState, rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

@memo
function ButtonClickTestApp(context: ApplicationContext) {
    const clickCount = rememberMutableState(0)

    Column({}) {
        Button({
            text: `Clicks: ${clickCount.value}`,
            onClick: () => {
                clickCount.value = clickCount.value + 1
            }
        })
    }
}

export function testButtonClicks(goldenDir?: string): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "after-first-click",
            action: (control) => {
                control.injectClick(200, 21)
            },
        },
        {
            name: "after-second-click",
            action: (control) => {
                control.injectClick(200, 21)
            },
        },
    ]
    const options: HeadlessTestOptions = {
        testName: "button-clicks",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(ButtonClickTestApp, steps, options)
}