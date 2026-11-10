/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
    ContextMenuPopup,
    RunApplication,
    position,
    Placement,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

/**
 * Regression test for the text-field context menu sizing: a ContextMenuPopup's
 * Column used to be measured with Exact constraints (it is a direct child of the
 * full-screen modal Surface) and forced to full-frame height. It must wrap to its
 * items instead. The golden semantics record the wrapped bounds.
 */
@memo
function PopupMenuTestApp(context: ApplicationContext) {
    Column({}) {
        ContextMenuPopup(position(100, 100), {
            placement: Placement.BottomStart,
        }, [
            { text: "Paste", onClick: () => {} },
            { text: "Copy", onClick: () => {} },
            { text: "Cut", onClick: () => {} },
            { separatorLine: true, text: "", onClick: () => {} },
            { text: "Select All", onClick: () => {} },
        ], () => {})
    }
}

export function testPopupMenu(goldenDir?: string): void {
    const steps: HeadlessTestStep[] = [
        { name: "context-menu", action: undefined },
    ]
    const options: HeadlessTestOptions = {
        testName: "popup-menu",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(PopupMenuTestApp, steps, options)
}
