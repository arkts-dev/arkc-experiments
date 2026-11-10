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
    Button,
    Container,
    Scrollable,
    ScrollBar,
    ScrollBarDisplayMode,
    Orientation,
    rememberScrollAdapter,
    indents,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function ScrollbarTestApp(context: ApplicationContext) {
    const count = rememberMutableState(30)
    const adapter = rememberScrollAdapter()
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
    }) {
        Text("Scrollbar E2E Test", { fontSize: 14 })
        Container({
            widthSpec: "100%",
            heightSpec: "100%",
        }) {
            Scrollable(adapter, {
                padding: indents(4),
                contentGap: 4,
                orientation: Orientation.Vertical,
            }) {
                for (let i = 0; i < count.value; i++) {
                    Text(`Item ${i} - text content here`, { fontSize: 16 })
                }
            }
            ScrollBar(adapter, Orientation.Vertical, {
                displayMode: ScrollBarDisplayMode.On,
            })
        }
        Button({ text: `Count: ${count.value}`, onClick: () => {
            if (count.value > 5) count.value = 3
            else count.value = 30
        } })
    }
}

export function testScrollbar(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial-30-items",
            action: undefined,
        },
        {
            name: "scroll-down",
            action: (control) => {
                control.injectScroll(150, 200, 0, -300)
            },
        },
        {
            name: "thumb-drag",
            action: (control) => {
                control.injectPointer(293, 50, 1)
                control.injectMove(293, 200)
                control.injectPointer(293, 200, 0)
            },
        },
        {
            name: "scroll-back-up",
            action: (control) => {
                control.injectScroll(150, 200, 0, 800)
            },
        },
        {
            name: "shrink-to-3-items",
            action: (control) => {
                control.injectClick(150, 390)
            },
        },
    ]
    runHeadlessTest(ScrollbarTestApp, steps, {
        testName: "scrollbar",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 400,
        captureSemantics: true,
    })
}
