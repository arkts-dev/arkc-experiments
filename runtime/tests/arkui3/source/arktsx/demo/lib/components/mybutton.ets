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
    Style,
    Color,
    RoundedCorners,
    Container,
    OnPointerDown,
    OnPointerUp,
    Text
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { PointerEvent } from "arktsx.graphics"

@memo
export function MyButton(
    label: string,
    style: Style,
    @memo
    content?: () => void
): void {
    const pressed = rememberMutableState(false)
    Container(style) {
        OnPointerDown((event: PointerEvent) => {
            pressed.value = true
        })
        OnPointerUp((event: PointerEvent) => {
            pressed.value = false
        })
        if (pressed.value) {
            Container({
                backgroundColor: Color.Black.withAlpha(60),
                corners: style.corners ?? RoundedCorners.dp(0)
            })
        }
        Text(label)
        content?.()
    }
}
