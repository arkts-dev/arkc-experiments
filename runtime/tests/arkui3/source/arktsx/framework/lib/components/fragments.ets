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
import { FontStyle, PlaceholderAlignment, Typeface } from "arktsx.graphics"
import { IncrementalNode, NodeAttach, contextNode, rememberAsyncState } from "arkui.incremental.runtime"
import { ComponentType } from "./types"
import { apply } from "../utils/tools"
import { TextCoreNode } from "./text"
import { Color } from "../graphics/color"
import { FontFamily, FontLoader } from "../graphics/fonts"
import { ImagePainter, imagePainterState } from "../graphics/imagePainter"
import { Component, UseComponentInfo } from "./component"

export enum TextCase {
    Normal, Upper, Lower
}
/**
 * The text fragment styling parameters
 */
export class TextFragmentOptions {
    color?: Color
    decorationColor?: Color
    letterSpacing?: number
    fontSize?: number
    fontStyle?: FontStyle
    textCase?: TextCase
    underline?: boolean
    overline?: boolean
    strikeThrough?: boolean
    thicknessMultiplier?: number
    lineSpacing?: number
    fontFamily?: FontFamily
    typeface?: Typeface
    // Fields for compatibility with ImageFragment:
    width?: number
    height?: number
    alignment?: PlaceholderAlignment

    merge(other: TextFragmentOptions): TextFragmentOptions {
        const result = new TextFragmentOptions()
        this.mergeTo(result)
        other.mergeTo(result)
        return result
    }

    mergeTo(to: TextFragmentOptions): void  {
        if (this.color != undefined) to.color = this.color
        if (this.decorationColor != undefined) to.decorationColor = this.decorationColor
        if (this.letterSpacing != undefined) to.letterSpacing = this.letterSpacing
        if (this.fontSize != undefined) to.fontSize = this.fontSize
        if (this.fontStyle != undefined) to.fontStyle = this.fontStyle
        if (this.textCase != undefined) to.textCase = this.textCase
        if (this.underline != undefined) to.underline = this.underline
        if (this.overline != undefined) to.overline = this.overline
        if (this.strikeThrough != undefined) to.strikeThrough = this.strikeThrough
        if (this.thicknessMultiplier != undefined) to.thicknessMultiplier = this.thicknessMultiplier
        if (this.lineSpacing != undefined) to.lineSpacing = this.lineSpacing
        if (this.fontFamily != undefined) to.fontFamily = this.fontFamily
        if (this.typeface != undefined) to.typeface = this.typeface
        if (this.width != undefined) to.width = this.width
        if (this.height != undefined) to.height = this.height
        if (this.alignment != undefined) to.alignment = this.alignment
    }
}

export class TextFragmentNode extends IncrementalNode {
    private _text: string = ""
    public image: undefined = undefined

    constructor() {
        super(ComponentType.TextFragmentNode)
    }

    get text(): string {
        return TextFragmentNode.toTextCase(this._text, this.options.textCase)
    }

    set text(value: string) {
        if (this._text !== value) {
            this._text = value
            this.requestRedraw()
        }
    }

    private static toTextCase(text: string, type?: TextCase): string {
        if (!type) return text
        switch (type) {
            case TextCase.Lower: {
                return text.toLowerCase()
            }
            case TextCase.Upper: {
                return text.toUpperCase()
            }
            default:
                return text
        }
    }

    public options: TextFragmentOptions = {
        color: undefined,
        decorationColor: undefined,
        letterSpacing: undefined,
        fontSize: 14,
        fontStyle: FontStyle.NORMAL,
        textCase: TextCase.Normal,
        underline: false,
        overline: false,
        strikeThrough: false,
        thicknessMultiplier: 1.0,
        lineSpacing: 1.0,
        fontFamily: FontFamily.Default,
        typeface: undefined
    }

    applyOptions(addend: TextFragmentOptions): void {
        let invalidated = false
        let sideEffect = () => { invalidated = true }
        this.options.color = apply(this.options.color, addend.color, sideEffect)
        this.options.decorationColor = apply(this.options.decorationColor, addend.decorationColor, sideEffect)
        this.options.letterSpacing = apply(this.options.letterSpacing, addend.letterSpacing, sideEffect)
        this.options.fontSize = apply(this.options.fontSize, addend.fontSize, sideEffect)
        this.options.fontStyle = apply(this.options.fontStyle, addend.fontStyle, sideEffect)
        this.options.textCase = apply(this.options.textCase, addend.textCase, sideEffect)
        this.options.underline = apply(this.options.underline, addend.underline, sideEffect)
        this.options.overline = apply(this.options.overline, addend.overline, sideEffect)
        this.options.strikeThrough = apply(this.options.strikeThrough, addend.strikeThrough, sideEffect)
        this.options.thicknessMultiplier = apply(this.options.thicknessMultiplier, addend.thicknessMultiplier, sideEffect)
        this.options.lineSpacing = apply(this.options.lineSpacing, addend.lineSpacing, sideEffect)
        this.options.fontFamily = apply(this.options.fontFamily, addend.fontFamily, sideEffect)

        if (invalidated) {
            this.requestRedraw()
        }
    }

    requestRedraw(): void {
        // @SuppressWarnings("redundant-non-null-assertion")
        for (let node = this.parent; node; node = node!.parent) {
            // @SuppressWarnings("redundant-non-null-assertion")
            if (node!.isKind(ComponentType.TextCoreNode)) {
                const container = node as TextCoreNode
                container.requestRedraw()
                container.isFragmentsUpdated = true
                break
            }
        }
    }

    applyTypeface(typeface?: Typeface): void {
        let invalidated = false
        let sideEffect = () => { invalidated = true }
        this.options.typeface = apply(this.options.typeface, typeface, sideEffect)
        if (invalidated) {
            this.requestRedraw()
        }
    }
}

@memo
export function UseTextFragmentOptions(options: TextFragmentOptions): void {
    contextNode<TextFragmentNode>(ComponentType.TextFragmentNode, "UseTextFragmentOptions")
        .applyOptions(options)

    if (options.fontFamily) {
        const typeface = rememberAsyncState(() => FontLoader.load(options.fontFamily))
        contextNode<TextFragmentNode>(ComponentType.TextFragmentNode, "SetTextFragmentTypeface")
            .applyTypeface(typeface.value)
    }
}

@memo
function SetTextFragment(text: string) {
    contextNode<TextFragmentNode>(ComponentType.TextFragmentNode, "SetTextFragment")
        .text = text
}

@memo
export function TextFragment(
    text: string,
    options?: TextFragmentOptions,
    @memo
    content?: () => void
): void {
    NodeAttach(() => new TextFragmentNode(), () => {
        SetTextFragment(text)
        // @SuppressWarnings("redundant-non-null-assertion")
        if (options) UseTextFragmentOptions(options!)
        content?.()
    })
}

const defaultOptions : TextFragmentOptions = {
    letterSpacing: undefined,
    fontSize: 14,
    lineSpacing: 1.0,
    color: undefined,
    decorationColor: undefined,
    fontStyle: FontStyle.NORMAL,
    textCase: TextCase.Normal,
    underline: false,
    overline: false,
    strikeThrough: false,
    thicknessMultiplier: 1.0,
    fontFamily: FontFamily.Default,
    typeface: undefined
}

export class ImageFragmentNode extends IncrementalNode {
    public _image: ImagePainter | undefined
    public text: string = ""

    constructor() {
        super(ComponentType.ImageFragmentNode)
    }

    get image(): ImagePainter | undefined {
        return this._image
    }

    set image(value: ImagePainter | undefined) {
        if (this._image !== value) {
            this._image = value
            this.requestRedraw()
        }
    }

    public options: TextFragmentOptions = defaultOptions.merge({
        width: 25,
        height: 25,
        alignment: PlaceholderAlignment.MIDDLE
    } as TextFragmentOptions)

    applyOptions(addend: TextFragmentOptions): void {
        let invalidated = false
        let sideEffect = () => { invalidated = true }
        this.options.width = apply(this.options.width, addend.width, sideEffect)
        this.options.height = apply(this.options.height, addend.height, sideEffect)
        this.options.alignment = apply(this.options.alignment, addend.alignment, sideEffect)
        if (invalidated) {
            this.requestRedraw()
        }
    }

    requestRedraw(): void {
        // @SuppressWarnings("redundant-non-null-assertion")
        for (let node = this.parent; node != undefined; node = node!.parent) {
            // @SuppressWarnings("redundant-non-null-assertion")
            if (node!.isKind(ComponentType.TextCoreNode)) {
                const container = node as TextCoreNode
                container.requestRedraw()
                container.isFragmentsUpdated = true
                break
            }
        }
    }
}

@memo
export function UseImageFragmentOptions(
    options: TextFragmentOptions
): void {
    contextNode<ImageFragmentNode>(ComponentType.ImageFragmentNode, "UseImageFragmentOptions")
        .applyOptions(options)
}

@memo
function SetImageFragment(painter: ImagePainter | undefined) {
    contextNode<ImageFragmentNode>(ComponentType.ImageFragmentNode, "SetImageFragment")
        .image = painter
}

@memo
export function ImageFragment(
    url: string,
    options?: TextFragmentOptions,
    @memo
    content?: () => void
): void {
    const painter = imagePainterState(url)
    NodeAttach(() => new ImageFragmentNode(), () => {
        SetImageFragment(painter.value)
        if (options) {
            // @SuppressWarnings("redundant-non-null-assertion")
            UseImageFragmentOptions(options!)
        }
    })
}
