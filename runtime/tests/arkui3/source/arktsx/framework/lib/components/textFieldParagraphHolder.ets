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

import {
    Rect,
    RectExt,
    Canvas,
    Paint,
    BlendMode,
    Paragraph,
    TextBox,
    PlaceholderStyle,
    ParagraphBuilder,
    Direction,
    RectHeightMode,
    RectWidthMode,
    RoundedRectangle,
    TextStyle as SkTextStyle,
    ParagraphStyle,
    TextDecorationStyle,
    PlaceholderAlignment, BaselineMode,
} from "arktsx.graphics"
import {
    scheduleCallback,
} from "arkui.incremental.runtime"
import {
    Span,
    Size,
    size,
} from "../layout"
import {
    TextCoreNode,
    ParagraphHolder
} from "./text"
import { apply, endsWith, split } from "../utils/tools"
import { detectTextDirection, TextDirection } from "../i18n/locale"
import {
    FontLoader,
    Color,
} from "../graphics"
import {
    PASSWORD_TRANSFORM,
    TextFieldStyle,
} from "./textFieldStyle"

const NO_TRANSFORM = (value: string) => value

export class TextFieldCoreNode extends TextCoreNode {
    constructor(type: number = 1) {
        super(type.toInt())
    }
    public selection: Span = Span.empty()
    public selectionForeground: Color = Color.White
    public textTransform: (value: string) => string = NO_TRANSFORM
    public multiline: boolean = false
    public onSelectionRectsChanged?: (rects: TextBox[]) => void = undefined
    public onParagraphUpdated?: (paragraph: Paragraph) => void = undefined

    applyTextFieldCoreOptions(
        selection: Span,
        selectionBackground: Color,
        selectionForeground: Color,
        textStyle?: TextFieldStyle,
    ): void {
        let invalidated = false
        let sideEffect = (): void => { invalidated = true }
        this.selection = apply(this.selection, selection, sideEffect)
        this.textOptions.selectionBackground = apply(this.textOptions.selectionBackground, selectionBackground, sideEffect)
        this.selectionForeground = apply(this.selectionForeground, selectionForeground, sideEffect)
        this.textTransform = apply(this.textTransform, textStyle?.password === true ? PASSWORD_TRANSFORM : (textStyle?.textTransform ?? NO_TRANSFORM), sideEffect)
        this.multiline = apply(this.multiline, textStyle?.multiline ?? false, sideEffect)
        this.onSelectionRectsChanged = apply(this.onSelectionRectsChanged, textStyle?.onSelectionRectsChanged, sideEffect)
        this.onParagraphUpdated = apply(this.onParagraphUpdated, textStyle?.onParagraphUpdated, sideEffect)
        if (invalidated) {
            this.requestRedraw()
        }
    }
}

export class TextFieldParagraphHolder extends ParagraphHolder<TextFieldCoreNode> {
    private selection: Span = Span.empty()
    private selectionForeground: Paint = Paint.make()
    private selectionRects: TextBox[] = []
    private _placeholderSize: Size = Size.Zero

    private glyphCount: int = 0

    constructor(component: TextFieldCoreNode) {
        super(component, component.textTransform)

        this.selection = component.selection

        this.selectionBackground.blendMode = BlendMode.DST_OVER
        this.selectionBackground.isAntiAlias = false
        this.selectionForeground.color = component.selectionForeground.value
        this.selectionForeground.blendMode = BlendMode.SRC_IN
    }

    override draw(canvas: Canvas, rect: RoundedRectangle): void {
        if (this.selectionRects.length > 0) {
            canvas.saveLayer(Paint.make())
        }

        super.draw(canvas, rect)

        for (const selectionBox of this.selectionRects) {
            const selectionRect: Rect = selectionBox.rect
            const width = selectionRect.right - selectionRect.left
            const height = selectionRect.bottom - selectionRect.top
            if (width > 0 && height > 0) {
                canvas.drawRect(selectionRect.left, Math.ceil(selectionRect.top).toFloat(), selectionRect.right, Math.ceil(selectionRect.bottom).toFloat() + 1, this.selectionForeground)
            }
        }

        for (const selectionBox of this.selectionRects) {
            const selectionRect: Rect = selectionBox.rect
            const width = selectionRect.right - selectionRect.left
            const height = selectionRect.bottom - selectionRect.top
            if (width > 0 && height > 0) {
                canvas.drawRect(selectionRect.left, Math.ceil(selectionRect.top).toFloat(), selectionRect.right, Math.ceil(selectionRect.bottom).toFloat() + 1, this.selectionBackground)
            }
        }

        if (this.selectionRects.length > 0) {
            canvas.restore()
        }
    }

    get placeholderSize(): Size {
        if (this._placeholderSize == Size.Zero) {
            let options = this.component.textOptions

            let style = SkTextStyle.make()
            style.setFontFamilies(FontLoader.resolve(options.typeface))
            style.setFontStyle(options.fontStyle)
            style.fontSize = options.fontSize.toFloat()

            let builder = ParagraphBuilder.make(ParagraphStyle.make(), FontLoader.fontCollection)
            let paragraph = builder.pushStyle(style).addText(" ").popStyle().build()
            builder.close()

            paragraph.layout(options.fontSize.toFloat())
            let boxes = paragraph.getRectsForRange(0, 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            if (boxes.length == 1) {
                const rect = boxes[0].rect
                this._placeholderSize = size(rect.right - rect.left, rect.bottom - rect.top)
            }
        }
        return this._placeholderSize
    }

    override measure(layoutWidth: number, availableHeight: number = Infinity): Size {
        let result = super.measure(layoutWidth, availableHeight) // Does paragraph layout
        const selectionRects: TextBox[] = this.selection.isEmpty() ? [] :
            this.paragraph.getRectsForRange(this.selection.from, this.selection.to, RectHeightMode.TIGHT, RectWidthMode.TIGHT)

        if (!this.sameRects(selectionRects, this.selectionRects)) {
            this.selectionRects = selectionRects
            const handler = this.component.onSelectionRectsChanged
            if (handler) {
                scheduleCallback(() => handler(selectionRects))
            }
        }

        return size(result.width, Math.max(result.height, this.defaultLineHeight))
    }

    private sameRects(a: TextBox[], b: TextBox[]): boolean {
        if (a.length != b.length) return false

        for (let i = 0; i < a.length; i++) {
            if (!RectExt.equals(a[i].rect, b[i].rect)) {
                return false
            }
        }
        return true
    }

    override maybeUpdate(): void {
        if (this.textTransform !== this.component.textTransform ||
            !this.selection.equals(this.component.selection) ||
            this.selectionForeground.color !== this.component.selectionForeground.value) {

            this.selection = this.component.selection
            this.textTransform = this.component.textTransform
            this.selectionForeground.color = this.component.selectionForeground.value
        }

        let options = this.component.textOptions
        if (options.typeface !== this.typeface ||
            options.fontStyle !== this.fontStyle ||
            options.fontSize !== this.fontSize) {
            this._placeholderSize = Size.Zero
        }

        super.maybeUpdate()
    }

    override get paragraphLength(): int {
        return this.glyphCount
    }

    protected override createParagraph(): Paragraph {
        const style: SkTextStyle = SkTextStyle.make()
        style.setFontFamilies(FontLoader.resolve(this.typeface))
        style.setFontStyle(this.fontStyle)
        style.fontSize = this.fontSize.toFloat()
        style.color = this.foreground.value
        style.setDecorationStyle(this.underline, false, this.strikeThrough, false, this.foreground.value, TextDecorationStyle.SOLID, this.thicknessMultiplier.toFloat())
        if (this.lineSpacing > 1.0) {
            style.setHeight(true, this.lineSpacing.toFloat())
        }

        const paragraphStyle = ParagraphStyle.make()
        paragraphStyle.direction = detectTextDirection(this.text) === TextDirection.RTL
            ? Direction.RTL : Direction.LTR
        const builder = ParagraphBuilder.make(paragraphStyle, FontLoader.fontCollection).pushStyle(style)
        const lines = split(this.text, "\n")

        this.glyphCount = 0
        if (lines.length > 0) {
            for (let i = 0; i < lines.length; i++) {
                const lineLength = lines[i].length
                if (lineLength > 0) {
                    builder.addText(lines[i])
                    this.glyphCount += lineLength
                } else {
                    builder.addPlaceholder(new PlaceholderStyle(this.placeholderSize.width.toFloat(), this.placeholderSize.height.toFloat(), PlaceholderAlignment.TOP, BaselineMode.ALPHABETIC, 0.0f))
                    this.glyphCount++
                }

                if (i < lines.length - 1) {
                    builder.addText("\n")
                    this.glyphCount++
                }
            }
        }

        if (endsWith(this.text, "\n")) {
            builder.addText("\n")
            this.glyphCount++
        }

        const paragraph = builder.popStyle().build()
        builder.close()

        const onParagraphUpdated = this.component.onParagraphUpdated
        if (onParagraphUpdated) {
            scheduleCallback(() => onParagraphUpdated(paragraph))
        }
        return paragraph
    }
}
