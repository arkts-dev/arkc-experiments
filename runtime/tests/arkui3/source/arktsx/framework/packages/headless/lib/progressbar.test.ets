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
    Container,
    ProgressBar,
    Button,
    indents,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function ProgressBarTestApp(context: ApplicationContext) {
    const value = rememberMutableState(0)
    Column({}) {
        Text("ProgressBar Value Change Test", { fontSize: 14 })
        Container({
            widthSpec: "100%",
            padding: indents(16, 8),
        }) {
            ProgressBar(value.value, {
                height: 8,
                animationDuration: 0,
            })
        }
        Text("Value: " + value.value.toString(), { fontSize: 12 })
        Button({ text: "25%", onClick: () => { value.value = 25 } })
        Button({ text: "50%", onClick: () => { value.value = 50 } })
        Button({ text: "75%", onClick: () => { value.value = 75 } })
        Button({ text: "100%", onClick: () => { value.value = 100 } })
    }
}

export function testProgressBar(): void {
    const steps: HeadlessTestStep[] = [
        { name: "value-0",  action: undefined },
        { name: "value-25",  action: (control) => { control.injectClick(150, 68) } },
        { name: "value-50",  action: (control) => { control.injectClick(150, 100) } },
        { name: "value-75",  action: (control) => { control.injectClick(150, 148) } },
        { name: "value-100", action: (control) => { control.injectClick(150, 196) } },
    ]
    runHeadlessTest(ProgressBarTestApp, steps, {
        testName: "progressbar",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 220,
        captureSemantics: true,
    })
}
