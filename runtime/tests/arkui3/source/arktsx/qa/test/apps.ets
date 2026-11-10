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

// Spec-fixture apps: registered by name so JSON specs can target them
// (no reflection in ArkTS — registration is explicit). The counter app is
// the selfhost one; the text app covers focus + injectText end to end.
// Each registration closes over the @memo builder and passes it directly
// to RunApplication — a @memo function's transformed signature can only
// cross as a direct reference, never through a typed variable.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ApplicationContext,
    ApplicationOptions,
    Column,
    RunApplication,
    Text,
    TextField,
    UseTestId,
    indents,
    rememberTextFieldState,
} from "arktsx.ui"
import { registerQaApp } from "arktsx.qa"
import { QaSelfhostApp } from "./selfhost.test"

@memo
function QaTextApp(_context: ApplicationContext): void {
    const input = rememberTextFieldState("")

    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 8,
        padding: indents(20, 20),
    }) {
        Text("Text flow:", { fontSize: 16 })
        TextField(input, { placeholderText: "type here" }, () => {
            UseTestId("echo-field")
        })
        Text(`Echo: ${input.text}`, undefined, () => {
            UseTestId("echo-label")
        })
    }
}

export function registerQaTestApps(): void {
    registerQaApp("qa-counter", (options: ApplicationOptions): void => {
        RunApplication(QaSelfhostApp, options)
    })
    registerQaApp("qa-text", (options: ApplicationOptions): void => {
        RunApplication(QaTextApp, options)
    })
}
