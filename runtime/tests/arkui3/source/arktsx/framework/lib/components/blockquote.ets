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
    MutableState,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import { Row } from '../layout/flow'
import {
    Text,
    TextStyle
} from './text'
import {
    Component,
    UseComponentInfo,
    OnResize
} from './component'
import { Color } from '../graphics/color'
import { AmbientTheme } from '../theme'
import { SizePolicy } from '../layout/policy'
import { indents } from '../layout/indents'
import { ComponentBoundsChangedEvent } from './style'

/**
 * Style configuration for {@link Blockquote} components.
 */
export interface BlockquoteStyle {
    /** Width of the vertical accent bar, in device-independent pixels. Default 4. */
    // @SuppressWarnings("optional-interface-property")
    barWidth?: number
    /** Color of the vertical accent bar. Default SteelBlue. */
    // @SuppressWarnings("optional-interface-property")
    barColor?: Color
    /** Gap between the bar and the text, in pixels. Default 12. */
    // @SuppressWarnings("optional-interface-property")
    contentGap?: number
    /** Optional text styling applied to the quote text. */
    // @SuppressWarnings("optional-interface-property")
    textStyle?: TextStyle
}

/**
 * Blockquote component — displays text with a prominent vertical accent bar
 * on the left side, commonly used for quotations, callouts, and highlighted notes.
 *
 * Usage:
 * ```
 * Blockquote("This is a quote")
 * Blockquote("Custom quote", { barColor: Color.Orange, barWidth: 6 })
 * ```
 *
 * @param text  - the quote text to display
 * @param style - optional style overrides for the bar and text
 */
@memo
export function Blockquote(
    text: string,
    style?: BlockquoteStyle,
): void {
    Row({
        contentGap: style?.contentGap ?? 12,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(8, 0),
    }) {
        UseComponentInfo({ name: "Blockquote" })

        const barHeight: MutableState<number> = rememberMutableState<number>(0)
        // Vertical accent bar — matches text height via stretch in wrapped row
        Component({
            width: style?.barWidth ?? 4,
            height: barHeight.value,
            widthPolicy: SizePolicy.Fixed,
            heightPolicy: SizePolicy.Fixed,
            color: style?.barColor ?? AmbientTheme().colors.base.primary,
        })

        // Quote text
        Text(text, style?.textStyle) {
            OnResize((event: ComponentBoundsChangedEvent) => {
                barHeight.value = event.height
            })
        }
    }
}

/**
 * QuoteText — shorthand alias for {@link Blockquote}.
 * Intended for quick inline use.
 *
 * ```
 * QuoteText("To be or not to be")
 * ```
 */
@memo
export function QuoteText(
    text: string,
    style?: BlockquoteStyle,
): void {
    Blockquote(text, style)
}
