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
    TextStyle,
} from "./text"
import {
    TextBox,
    Paragraph,
} from "arktsx.graphics"
import {
    Style,
    appendDefinedStyle,
} from "./style"
import {
    ThemeStyle,
} from "../theme"
import {
    Gradient,
} from "../graphics"

export interface TextCursorOptions {
    alwaysShow: boolean
}

export class TextCursorStyle extends Style implements TextCursorOptions {
    // @SuppressWarnings("late-initialization")
    alwaysShow!: boolean
}

export enum TextCommitReason {
    OnEnter,
    OnFocusLost
}

export interface TextFieldOptions {
    // @SuppressWarnings("optional-interface-property")
    blinkPeriod?: int
    // @SuppressWarnings("optional-interface-property")
    pagination?: boolean
    // @SuppressWarnings("optional-interface-property")
    copyable?: boolean
    // @SuppressWarnings("optional-interface-property")
    pasteable?: boolean
    // @SuppressWarnings("optional-interface-property")
    multiline?: boolean
    // @SuppressWarnings("optional-interface-property")
    showScreenKeyboard?: boolean
    // @SuppressWarnings("optional-interface-property")
    scrollTapWidth?: number
    // @SuppressWarnings("optional-interface-property")
    cursorStyle?: TextCursorStyle,
    // @SuppressWarnings("optional-interface-property")
    onSelectionRectsChanged?: (rects: TextBox[]) => void
    // @SuppressWarnings("optional-interface-property")
    onParagraphUpdated?: (paragraph: Paragraph) => void
    // @SuppressWarnings("optional-interface-property")
    password?: boolean
    // @SuppressWarnings("optional-interface-property")
    textTransform?: (text: string) => string,
    // @SuppressWarnings("optional-interface-property")
    onValueCommitted?: (value: string, reason: TextCommitReason) => void
    // @SuppressWarnings("optional-interface-property")
    onValueChanged?: (value: string) => void
    // @SuppressWarnings("optional-interface-property")
    onCopy?: (value: string) => void
    // @SuppressWarnings("optional-interface-property")
    onPaste?: (value: string) => void
    // @SuppressWarnings("optional-interface-property")
    onCut?: (value: string) => void
}

export interface PlaceholderOptions {
    // @SuppressWarnings("optional-interface-property")
    placeholderText?: string
    // @SuppressWarnings("optional-interface-property")
    placeholderCloseOnFocus?: boolean
    // @SuppressWarnings("optional-interface-property")
    placeholderTextStyle?: TextStyle
}

export class TextFieldStyle extends TextStyle implements TextFieldOptions, PlaceholderOptions {
    blinkPeriod?: int
    pagination?: boolean
    copyable?: boolean
    pasteable?: boolean
    multiline?: boolean
    showScreenKeyboard?: boolean
    scrollTapWidth?: number
    cursorStyle?: TextCursorStyle
    onSelectionRectsChanged?: (rects: TextBox[]) => void
    onParagraphUpdated?: (paragraph: Paragraph) => void
    password?: boolean
    textTransform?: (text: string) => string
    onValueCommitted?: (value: string, reason: TextCommitReason) => void
    onValueChanged?: (value: string) => void
    onCopy?: (value: string) => void
    onPaste?: (value: string) => void
    onCut?: (value: string) => void
    placeholderText?: string
    placeholderCloseOnFocus?: boolean
    placeholderTextStyle?: TextStyle
    textForegroundGradient?: Gradient
}

export const NO_TRANSFORM: (value: string) => string = (value: string) => value
export const PASSWORD_TRANSFORM: (text: string) => string = (text: string) => "\u2022".repeat(text.length)

@memo
export function MergeTextFieldStyles(baseStyle: TextFieldStyle | undefined, diffStyle: TextFieldStyle | undefined): TextFieldStyle {
    // Handle undefined cases
    if (!baseStyle) {
        return diffStyle ?? {} as TextFieldStyle
    }
    if (!diffStyle) {
        return baseStyle
    }

    const result: TextFieldStyle = {}

    // First, apply baseStyle: Style properties via appendDefinedStyle, then non-Style properties
    // @SuppressWarnings("redundant-non-null-assertion")
    appendDefinedStyle(result, baseStyle!)
    // @SuppressWarnings("redundant-non-null-assertion")
    copyNonStyleProperties(result, baseStyle!)

    // Then apply diffStyle: Style properties via appendDefinedStyle (properly chains event handlers),
    // then non-Style properties (overrides baseStyle values)
    // @SuppressWarnings("redundant-non-null-assertion")
    appendDefinedStyle(result, diffStyle!)
    // @SuppressWarnings("redundant-non-null-assertion")
    copyNonStyleProperties(result, diffStyle!)

    return result
}

// Helper to copy non-Style properties from source to target
function copyNonStyleProperties(target: TextFieldStyle, source: TextFieldStyle): void {
    // TextFieldOptions properties
    if (source.blinkPeriod !== undefined) target.blinkPeriod = source.blinkPeriod
    if (source.pagination !== undefined) target.pagination = source.pagination
    if (source.copyable !== undefined) target.copyable = source.copyable
    if (source.pasteable !== undefined) target.pasteable = source.pasteable
    if (source.multiline !== undefined) target.multiline = source.multiline
    if (source.showScreenKeyboard !== undefined) target.showScreenKeyboard = source.showScreenKeyboard
    if (source.scrollTapWidth !== undefined) target.scrollTapWidth = source.scrollTapWidth
    if (source.cursorStyle !== undefined) target.cursorStyle = source.cursorStyle
    if (source.textTransform !== undefined) target.textTransform = source.textTransform
    if (source.password !== undefined) target.password = source.password
    // TextFieldStyle-specific property
    if (source.textForegroundGradient !== undefined) target.textForegroundGradient = source.textForegroundGradient
    // PlaceholderOptions properties
    if (source.placeholderText !== undefined) target.placeholderText = source.placeholderText
    if (source.placeholderCloseOnFocus !== undefined) target.placeholderCloseOnFocus = source.placeholderCloseOnFocus
    if (source.placeholderTextStyle !== undefined) target.placeholderTextStyle = source.placeholderTextStyle
    // TextFieldOptions event handlers
    if (source.onSelectionRectsChanged !== undefined) target.onSelectionRectsChanged = source.onSelectionRectsChanged
    if (source.onParagraphUpdated !== undefined) target.onParagraphUpdated = source.onParagraphUpdated
    if (source.onValueCommitted !== undefined) target.onValueCommitted = source.onValueCommitted
    if (source.onValueChanged !== undefined) target.onValueChanged = source.onValueChanged
    if (source.onCopy !== undefined) target.onCopy = source.onCopy
    if (source.onPaste !== undefined) target.onPaste = source.onPaste
    if (source.onCut !== undefined) target.onCut = source.onCut
    // TextStyle-specific properties (TextStyle extends Style, but appendDefinedStyle doesn't handle these)
    if (source.textShadow !== undefined) target.textShadow = source.textShadow
    if (source.fontSize !== undefined) target.fontSize = source.fontSize
    if (source.fontStyle !== undefined) target.fontStyle = source.fontStyle
    if (source.fontFamily !== undefined) target.fontFamily = source.fontFamily
    if (source.oneline !== undefined) target.oneline = source.oneline
    if (source.layouter !== undefined) target.layouter = source.layouter
    if (source.strikeThrough !== undefined) target.strikeThrough = source.strikeThrough
    if (source.underline !== undefined) target.underline = source.underline
    if (source.thicknessMultiplier !== undefined) target.thicknessMultiplier = source.thicknessMultiplier
    if (source.textOverflow !== undefined) target.textOverflow = source.textOverflow
    if (source.lineSpacing !== undefined) target.lineSpacing = source.lineSpacing
    if (source.letterSpacing !== undefined) target.letterSpacing = source.letterSpacing
    if (source.textAlign !== undefined) target.textAlign = source.textAlign
    if (source.maxLines !== undefined) target.maxLines = source.maxLines
    if (source.selectable !== undefined) target.selectable = source.selectable
    if (source.selectionBackground !== undefined) target.selectionBackground = source.selectionBackground
    if (source.typeface !== undefined) target.typeface = source.typeface
}

@memo
export function SelectionStyle(focused: boolean): Style {
    return (focused ? ThemeStyle("TextField", "FocusedSelection") : ThemeStyle("TextField", "NotFocusedSelection"))
}
