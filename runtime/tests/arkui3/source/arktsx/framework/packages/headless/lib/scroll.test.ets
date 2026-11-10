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
    ScrollableColumn,
    indents,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function ScrollTestApp(context: ApplicationContext) {
    ScrollableColumn({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 4,
    }) {
        for (let i = 0; i < 20; i++) {
            Text(`Item ${i}`, { fontSize: 16 })
        }
    }
}

export function testScroll(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "after-scroll-down",
            action: (control) => {
                control.injectScroll(200, 150, 0, -100)
            },
        },
        {
            name: "after-scroll-up",
            action: (control) => {
                control.injectScroll(200, 150, 0, 100)
            },
        },
    ]
    runHeadlessTest(ScrollTestApp, steps, {
        testName: "scroll",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 400,
        captureSemantics: true,
    })
}
