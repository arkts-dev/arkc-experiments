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
    RunApplication,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

@memo
function TextInputTestApp(context: ApplicationContext) {
    const text = rememberMutableState("Hello")

    Column({}) {
        Text(`Input: ${text.value}`)
    }
}

export function testTextInput(goldenDir?: string): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "after-text-injection",
            action: (control) => {
                control.injectText("World")
            },
        },
    ]
    const options: HeadlessTestOptions = {
        testName: "text-input",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(TextInputTestApp, steps, options)
}
