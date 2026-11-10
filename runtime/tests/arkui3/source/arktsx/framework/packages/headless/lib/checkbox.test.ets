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
    CheckBox,
    Column,
    Text,
    OnClick,
    indents,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function CheckboxTestApp(context: ApplicationContext) {
    const checked = rememberMutableState(false)

    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 8,
        padding: indents(20, 20),
    }) {
        CheckBox(checked.value)
        OnClick(() => {
            checked.value = !checked.value
        })
        Text(`Status: ${checked.value ? "Checked" : "Unchecked"}`)
    }
}

export function testCheckbox(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "after-check",
            action: (control) => {
                control.injectClick(25, 25)
            },
        },
        {
            name: "after-uncheck",
            action: (control) => {
                control.injectClick(25, 25)
            },
        },
    ]
    runHeadlessTest(CheckboxTestApp, steps, {
        testName: "checkbox",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 200,
        captureSemantics: true,
    })
}
