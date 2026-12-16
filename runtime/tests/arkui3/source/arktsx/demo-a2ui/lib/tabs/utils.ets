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
    Card,
    Column,
    Divider
} from "arktsx.a2ui"
import {
    Color,
    Row,
    Alignment,
    Container,
    indents,
    AmbientTheme,
    ImageByPathSVG,
    roundedCornersPct,
    stroke,
    SizePolicy,
    Style,
    Text,
    Size,
    size,
    UseStyle,
    RoundedCorners,
    OnPointerDown,
    OnPointerUp,
    DividerAxis
} from "arktsx.ui"
import {
    PointerEvent
} from "arktsx.graphics"
import {
    rememberMutableState,
    MutableState
} from "arkui.incremental.runtime"

enum FormFactor {
    Phone = "phone",
    Tablet = "tablet",
    Foldable = "foldable",
}

@memo
function FormFactorButton(formFactor: FormFactor, activeFormFactor: FormFactor, onSelect: (event: PointerEvent) => void) {
    Container({
        color: activeFormFactor === formFactor
            ? AmbientTheme().colors.base.primary.withAlpha(60)
            : AmbientTheme().colors.background.surface.withAlpha(40),
        width: 34,
        height: 34,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        stroke: activeFormFactor === formFactor
            ? stroke(1.5, AmbientTheme().colors.base.primary)
            : stroke(0.5, AmbientTheme().colors.foreground.level2.withAlpha(40)),
        onClick: onSelect,
    }) {
        FormFactorIcon(formFactor)
    }
}

@memo
function FormFactorIcon(formFactor: FormFactor) {
    if (formFactor === FormFactor.Phone) {
        ImageByPathSVG('M7 0C3.13 0 0 3.13 0 7V17C0 20.87 3.13 24 7 24C10.87 24 14 20.87 14 17V7C14 3.13 10.87 0 7 0ZM7 2C9.76 2 12 4.24 12 7V17C12 19.76 9.76 22 7 22C4.24 22 2 19.76 2 17V7C2 4.24 4.24 2 7 2ZM7 18C7.55 18 8 17.55 8 17C8 16.45 7.55 16 7 16C6.45 16 6 16.45 6 17C6 17.55 6.45 18 7 18Z', {
            foreground: AmbientTheme().colors.foreground.level2,
            width: 12,
            height: 20,
        })
    } else if (formFactor === FormFactor.Tablet) {
        ImageByPathSVG('M4 0C1.79 0 0 1.79 0 4V20C0 22.21 1.79 24 4 24H20C22.21 24 24 22.21 24 20V4C24 1.79 22.21 0 20 0H4ZM4 2H20C21.1 2 22 2.9 22 4V20C22 21.1 21.1 22 20 22H4C2.9 22 2 21.1 2 20V4C2 2.9 2.9 2 4 2ZM12 20C12.55 20 13 19.55 13 19C13 18.45 12.55 18 12 18C11.45 18 11 18.45 11 19C11 19.55 11.45 20 12 20Z', {
            foreground: AmbientTheme().colors.foreground.level2,
            width: 16,
            height: 16,
        })
    } else {
        // Foldable: two tall phone halves with center gap
        ImageByPathSVG('M2 0C0.9 0 0 0.9 0 2V18C0 19.1 0.9 20 2 20H7C8.1 20 9 19.1 9 18V2C9 0.9 8.1 0 7 0ZM2 1H7C7.55 1 8 1.45 8 2V18C8 18.55 7.55 19 7 19H2C1.45 19 1 18.55 1 18V2C1 1.45 1.45 1 2 1ZM4.5 17.5C4.78 17.5 5 17.28 5 17C5 16.72 4.78 16.5 4.5 16.5C4.22 16.5 4 16.72 4 17C4 17.28 4.22 17.5 4.5 17.5ZM11 0C9.9 0 9 0.9 9 2V18C9 19.1 9.9 20 11 20H16C17.1 20 18 19.1 18 18V2C18 0.9 17.1 0 16 0ZM11 1H16C16.55 1 17 1.45 17 2V18C17 18.55 16.55 19 16 19H11C10.45 19 10 18.55 10 18V2C10 1.45 10.45 1 11 1ZM13.5 17.5C13.78 17.5 14 17.28 14 17C14 16.72 13.78 16.5 13.5 16.5C13.22 16.5 13 16.72 13 17C13 17.28 13.22 17.5 13.5 17.5Z', {
            foreground: AmbientTheme().colors.foreground.level2,
            width: 16,
            height: 16,
        })
    }
}

@memo
export function FormFactorSettings(frameSize: MutableState<Size>): void {
    const activeFormFactor = rememberMutableState<FormFactor>(FormFactor.Phone)
    Row({
        contentGap: 4,
        contentAlignment: Alignment.Center,
        sizePolicy: SizePolicy.Wrapped,
        alignment: Alignment.EndTop
    }) {
        FormFactorButton(FormFactor.Phone, activeFormFactor.value, () => {
            activeFormFactor.value = FormFactor.Phone
            frameSize.value = size(420, 906)
        })
        FormFactorButton(FormFactor.Foldable, activeFormFactor.value, () => {
            activeFormFactor.value = FormFactor.Foldable
            frameSize.value = size(840, 906)
        })
        FormFactorButton(FormFactor.Tablet, activeFormFactor.value, () => {
            activeFormFactor.value = FormFactor.Tablet
            frameSize.value = size(1100, 800) // actual: (1280, 800)
        })
    }
}

@memo
export function DemoCard(
    text: string,
    @memo content: () => void
): void {
    Container({
        width: 200,
        minHeight: 360,
        maxHeight: 500,
    }) {
        Card({}) {
            Column({}) {
                Text(text, { fontSize: 18, padding: indents(0, 0, 16, 0) })
                Divider({ axis: DividerAxis.Horizontal })
                content()
            }
        }
    }
}

@memo
export function TextBox(
    text: string,
    style: Style
): void {
    Container({
        color: Color.White.withAlpha(100),
        padding: indents(10),
        corners: roundedCornersPct(50),
        heightPolicy: SizePolicy.Wrapped,
        clippable: true
    }, () => {
        UseStyle(style)
        Text(text)
    })
}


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
