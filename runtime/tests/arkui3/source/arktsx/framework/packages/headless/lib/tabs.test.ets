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
import { remember } from 'arkui.incremental.runtime'
import {
    ApplicationContext,
    ApplicationControl,
    Column,
    Text,
    BasicTabsOf,
    TabDescriptor,
    indents,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

@memo
function TabContentA(): void {
    Text("Content A", { fontSize: 18 })
}

@memo
function TabContentB(): void {
    Text("Content B", { fontSize: 18 })
}

@memo
function TabContentC(): void {
    Text("Content C", { fontSize: 18 })
}

@memo
function TabsTestApp(context: ApplicationContext) {
    const tabs = remember(() => Array.of<TabDescriptor>(
        { header: () => { Text("Tab A") }, content: TabContentA },
        { header: () => { Text("Tab B") }, content: TabContentB },
        { header: () => { Text("Tab C") }, content: TabContentC }
    ))
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 4,
    }) {
        BasicTabsOf(tabs)
    }
}

export function testTabs(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "after-tab-b",
            action: (control) => {
                // Click on "Tab B" header (second tab)
                control.injectClick(165, 15)
            },
        },
        {
            name: "after-tab-c",
            action: (control) => {
                // Click on "Tab C" header (third tab)
                control.injectClick(265, 15)
            },
        },
    ]
    runHeadlessTest(TabsTestApp, steps, {
        testName: "tabs",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    })
}
