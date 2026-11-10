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
import { Component, UseLayout, UseStyle, UseComponentInfo } from "../components/component"
import { Style } from "../components/style"
import { ThemeStyle } from "../theme/theme"
import { Layouts } from "./layout"

@memo
export function Container(
    style: Style,
    @memo
    content?: () => void
): void {
    Component(ThemeStyle("Container"), () => {
        UseComponentInfo({ name: "Container" })
        UseBoxLayout()
        UseStyle(style)
        content?.()
    })
}

@memo
export function UseBoxLayout(): void {
    UseLayout(Layouts.Box)
}
