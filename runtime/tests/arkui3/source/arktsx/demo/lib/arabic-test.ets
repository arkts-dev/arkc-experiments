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

// Arabic text rendering test.
// Run: npm run -C arktsx/demo run:arabic-test

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Column, Text, RunApplication, Color, indents, SizePolicy,
    ApplicationContext,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { Libc } from "arktsx.libc"

const ARABIC_TEXTS = [
    "مرحبا بالعالم",
    "العربية لغة جميلة",
    "Mixed: English عربي English",
    "Hello World",
    "Привет мир",
    "你好世界",
]

@memo
function ArabicTestApp(context: ApplicationContext) {
    Column({
        contentGap: 10,
        color: Color.White,
        padding: indents(10, 10),
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text("=== Arabic Rendering Test ===", {
            fontSize: 16,
            fontStyle: FontStyle.BOLD,
            color: Color.Black,
        })
        for (let i = 0; i < ARABIC_TEXTS.length; i++) {
            Text(ARABIC_TEXTS[i], {
                fontSize: 18,
                color: Color.Black,
            })
        }
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(ArabicTestApp, {
        appTitle: "Arabic Test",
        frameWidth: 600,
        frameHeight: 400,
        enableDebug: true,
        onDeinitApp: () => { Libc.exit(0) }
    })
}
