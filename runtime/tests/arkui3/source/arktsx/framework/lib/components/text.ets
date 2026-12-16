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
import { assert } from 'debug'
import {
    Alignment,
    Canvas,
    ClipMode,
    Direction,
    FontSlant,
    FontStyle,
    FontWidth,
    FontWeight,
    ImageFilter,
    Paint,
    PaintMode,
    Paragraph,
    ParagraphBuilder,
    ParagraphStyle,
    Platform,
    Rectangle,
    RectHeightMode,
    RectWidthMode,
    RoundedRectangle,
    RectExt,
    TextStyle as SkTextStyle,
    Typeface,
    RecorderType,
    IRect,
    TextDecorationStyle
} from "arktsx.graphics"
import { Color } from "../graphics/color"
import { Size, size } from "../layout/size"
import { VerticalAlignment } from "../layout/alignment"
import {
    NodeAttach,
    RuntimeProfiler,
    contextNode,
    remember,
    rememberAsyncStateWithKey,
    RunEffect,
    rememberMutableState
} from "arkui.incremental.runtime"
import { ComponentNode, UseLayout, UseStyle, UseComponentInfo } from "./component"
import { ThemeStyle } from "../theme/theme"
import { Layout } from "../layout/layout"
import {
    BOUNDS_TOLERANCE,
    LayoutRect,
    LayoutViolation,
    TextCroppedHorizontallyViolation,
    TextCroppedVerticallyViolation,
    TextExceedsMaxLinesViolation,
    snippet,
} from "../layout/layoutViolation"
import { Indents } from "../layout/indents"
import { Constraints } from "../layout/constraints"
import { detectTextDirection, TextDirection } from "../i18n/locale"
import { apply } from "../utils/tools"
import { anyFontScale } from "../utils/fontScale"
import { FontFamily, FontLoader } from "../graphics/fonts"
import { ComponentStyle, Style, appendDefinedStyle } from "./style"
import { getHeightForConstraints, getWidthForConstraints, setNodePosition, setNodeSize } from "../layout/utils"
import { ComponentType } from "./types"
import { SemanticsDirtyTracker } from "../accessibility/semanticsDirty"
import { TextFragmentNode, ImageFragmentNode } from "./fragments"
import { SizePolicy } from "../layout/policy"
import { position, Position } from "../layout/position"
import { AmbientSelection, SelectionContext, SelectionPosition } from "../selection/selectionContext"
import { ImagePainter } from "../graphics/imagePainter"
import { Shadow, ShadowType } from "../graphics/shadow"
import { ComponentDrawer, DrawOperator } from "../render/drawer"

/*
Controls how [Text] measures its width when a fixed width is not set.

[MaxIntrinsic]: width is the intrinsic width of the full text (no wrapping).
  Good for short labels that should not break.
[LongestLine]: width is the longest actual line after wrapping at
  available space. Good for multi-line text.
*/
export enum TextLayouterType {
    /** Use intrinsic (unwrapped) text width. */
    MaxIntrinsic,
    /** Use the longest wrapped line width. */
    LongestLine,
}

/*
Horizontal text alignment within its bounding box.

[Start]: aligned to the leading edge of the writing direction.
[Center]: centered horizontally.
[End]: aligned to the trailing edge of the writing direction.

Used in [TextStyle.textAlign] and [TextOptions].
*/
export enum TextAlignment {
    /** Leading edge — respects writing direction. */
    Start,
    /** Horizontally centered. */
    Center,
    /** Trailing edge — opposite of [Start]. */
    End
}

/**
 * The text styling parameters
 */
export interface TextOptions {
    // TODO: add custom font, size, shadow and other related text
    // rendering features support
    // @SuppressWarnings("optional-interface-property")
    textShadow?: Shadow
    fontSize: number
    fontStyle: FontStyle
    fontFamily: FontFamily
    oneline: boolean
    layouter: TextLayouterType
    strikeThrough: boolean
    underline: boolean
    thicknessMultiplier: number
    textOverflow: TextOverflow
    lineSpacing: number
    // @SuppressWarnings("optional-interface-property")
    letterSpacing?: number
    textAlign: TextAlignment
    // @SuppressWarnings("optional-interface-property")
    maxLines?: number
    // @SuppressWarnings("optional-interface-property")
    selectable?: boolean
    // @SuppressWarnings("optional-interface-property")
    selectionBackground?: Color
    // @SuppressWarnings("optional-interface-property")
    textStroke?: Color
    // @SuppressWarnings("optional-interface-property")
    textStrokeWidth?: number
    // @SuppressWarnings("optional-interface-property")
    minFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    maxFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    fontScaleMode?: FontScaleMode
    // @SuppressWarnings("optional-interface-property")
    minFontScale?: number
    // @SuppressWarnings("optional-interface-property")
    maxFontScale?: number
}

/**
 * How the font scale (accessibility text size multiplier) is resolved.
 *
 * [FollowSystem]: use the application/system font scale as-is (default).
 * [Custom]: clamp the application font scale to the [minFontScale]..[maxFontScale]
 *   range declared on the text style.
 */
export enum FontScaleMode {
    /** Use the application/system font scale unchanged. */
    FollowSystem,
    /** Clamp the font scale to the custom min/max range. */
    Custom
}

/**
 * True where a break is allowed to fall — whitespace, or directly after a
 * hyphen (a compound word is two words for this purpose).
 */
function isWordBreak(text: string, at: int): boolean {
    // Char codes rather than Char values: ArkTS compares Char against nothing.
    const next: number = text.charCodeAt(at)
    if (next === 32 || next === 9 || next === 10 || next === 13) return true
    const previous: number = text.charCodeAt(at - 1)
    return previous === 45 || previous === 47 // '-' or '/'
}

/**
 * Scripts written without spaces between words. Their line breaks fall between
 * characters, which is correct for them and cannot be told from a mid-word
 * break by looking at the text alone.
 */
function hasUnspacedScript(text: string): boolean {
    for (let index = 0; index < text.length; index++) {
        const code = text.charCodeAt(index)
        const cjk = (code >= 0x3040 && code <= 0x30FF)
            || (code >= 0x3400 && code <= 0x4DBF)
            || (code >= 0x4E00 && code <= 0x9FFF)
            || (code >= 0xF900 && code <= 0xFAFF)
            || (code >= 0xAC00 && code <= 0xD7AF)
            || (code >= 0x20000 && code <= 0x2FA1F)
        if (cjk) return true
    }
    return false
}

export enum TextOverflow {
    /** Clip text at the bounding rect edge. Content beyond is not visible. */
    Clip,
    /** Add "…" at the end when text overflows. */
    Ellipsis,
    /** Allow text to paint outside its bounding rect. No clipping. */
    Overflow,
    /** Allow text to overflow and extend the node's size to fit. For chips and
        internal components. @experimental */
    WrappingOverflow
}

/**
 * Creates the new text style.
 *
 * @param fontSize - text font size
 * @param fontStyle - text font style
 * @param oneline - true to draw one line text
 * @param strikeThrough - true to draw strike through text
 * @param underline - true to draw underlined text
 * @param thicknessMultiplier - multiplier for thickness of underline of strikeThrough lines
 * @param layouter - text layouter type
 * @param textOverflow - text overflow behavior, see {@link TextOverflow}
 * @param lineSpacing - interline spacing. Coefficient related to fontSize. 1.0 means default spacing.
 * @param textAlign - horizontal text alignment.
 * @param maxlines - maximum lines of the text.
 * @param textShadow - text shadow
 * @returns the new text options
 */
export function textOptions(fontSize: number = 14,
    fontStyle: FontStyle = FontStyle.NORMAL,
    fontFamily: FontFamily = FontFamily.Default,
    oneline: boolean = false,
    underline: boolean = false,
    strikeThrough: boolean = false,
    thicknessMultiplier: number = 1.0,
    layouter: TextLayouterType = TextLayouterType.LongestLine,
    textOverflow: TextOverflow = TextOverflow.Clip,
    lineSpacing: number = 1.0,
    letterSpacing: number | undefined = undefined,
    textAlign: TextAlignment = TextAlignment.Start,
    maxLines?: number,
    textShadow?: Shadow,
    textStroke?: Color,
    textStrokeWidth?: number,
    minFontSize?: number,
    maxFontSize?: number,
    fontScaleMode?: FontScaleMode,
    minFontScale?: number,
    maxFontScale?: number): TextOptions {
    const result: TextOptions = {
        fontSize: fontSize,
        fontStyle: fontStyle,
        fontFamily: fontFamily,
        oneline: oneline,
        layouter: layouter,
        strikeThrough: strikeThrough,
        underline: underline,
        thicknessMultiplier: thicknessMultiplier,
        textOverflow: textOverflow,
        lineSpacing: lineSpacing,
        letterSpacing: letterSpacing,
        textAlign: textAlign,
        maxLines: maxLines,
        textShadow: textShadow,
        textStroke: textStroke,
        textStrokeWidth: textStrokeWidth,
        minFontSize: minFontSize,
        maxFontSize: maxFontSize,
        fontScaleMode: fontScaleMode,
        minFontScale: minFontScale,
        maxFontScale: maxFontScale,
    }

    return result
}


/*
Type-narrowing helper for [TextStyle].

The ArkTS compiler cannot infer [TextStyle] for an inline object literal
when the target field is declared as optional `TextStyle | undefined`
(e.g. [ButtonOptions.textStyle], [Style.padding]-adjacent nested styles),
reporting ESE0063. Wrap the literal with this helper to give the compiler
an explicit type:

```ets
Button({
    text: "OK",
    textStyle: textStyle({ fontSize: 24, color: Color.Red })
})
```

This is the [TextStyle] counterpart to the [indents] helper used for
[Style.padding]. Both let you keep style construction inline without
pre-declaring module-level constants.

@param style - the text style fields to wrap
@returns the same object, typed as [TextStyle]
*/
export function textStyle(style: TextStyle): TextStyle {
    return style
}


export class TextDrawer<NodeType extends TextCoreNode = TextCoreNode> extends ComponentDrawer {
    public paragraphHolder?: ParagraphHolder<NodeType>
    textOptions: TextCoreOptions = {
        fontStyle: FontStyle.NORMAL,
        fontSize: 14,
        fontFamily: FontFamily.Default,
        oneline: false,
        strikeThrough: false,
        underline: false,
        thicknessMultiplier: 1.0,
        layouter: TextLayouterType.LongestLine,
        textOverflow: TextOverflow.Clip,
        lineSpacing: 1.0,
        textAlign: TextAlignment.Start,
        selectable: false,
        selectionBackground: Color.DeepSkyBlue,
        typeface: undefined,
        textStroke: undefined,
        textStrokeWidth: 0,
    }

    constructor() {
        super(RecorderType.InnerRaster)
    }

    // TextCore cannot draw shadow based on light point and we need to
    // define coefficients for correction between shadow based on
    // light points and shadows based on blur.
    private defaultLightElevationOffset = 0.1
    private defaultLightElevationRadius = 0.15
    private _shadow?: Shadow
    shadowPaint?: Paint
    private _textStrokePaint?: Paint
    private _cachedStrokeColor?: Color
    private _cachedStrokeWidth?: number
    protected override makePainter(node: ComponentNode): Paint | undefined {
        let textShadow = this.textOptions.textShadow
        if (textShadow) {
            let createShadow = false
            if (this.shadowPaint) {
                if (this._shadow?.equals(textShadow) !== true) {
                    this._shadow = textShadow
                    this.shadowPaint!.reset()
                    createShadow = true
                }
            } else {
                this.shadowPaint = Paint.make()
                this._shadow = textShadow
                createShadow = true
            }
            if (createShadow) {
                const options = this._shadow!
                let x = 0.0f
                let y = options.elevation * this.defaultLightElevationOffset.toFloat()
                let radius = options.elevation * this.defaultLightElevationRadius
                // @SuppressWarnings("non-exhaustive-switch")
                switch (options.type) {
                    case ShadowType.Blur:
                    case ShadowType.Inner: {
                        x = options.offset.x
                        y = options.offset.y
                        radius = options.radius
                        break
                    }
                }
                this.shadowPaint!.imageFilter = ImageFilter.makeDropShadow(
                    x,
                    y.toFloat(),
                    radius.toFloat(),
                    radius.toFloat(),
                    options.color.value,
                    this.shadowPaint!.imageFilter!,
                    new IRect(
                        this.rect!.left.toInt(),
                        this.rect!.top.toInt(),
                        this.rect!.right.toInt(),
                        this.rect!.bottom.toInt()
                    )
                )
            }
            return this.shadowPaint
        }
        return undefined
    }

    override drawComponent(canvas: Canvas, node: ComponentNode): void {
        if (node.style.color.alpha != 0 && node.style.shadow?.type != ShadowType.Inner) {
            DrawOperator.shadow(canvas, this, node.style.shadow)
        }

        const rect = this.updateRect(node)

        // Draw text stroke rectangle at component bounds (before padding translation).
        // Inset by half stroke width: PaintMode.STROKE centers the line on the rect
        // boundary, so we shift inward to keep the full stroke inside the component box.
        const strokeW = this.textOptions.textStrokeWidth ?? 0
        const strokeC = this.textOptions.textStroke
        if (strokeW > 0 && strokeC !== undefined && strokeC.alpha !== 0) {
            let strokePaint = this._textStrokePaint
            if (!strokePaint) {
                strokePaint = Paint.make()
                this._textStrokePaint = strokePaint
            }
            if (this._cachedStrokeColor?.value !== strokeC.value || this._cachedStrokeWidth !== strokeW) {
                strokePaint.reset()
                strokePaint.mode = PaintMode.STROKE
                strokePaint.strokeWidth = strokeW.toFloat()
                strokePaint.color = strokeC.value
                strokePaint.isAntiAlias = true
                this._cachedStrokeColor = strokeC
                this._cachedStrokeWidth = strokeW
            }
            const half: float = (strokeW.toFloat() / 2.0).toFloat()
            const strokeRect = RoundedRectangle.makeLTRB(
                rect.left + half,
                rect.top + half,
                rect.right - half,
                rect.bottom - half,
                rect.radii
            )
            canvas.drawRRect(strokeRect, strokePaint)
        }

        let padding = node.style.padding
        let needTranslate = padding.start != 0 || padding.top != 0
        if (needTranslate) {
            canvas.translate(padding.start.toFloat(), padding.top.toFloat());
        }
        // Where the text sits when the box is taller than it. The paragraph is
        // laid out from the box's top edge, and `alignment` is read by a node's
        // *parent* to place the node — never by the node to place its own text —
        // so a leaf told to fill its box (a card cell, a button's label) drew its
        // glyphs along the top edge of a box it had been asked to fill. A box
        // with no spare height, which is the fitted-text case, shifts not at all.
        const boxHeight: number = (rect.bottom - rect.top) - padding.amountByY
        const holder: ParagraphHolder<NodeType> | undefined = this.paragraphHolder
        const textHeight: number = holder === undefined ? boxHeight : holder.paragraph.height
        const spare: number = boxHeight - textHeight
        let shift: number = 0
        if (spare > 0) {
            const vertical = node.style.verticalAlignment
            if (vertical === VerticalAlignment.Center) {
                shift = spare / 2
            } else if (vertical === VerticalAlignment.Bottom) {
                shift = spare
            }
        }
        if (shift > 0) {
            canvas.translate(0, shift.toFloat())
        }
        this.paragraphHolder?.draw(canvas, rect)
        if (shift > 0) {
            canvas.translate(0, (-shift).toFloat())
        }
        if (node.style.shadow?.type == ShadowType.Inner) {
            DrawOperator.shadow(canvas, this, node.style.shadow)
        }
    }
}

/*
Text styling properties. Extends [Style] (so [Style.color], [Style.padding],
etc. work) with text-specific options.

All fields are optional — unset fields fall back to theme defaults or
component defaults. Use alongside the [Text] component or [Button.textStyle].

```ets
Text("Hello", {
  fontSize: 24,
  fontStyle: FontStyle.BOLD,
  color: Color.Black,
  maxLines: 2,
  textOverflow: TextOverflow.Ellipsis
})
```

See also: [Text], [ButtonOptions.textStyle], [FontStyle], [FontFamily], [Color]
*/
export interface TextStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    textShadow?: Shadow
    // @SuppressWarnings("optional-interface-property")
    fontSize?: number
    // @SuppressWarnings("optional-interface-property")
    fontStyle?: FontStyle
    // @SuppressWarnings("optional-interface-property")
    fontFamily?: FontFamily
    // @SuppressWarnings("optional-interface-property")
    oneline?: boolean
    // @SuppressWarnings("optional-interface-property")
    layouter?: TextLayouterType
    // @SuppressWarnings("optional-interface-property")
    strikeThrough?: boolean
    // @SuppressWarnings("optional-interface-property")
    underline?: boolean
    // @SuppressWarnings("optional-interface-property")
    thicknessMultiplier?: number
    // @SuppressWarnings("optional-interface-property")
    textOverflow?: TextOverflow
    // @SuppressWarnings("optional-interface-property")
    lineSpacing?: number
    // @SuppressWarnings("optional-interface-property")
    letterSpacing?: number
    // @SuppressWarnings("optional-interface-property")
    textAlign?: TextAlignment
    // @SuppressWarnings("optional-interface-property")
    maxLines?: number
    // @SuppressWarnings("optional-interface-property")
    selectable?: boolean
    // @SuppressWarnings("optional-interface-property")
    selectionBackground?: Color
    // @SuppressWarnings("optional-interface-property")
    typeface?: Typeface
    // @SuppressWarnings("optional-interface-property")
    textStroke?: Color
    // @SuppressWarnings("optional-interface-property")
    textStrokeWidth?: number
    // @SuppressWarnings("optional-interface-property")
    minFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    maxFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    fontScaleMode?: FontScaleMode
    // @SuppressWarnings("optional-interface-property")
    minFontScale?: number
    // @SuppressWarnings("optional-interface-property")
    maxFontScale?: number
}

export class ParagraphHolder<NodeType extends TextCoreNode> {
    public imagePlacement: Rectangle[] = []
    public imageList: (ImagePainter | undefined)[] = []
    protected _paragraph?: Paragraph
    private _text: string
    protected fontSize: number
    protected fontStyle: FontStyle
    protected typeface?: Typeface
    protected foreground: Color
    protected underline: boolean
    protected strikeThrough: boolean
    protected lineSpacing: number
    protected letterSpacing?: number
    protected textAlign: TextAlignment
    protected maxLines?: number
    protected thicknessMultiplier: number
    protected overflow: TextOverflow = TextOverflow.Overflow
    protected selectionBackground: Paint = Paint.make()

    // Font auto-scale fields
    protected minFontSize?: number
    protected maxFontSize?: number
    protected fontScaleMode: FontScaleMode = FontScaleMode.FollowSystem
    protected minFontScale?: number
    protected maxFontScale?: number
    protected appFontScale: number = 1.0
    /** Font scale multiplier after applying the custom clamp (effectiveScale). */
    protected effectiveScale: number = 1.0
    /** Font size actually used to build the paragraph (after adaptive + scale). */
    protected effectiveFontSize: number
    /** The effective font size the cached [_paragraph] was built at. */
    private builtFontSize: number = -1
    /** Constraint inputs of the last adaptive binary search (cache guard). */
    private lastSearchWidth: number = -1
    private lastSearchHeight: number = -1
    /** Intrinsic (tight glyph) size without padding from the last measure, for layout validation.
        Debug-only: assigned inside assert() so the assignment is erased in release builds. */
    debugIntrinsicWidth: number = 0
    debugIntrinsicHeight: number = 0

    private drawOrigin = Position.Zero
    // Top of the first line's tight glyph rect in paragraph coordinates,
    // recorded at measure time. Positive when the line-spacing multiplier
    // centers the glyph run inside a taller line box.
    private glyphTopOffset: float = 0
    private _defaultTextHeight = 0
    private symbolDebugPaint = Paint.make()
    private static DEBUG = false

    public selectionData: SelectionData = SelectionData.EMPTY
    private selectionStartIndex = -1
    private selectionEndIndex = -1

    private updateRequested = false

    protected readonly component: NodeType
    protected textTransform: (value: string) => string

    constructor(component: NodeType,
                textTransform: (value: string) => string = (value) => value) {
        this.textTransform = textTransform
        this.component = component
        this._text = this.textTransform(component.text)

        let textOptions = component.textOptions
        this.fontStyle = textOptions.fontStyle
        this.fontSize = textOptions.fontSize
        this.typeface = textOptions.typeface
        this.underline = textOptions.underline
        this.strikeThrough = textOptions.strikeThrough
        this.thicknessMultiplier = textOptions.thicknessMultiplier
        this.overflow = textOptions.textOverflow
        this.lineSpacing = textOptions.lineSpacing
        this.letterSpacing = textOptions.letterSpacing
        this.textAlign = textOptions.textAlign
        this.maxLines = textOptions.maxLines
        this.minFontSize = textOptions.minFontSize
        this.maxFontSize = textOptions.maxFontSize
        this.fontScaleMode = textOptions.fontScaleMode ?? FontScaleMode.FollowSystem
        this.minFontScale = textOptions.minFontScale
        this.maxFontScale = textOptions.maxFontScale
        this.appFontScale = anyFontScale()
        this.effectiveScale = this.resolveEffectiveScale()
        this.effectiveFontSize = this.fontSize * this.effectiveScale
        this.foreground = component.foreground

        this.symbolDebugPaint.color = Color.Red.value
        this.symbolDebugPaint.mode = PaintMode.STROKE
        this.symbolDebugPaint.strokeWidth = 1

        this.selectionBackground.color = (textOptions.selectionBackground ?? Color.DeepSkyBlue).value
    }

    init(): ParagraphHolder<NodeType> {
        return this
    }

    get text(): string {
        return this._text
    }

    get paragraphLength(): int {
        return this.text.length
    }

    get paragraph(): Paragraph {
        if (!this._paragraph) {
            this._paragraph = this.createParagraph()
        } else if (this.updateRequested) {
            this.maybeUpdate()
            this.updateRequested = false
        }
        return this._paragraph!
    }

    get selectedText(): string {
        if (this.selectionStartIndex >= 0 && this.selectionEndIndex >= this.selectionStartIndex) {
            return this.text.substring(this.selectionStartIndex, this.selectionEndIndex + 1)
        } else {
            return ""
        }
    }

    public requestUpdate(): void {
        this.updateRequested = true;
    }

    /**
     * Resolve the effective font scale: the application/system font scale,
     * clamped to the custom min/max range when [fontScaleMode] is [FontScaleMode.Custom].
     */
    private resolveEffectiveScale(): number {
        let scale = this.appFontScale
        if (this.fontScaleMode === FontScaleMode.Custom) {
            const min = this.minFontScale ?? 0.0
            const max = this.maxFontScale
            if (scale < min) scale = min
            if (max !== undefined && scale > max) scale = max
        }
        return scale > 0 ? scale : 1.0
    }

    private isAdaptiveEnabled(): boolean {
        return this.minFontSize !== undefined && this.minFontSize! > 0 &&
            this.maxFontSize !== undefined && this.maxFontSize! >= this.minFontSize!
    }

    private hasFragments(): boolean {
        const fragments = this.component.fragments
        return fragments !== undefined && fragments.length > 0
    }

    /**
     * Compute the effective font size for the current measure constraints.
     *
     * When adaptive font sizing is enabled (minFontSize > 0 and maxFontSize >=
     * minFontSize) and a constraint is present (maxLines or a bounded height),
     * binary-search the largest size in [min, max] that fits. This covers both
     * shrink (overflowing text) and grow (text with room to fill) in one pass.
     */
    private computeAdaptiveFontSize(layoutWidth: number, availableHeight: number, reconfigured: boolean): void {
        // The app font scale is resolved once (constructor / maybeUpdate), not on
        // every measure, to keep the measure hot path cheap — re-reading the named
        // state per frame measurably shifts animation timing in headless tests.
        let target = this.fontSize * this.effectiveScale
        if (this.isAdaptiveEnabled() && !this.hasFragments()) {
            const hasMaxLines = this.maxLines !== undefined && this.maxLines! > 0
            const hasHeight = availableHeight !== Infinity && availableHeight > 0
            if (hasMaxLines || hasHeight) {
                // Each search step builds and lays out a throwaway paragraph, so
                // skip the search entirely when nothing that affects the result
                // changed: identical constraints and no text-option/font-scale
                // update since the last pass means the cached size is still optimal.
                if (!reconfigured && layoutWidth === this.lastSearchWidth &&
                    availableHeight === this.lastSearchHeight && this._paragraph !== undefined) {
                    this.effectiveFontSize = this.builtFontSize
                    return
                }
                const min = this.minFontSize! * this.effectiveScale
                const max = this.maxFontSize! * this.effectiveScale
                let lo = Math.max(min, 0.0)
                let hi = Math.max(min, max)
                let best = lo
                for (let i = 0; i < 20; i++) {
                    const mid = (lo + hi) / 2
                    if (this.fitsAt(mid, layoutWidth, availableHeight)) {
                        best = mid
                        lo = mid
                    } else {
                        hi = mid
                    }
                    if (hi - lo < 0.05) {
                        break
                    }
                }
                target = best
                this.lastSearchWidth = layoutWidth
                this.lastSearchHeight = availableHeight
            }
        }
        if (this._paragraph === undefined || target !== this.builtFontSize) {
            this.effectiveFontSize = target
            this._paragraph = this.createParagraph()
            this.builtFontSize = target
        } else {
            this.effectiveFontSize = target
        }
    }

    /**
     * Whether a paragraph laid out at the given font size fits within the
     * current constraints (does not exceed maxLines or the bounded height).
     */
    private fitsAt(size: number, layoutWidth: number, availableHeight: number): boolean {
        const previous = this.effectiveFontSize
        this.effectiveFontSize = size
        const paragraph = this.createParagraph()
        this.effectiveFontSize = previous
        paragraph.layout(layoutWidth.toFloat())
        if (paragraph.didExceedMaxLines) {
            return false
        }
        if (availableHeight !== Infinity && availableHeight > 0 && paragraph.height > availableHeight) {
            return false
        }
        if (!this.breaksOnlyAtWords(paragraph)) {
            return false
        }
        return true
    }

    /**
     * Whether every line the paragraph broke at a word boundary.
     *
     * The text engine picks its own break points — the paragraph surface exposes
     * no setting for them — so a word wider than the line is simply split, which
     * turns two words into three lines and folds a single word in half. The rule
     * is one rule: *a line may only end at a word boundary*. A single-word text
     * then follows for free, because with one word every break would be mid-word
     * and the only layout left is one line.
     *
     * Rejecting such a size rather than measuring the longest word costs nothing
     * extra: the caller is already laying the paragraph out to see whether it
     * fits, and this only reads where the breaks fell.
     *
     * Scripts that do not separate words with spaces — CJK, kana, Hangul — break
     * between characters by design, so the rule is not applied to them; there is
     * no space to break at, and demanding one would shrink their text to nothing.
     */
    private breaksOnlyAtWords(paragraph: Paragraph): boolean {
        const text = this.text
        if (text.length === 0 || hasUnspacedScript(text)) {
            return true
        }
        const lines = paragraph.lineMetrics
        for (let index = 0; index < lines.length; index++) {
            const end = lines[index].endExcludingWhitespaces
            if (end <= 0 || end >= text.length) continue
            if (isWordBreak(text, end)) continue
            return false
        }
        return true
    }

    public draw(canvas: Canvas, rect: RoundedRectangle /* TODO Rectangle */): void {
        const shouldClip = this.overflow === TextOverflow.Clip || this.component.style.clippable
        if (shouldClip) {
            canvas.save()
            canvas.clipRect(rect.left, rect.top, rect.right, rect.bottom, ClipMode.INTERSECT, true)
        }
        if (this.selectionData.position != SelectionPosition.NotSelected && this.selectionStartIndex != this.selectionEndIndex) {
            const textRects = this.paragraph.getRectsForRange(this.selectionStartIndex, this.selectionEndIndex,
                RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            for (const box of textRects) {
                const textRect = box.rect
                // @SuppressWarnings("non-exhaustive-switch")
                switch (this.selectionData.position) {
                    case SelectionPosition.First:
                    case SelectionPosition.SingleItem:
                    case SelectionPosition.Inner:
                        canvas.drawRect(textRect.left, textRect.top, textRect.right, textRect.bottom, this.selectionBackground)
                        break

                    case SelectionPosition.Last:
                        if (!(textRect.left > this.selectionData.end.x || textRect.top > this.selectionData.end.y)) {
                            canvas.drawRect(textRect.left, textRect.top, textRect.right, textRect.bottom, this.selectionBackground)
                        }
                        break
                }
            }
        }


        if (ParagraphHolder.DEBUG) {
            const indent: float = 1.0f
            for (let i = 0; i < this.paragraphLength; i++) {
                const glyphBox = this.paragraph.getRectsForRange(i, i + 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
                if (glyphBox.length > 0 && !RectExt.isEmpty(glyphBox[0].rect)) {
                    const symbolRect = glyphBox[0].rect
                    canvas.drawRect(symbolRect.left + indent, symbolRect.top + indent, symbolRect.right - indent, symbolRect.bottom - indent, this.symbolDebugPaint)
                }
            }
        }

        // @SuppressWarnings("implicit-truthiness")
        if (this.component.style.gradient) {
            const paint = Paint.make()
            this.component.style.gradient!.applyToPaint(
                paint,
                Rectangle.makeWH(this.paragraph.maxIntrinsicWidth, this.paragraph.height)
            )
            paint.color = this.foreground.value
            this.paragraph.updateForegroundPaint(0, this.paragraphLength, paint)
        }

        // Re-layout at the content width (component width less the horizontal
        // padding) so RTL text is right-aligned within the content bounds, not
        // the container's full width. Without subtracting the padding the
        // paragraph is laid out over the whole box and then the canvas is
        // additionally translated by padding.start, double-counting the inset
        // and nudging centered/end-aligned text to the right.
        const paintWidth = rect.right - rect.left - this.component.style.padding.amountByX.toFloat()
        if (paintWidth > 0) {
            this.paragraph.layout(paintWidth)
        }
        let originY = this.drawOrigin.y
        // When the line-spacing multiplier makes the line box taller than the
        // component box, anchor the glyphs to the box top (the line box is
        // clipped at the bottom) so the border keeps a gap below the text.
        if (this.lineSpacing > 1.0 && this.paragraph.height > rect.bottom - rect.top) {
            originY = -this.glyphTopOffset
        }
        this.paragraph.paint(canvas, rect.left + this.drawOrigin.x, rect.top + originY)

        const length = this.imagePlacement.length
        if (this.imageList.length > length) this.imageList = this.imageList.slice(-length)
        for (let i = 0; i < this.imageList.length; i++) {
            const rect = this.imagePlacement[i]
            this.imageList[i]?.paint(canvas, rect, Paint.make())
        }

        if (shouldClip) {
            canvas.restore()
        }
    }

    public measure(layoutWidth: number, availableHeight: number = Infinity): Size {
        // Apply pending text-options updates before computing the adaptive size,
        // so the base fields (fontSize, min/max, scale) are current.
        let reconfigured = false
        if (this.updateRequested) {
            this.maybeUpdate()
            this.updateRequested = false
            reconfigured = true
        }
        this.computeAdaptiveFontSize(layoutWidth, availableHeight, reconfigured)
        let size = this.measureParagraph(layoutWidth)
        if (
            this.textAlign == TextAlignment.End ||
            this.textAlign == TextAlignment.Center
        ) {
            this.measureParagraph(size.width)
        }
        assert(() => {
            this.debugIntrinsicWidth = size.width
            this.debugIntrinsicHeight = size.height
            return true
        })
        return size
    }

    private measureParagraph(widthConstraint: number): Size {
        this.paragraph.layout(widthConstraint.toFloat())

        let minTop = Infinity
        let maxBottom = 0.0
        let minLeft = Infinity
        let maxRight = 0.0

        const boxArray = this.paragraph.getRectsForRange(0, this.paragraphLength, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
        for (const textBox of boxArray) {
            const rect = textBox.rect

            minTop = Math.min(rect.top, minTop)
            maxBottom = Math.max(rect.bottom, maxBottom)
            minLeft = Math.min(rect.left, minLeft)
            maxRight = Math.max(rect.right, maxRight)
        }

        let width = Math.ceil(Math.max(0, maxRight - minLeft))
        if (!isFinite(width)) width = 0

        let height = Math.ceil(maxBottom) + (minTop < 0 ? 1 : 0)
        if (!isFinite(height)) height = this.defaultLineHeight

        // A line-spacing multiplier enlarges the line box beyond the tight
        // glyph extent; use the laid-out paragraph height so it is reflected
        // in layout (tight rects cover only the glyphs, so a single line
        // would otherwise measure just the glyph height).
        if (this.lineSpacing > 1.0) {
            const paragraphHeight = Math.ceil(this.paragraph.height)
            if (isFinite(paragraphHeight)) height = paragraphHeight
        }

        // Skia bug: getRectsForRange returns empty for RTL text on first
        // layout after build. Only apply when text is non-empty (empty text
        // legitimately has no boxes).
        if (boxArray.length == 0 && this.paragraphLength > 0) {
            width = Math.max(0, Math.ceil(this.paragraph.maxIntrinsicWidth))
            height = this.defaultLineHeight * (this.lineSpacing > 1.0 ? this.lineSpacing : 1.0)
        }

        this.drawOrigin = position(minLeft < 0 ? 1 : 0, minTop < 0 ? 1 : 0)
        this.glyphTopOffset = boxArray.length > 0 ? minTop.toFloat() : 0
        return size(width, height)
    }

    get defaultLineHeight(): number {
        if (this._defaultTextHeight == 0) {
            let options = this.component.textOptions

            let style = SkTextStyle.make()
            style.setFontFamilies(FontLoader.resolve(options.typeface))
            style.setFontStyle(options.fontStyle)
            style.fontSize = options.fontSize.toFloat()
            const paragraphStyle = ParagraphStyle.make()
            paragraphStyle.alignment = this.toParagraphAlignment(this.textAlign)
            let builder = ParagraphBuilder.make(paragraphStyle, FontLoader.fontCollection)
            let paragraph = builder.pushStyle(style).addText("\u00c5").popStyle().build() // ligature for Å symbol
            builder.close()
            paragraph.layout(options.fontSize.toFloat())
            let boxes = paragraph.getRectsForRange(0, 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
            if (boxes.length == 1) {
                const rect = boxes[0].rect
                this._defaultTextHeight = Math.ceil(rect.bottom - rect.top).toInt() + (rect.top < 0 ? 1 : 0)
            }
        }
        return this._defaultTextHeight
    }

    protected createParagraph(): Paragraph {
        const paragraphStyle = ParagraphStyle.make()
        paragraphStyle.alignment = this.toParagraphAlignment(this.textAlign)
        paragraphStyle.direction = detectTextDirection(this._text) === TextDirection.RTL
            ? Direction.RTL : Direction.LTR
        if (this.overflow == TextOverflow.Ellipsis) {
            paragraphStyle.ellipsis = "\u2026" // Horizontal Ellipsis (U+2026)
        }
        // @SuppressWarnings("implicit-truthiness")
        if (this.maxLines) {
            paragraphStyle.maxLinesCount = this.maxLines!.toInt()
        }

        let builder = ParagraphBuilder.make(paragraphStyle, FontLoader.fontCollection)
        const fragments = this.component.fragments
        // @SuppressWarnings("implicit-truthiness")
        if (fragments && fragments.length > 0) {
            this._text = ""
            for (const fragment of fragments) {
                // @SuppressWarnings("union-property")
                const options = fragment.options
                const foreground = options.color ?? this.foreground
                const decorationColor = options.decorationColor ?? foreground
                // @SuppressWarnings("union-property")
                const textFragment = fragment.text
                // @SuppressWarnings("union-call")
                if (fragment.isKind(ComponentType.ImageFragmentNode)) {
                    /* TODO Implement me
                    builder.addPlaceholder({
                        width: fragment.options.width ?? 0,
                        height: fragment.options.height ?? 0,
                        alignment: fragment.options.alignment ?? PlaceholderAlignment.MIDDLE,
                        baselineMode: BaselineMode.ALPHABETIC,
                        baseline: 0
                    })
                    this.imageList.push(fragment.image)
                    */
                }
                else {
                    this._text += textFragment
                    const style = SkTextStyle.make()
                    style.setFontFamilies(FontLoader.resolve(options.typeface ?? this.typeface))
                    style.setFontStyle(options.fontStyle!)
                    style.fontSize = (options.fontSize! * this.effectiveScale).toFloat()
                    style.color = foreground.value
                    if (options.letterSpacing !== undefined) {
                        style.letterSpacing = options.letterSpacing!.toFloat()
                    }
                    if (options.lineSpacing !== undefined && options.lineSpacing! > 1.0) {
                        style.setHeight(true, options.lineSpacing!.toFloat())
                    }
                    style.setDecorationStyle(
                        options.underline ?? false,
                        options.overline ?? false,
                        options.strikeThrough ?? false,
                        false,
                        decorationColor.value,
                        TextDecorationStyle.SOLID,
                        (options.thicknessMultiplier ?? 1.0).toFloat()
                    )
                    builder.pushStyle(style).addText(textFragment).popStyle()
                }
            }
            const paragraph = builder.build()
            paragraph.layout(Infinity.toFloat())
            this.imagePlacement = paragraph.rectsForPlaceholders.map(textBox => new Rectangle(textBox.rect))
            builder.close()
            return paragraph
        } else {
            const style = SkTextStyle.make()
            style.setFontFamilies(FontLoader.resolve(this.typeface))
            style.setFontStyle(this.fontStyle)
            style.fontSize = this.effectiveFontSize.toFloat()
            style.color = this.foreground.value
            style.setDecorationStyle(
                this.underline,
                false,
                this.strikeThrough,
                false,
                this.foreground.value,
                TextDecorationStyle.SOLID,
                this.thicknessMultiplier.toFloat()
            )
            if (this.lineSpacing > 1.0) {
                style.setHeight(true, this.lineSpacing.toFloat())
            }
            if (this.letterSpacing !== undefined) {
                style.letterSpacing = this.letterSpacing!.toFloat()
            }
            let paragraph = builder.pushStyle(style).addText(this.text).popStyle().build()
            builder.close()
            return paragraph
        }
    }

    maybeUpdate(): void {
        let text = this.component.text
        let textOptions = this.component.textOptions
        let foreground = this.component.foreground
        let isFragmentsUpdated = this.component.isFragmentsUpdated
        let renderedText = this.textTransform(text)

        const selectionColor = (textOptions.selectionBackground ?? Color.DeepSkyBlue).value
        if (this.selectionBackground.color != selectionColor) {
            this.selectionBackground.color = selectionColor
        }

        if (renderedText !== this.text ||
            textOptions.typeface !== this.typeface ||
            textOptions.fontStyle !== this.fontStyle ||
            textOptions.fontSize !== this.fontSize ||
            textOptions.underline !== this.underline ||
            textOptions.strikeThrough !== this.strikeThrough ||
            textOptions.thicknessMultiplier !== this.thicknessMultiplier ||
            !foreground.equals(this.foreground) ||
            textOptions.textOverflow !== this.overflow ||
            textOptions.lineSpacing !== this.lineSpacing ||
            textOptions.letterSpacing !== this.letterSpacing ||
            textOptions.textAlign !== this.textAlign ||
            textOptions.maxLines !== this.maxLines ||
            textOptions.minFontSize !== this.minFontSize ||
            textOptions.maxFontSize !== this.maxFontSize ||
            (textOptions.fontScaleMode ?? FontScaleMode.FollowSystem) !== this.fontScaleMode ||
            textOptions.minFontScale !== this.minFontScale ||
            textOptions.maxFontScale !== this.maxFontScale ||
            isFragmentsUpdated) {
            this._text = renderedText
            this.typeface = textOptions.typeface
            this.fontStyle = textOptions.fontStyle
            this.fontSize = textOptions.fontSize
            this.underline = textOptions.underline
            this.strikeThrough = textOptions.strikeThrough
            this.thicknessMultiplier = textOptions.thicknessMultiplier
            this.foreground = foreground
            this.component.isFragmentsUpdated = false
            this.overflow = textOptions.textOverflow
            this.lineSpacing = textOptions.lineSpacing
            this.letterSpacing = textOptions.letterSpacing
            this.textAlign = textOptions.textAlign
            this.maxLines = textOptions.maxLines
            this.minFontSize = textOptions.minFontSize
            this.maxFontSize = textOptions.maxFontSize
            this.fontScaleMode = textOptions.fontScaleMode ?? FontScaleMode.FollowSystem
            this.minFontScale = textOptions.minFontScale
            this.maxFontScale = textOptions.maxFontScale
            this._defaultTextHeight = 0

            // Re-resolve the scale and reset the effective size to the scaled
            // base — adaptive refinement happens in the next measure pass.
            this.appFontScale = anyFontScale()
            this.effectiveScale = this.resolveEffectiveScale()
            this.effectiveFontSize = this.fontSize * this.effectiveScale
            this.builtFontSize = -1

            this._paragraph = this.createParagraph()
            this.builtFontSize = this.effectiveFontSize
        }
    }

    public updateSelection(selectionData: SelectionData): void {
        this.selectionData = selectionData
        switch (selectionData.position) {
            case SelectionPosition.NotSelected:
                this.selectionStartIndex = this.selectionEndIndex = -1
                break

            case SelectionPosition.SingleItem:
                {
                    const startGlyph = this.paragraph.getGlyphPositionAtCoordinate(selectionData.start.x, selectionData.start.y)
                    this.selectionStartIndex = (startGlyph >= 0) ? startGlyph : -startGlyph

                    const endGlyph = this.paragraph.getGlyphPositionAtCoordinate(selectionData.end.x, selectionData.end.y)
                    this.selectionEndIndex = Math.max(0, (endGlyph >= 0) ? endGlyph : -endGlyph).toInt()

                    if (this.selectionStartIndex > this.selectionEndIndex) { // Cross line in multiline text, swap both indexes and points
                        const tmp = this.selectionStartIndex
                        this.selectionStartIndex = this.selectionEndIndex
                        this.selectionEndIndex = tmp
                        this.selectionData = selectionData.swap()
                    }
                }
                break
            case SelectionPosition.First:
                {
                    const glyphPosition = this.paragraph.getGlyphPositionAtCoordinate(selectionData.start.x, selectionData.start.y)
                    this.selectionStartIndex = (glyphPosition >= 0) ? glyphPosition : -glyphPosition
                    this.selectionEndIndex = this.paragraphLength
                }
                break
            case SelectionPosition.Inner:
                this.selectionStartIndex = 0
                this.selectionEndIndex = this.paragraphLength
                break

            case SelectionPosition.Last:
                {
                    const glyphPosition = this.paragraph.getGlyphPositionAtCoordinate(selectionData.end.x, selectionData.end.y)
                    this.selectionStartIndex = 0
                    this.selectionEndIndex = Math.max(0, (glyphPosition >= 0) ? glyphPosition : -glyphPosition).toInt()
                }
                break
        }
    }

    private toParagraphAlignment(alignment: TextAlignment): Alignment {
        // @SuppressWarnings("non-exhaustive-switch")
        switch (alignment) {
            case TextAlignment.Center: {
                return Alignment.CENTER
            }
            case TextAlignment.End: {
                return Alignment.END
            }
        }
        return Alignment.START
    }
}

export class TextLayout<NodeType extends TextCoreNode> implements Layout {
    measure(node: ComponentNode, constraints: Constraints): void {
        RuntimeProfiler.instance?.measure()
        // @SuppressWarnings("unchecked-cast")
        let component = node as NodeType
        const style = node.style
        // Wrap at the incoming constraint width, not the resolved box width:
        // paint() re-lays-out at the final rect, so measure must use the same
        // incoming bound or glyphs get painted twice at different offsets
        // (double-render seen on world_cup team names). Resolved-width wrapping
        // (!1417/!1428) also destabilizes mid-stream updates on the streaming
        // server (renderer WS drop, partial frames).
        const singleLineNoWrap = component.textOptions.oneline && component.textOptions.textOverflow != TextOverflow.Ellipsis
        const resolvedWidth: double | undefined = undefined
        let layoutWidth = singleLineNoWrap
            ? Infinity
            : constraints.maxWidth
        if (layoutWidth <= 0) {
            layoutWidth = Infinity
        }
        layoutWidth -= Math.min(layoutWidth, style.padding.amountByX)

        // @SuppressWarnings("unchecked-cast")
        let paragraphHolder: ParagraphHolder<NodeType>|undefined = (component.drawer as TextDrawer<NodeType>).paragraphHolder
        if (!paragraphHolder) {
            paragraphHolder = this.createParagraphHolder(component).init(); // <-- DO NOT REMOVE THE SEMICOLON, OTHERWISE THE COMPILER FAILS
            // @SuppressWarnings("unchecked-cast")
            (component.drawer as TextDrawer<NodeType>).paragraphHolder = paragraphHolder
        }

        const isClipped = component.textOptions.textOverflow != TextOverflow.WrappingOverflow

        // Available height the text must fit within (for adaptive font sizing):
        // the fixed style height, or the bounded constraint height, or unbounded.
        let availableHeight = Infinity
        if (node.style.heightPolicy == SizePolicy.Fixed) {
            availableHeight = node.style.height - node.style.padding.amountByY
        } else if (constraints.maxHeight !== Infinity) {
            availableHeight = constraints.maxHeight - node.style.padding.amountByY
        }

        const size = this.applyConstraints(node, paragraphHolder.measure(layoutWidth, availableHeight), constraints, isClipped, resolvedWidth)
        let sizeChanged = setNodeSize(component, size.width, size.height)
        if (sizeChanged) {
            component.markFxDirty()
        }
        node.recordLastConstraints(constraints)
    }

    protected applyConstraints(node: ComponentNode, textSize: Size, constraints: Constraints, clampToConstraints: boolean, resolvedWidth?: double): Size {
        const style = node.style
        const padding = style.padding
        const intrinsicWidth = textSize.width + padding.amountByX
        const intrinsicHeight = textSize.height + padding.amountByY
        const width = style.widthPolicy == SizePolicy.Wrapped
            ? Math.max(0, Math.min(intrinsicWidth, clampToConstraints ? constraints.maxWidth : Infinity))
            : this.resolvePolicyWidth(node, constraints, intrinsicWidth, resolvedWidth)
        // Never clamp a Wrapped text's height below its intrinsic glyph height:
        // the text must not be cut mid-glyph. Overflow (if any) is left to the
        // parent's `clip`/`clippable` (default false -> draw beyond, no cut).
        const height = style.heightPolicy == SizePolicy.Wrapped
            ? intrinsicHeight
            : this.resolvePolicyHeight(node, constraints, intrinsicHeight)
        return size(width, height)
    }

    // [Stretched] with no finite bound anywhere in the parent chain falls back
    // to the intrinsic size — a 0-size box would render the text invisible.
    private resolvePolicyWidth(node: ComponentNode, constraints: Constraints, intrinsic: double, resolvedWidth?: double): double {
        const width: double = resolvedWidth !== undefined ? resolvedWidth : getWidthForConstraints(node, constraints)
        return node.style.widthPolicy == SizePolicy.Stretched && width == 0 ? intrinsic : width
    }

    private resolvePolicyHeight(node: ComponentNode, constraints: Constraints, intrinsic: double): double {
        const height = getHeightForConstraints(node, constraints)
        return node.style.heightPolicy == SizePolicy.Stretched && height == 0 ? intrinsic : height
    }

    layout(node: ComponentNode, x: number, y: number): void {
        RuntimeProfiler.instance?.layout()
        setNodePosition(node, x, y)
    }

    debugDescribeChildViolations(node: ComponentNode, out: Array<LayoutViolation>): void {
        // Text nodes are leaves; no children to check.
    }

    protected createParagraphHolder(textNode: NodeType): ParagraphHolder<NodeType> {
        return new ParagraphHolder<NodeType>(textNode)
    }
}

export class SelectionData {
    public readonly start: Position
    public readonly end: Position
    public readonly position: SelectionPosition

    constructor(start: Position,
                end: Position,
                position: SelectionPosition) {
        this.position = position
        this.end = end
        this.start = start
    }

    static EMPTY: SelectionData = new SelectionData(Position.Zero, Position.Zero, SelectionPosition.NotSelected)

    swap(): SelectionData {
        return new SelectionData(this.end, this.start, this.position)
    }
}

export interface TextCoreOptions extends TextOptions {
    // @SuppressWarnings("optional-interface-property")
    typeface?: Typeface
}

function fontWeightName(weight: int): string {
    for (const value of FontWeight.values()) {
        if (value.valueOf() === weight) {
            return FontWeight[value]
        }
    }
    return `${weight}`
}

function fontWidthName(width: int): string {
    for (const value of FontWidth.values()) {
        if (value.valueOf() === width) {
            return FontWidth[value]
        }
    }
    return `${width}`
}

export class TextCoreNode extends ComponentNode {
    private _text: string = ""

    constructor(type: Int = 1) {
        super(type * ComponentType.TextCoreNode)
        this._drawer = new TextDrawer()
        //findNamedState<SelectionContext>(InternalNamedStates.SELECTION_CONTEXT)?.value.dropSelectionCache()
    }

    // @SuppressWarnings("unchecked-cast")
    get textDrawer(): TextDrawer { return this.drawer as TextDrawer }

    get textOptions(): TextCoreOptions { return this.textDrawer.textOptions }

    override debugInfo(): Map<string, string> | undefined {
        const options = this.textOptions
        const style = options.fontStyle
        let spec = ""
        if (style.slant !== FontSlant.UPRIGHT) {
            spec += `${FontSlant[style.slant]} `
        }
        const weightName = fontWeightName(style.weight)
        if (weightName !== "NORMAL") {
            spec += `${weightName} `
        }
        const widthName = fontWidthName(style.width)
        if (widthName !== "NORMAL") {
            spec += `${widthName} `
        }
        let familyName = options.fontFamily.toString()
        const families = options.typeface?.fontFamilies
        if (families !== undefined && families.length > 0) {
            familyName = families.join(", ")
        } else if (options.fontFamily === FontFamily.Default) {
            familyName = Platform.defaultFontFamilies.join(", ")
        }
        const info = new Map<string, string>()
        info.set("font", `${spec}${options.fontSize}px/${options.lineSpacing} ${familyName}`)
        // The text itself — the single most useful clue when a node overflows,
        // so a layout error names the offending string instead of just its box.
        const text = this.text
        info.set("text", text.length > 48 ? text.substring(0, 48) + "…" : text)
        return info
    }

    override debugDescribeLayoutViolations(): Array<LayoutViolation> {
        const violations = super.debugDescribeLayoutViolations()
        if (!this.style.visible) return violations
        this.describeTextViolations(violations)
        return violations
    }

    private describeTextViolations(out: Array<LayoutViolation>): void {
        const holder = this.textDrawer.paragraphHolder
        if (holder == undefined) return
        const overflow = this.textOptions.textOverflow
        if (overflow == TextOverflow.WrappingOverflow) return
        const horizontalIntentional = overflow == TextOverflow.Ellipsis

        // Intrinsic size is recorded only in debug builds; zeros mean nothing measured.
        if (holder.debugIntrinsicWidth <= 0 && holder.debugIntrinsicHeight <= 0) return

        const padding = this.style.padding
        const cropX = holder.debugIntrinsicWidth - (this.boxWidth - padding.amountByX)
        const cropY = holder.debugIntrinsicHeight - (this.boxHeight - padding.amountByY)
        const clipped = overflow == TextOverflow.Clip || this.style.clippable
        const hidden = clipped ? " (content hidden)" : ""
        const rect = new LayoutRect(this.globalX, this.globalY, this.boxWidth, this.boxHeight)

        if (!horizontalIntentional && holder.paragraph.didExceedMaxLines) {
            out.push(new TextExceedsMaxLinesViolation(this.id,
                `text ${snippet(this.text)} needs more lines than allowed, ` +
                `intrinsic ${Math.round(holder.debugIntrinsicWidth)}x${Math.round(holder.debugIntrinsicHeight)}`))
            return
        }
        if (!horizontalIntentional && cropX > BOUNDS_TOLERANCE) {
            out.push(new TextCroppedHorizontallyViolation(this.id,
                `text ${snippet(this.text)} is cropped horizontally: ` +
                `intrinsic ${Math.round(holder.debugIntrinsicWidth)} > box ${Math.round(this.boxWidth - padding.amountByX)}${hidden}`,
                rect))
        } else if (cropY > BOUNDS_TOLERANCE) {
            out.push(new TextCroppedVerticallyViolation(this.id,
                `text ${snippet(this.text)} is cropped vertically: ` +
                `intrinsic ${Math.round(holder.debugIntrinsicHeight)} > box ${Math.round(this.boxHeight - padding.amountByY)}${hidden}`,
                rect))
        }
    }

    override dispose(): void {
        //findNamedState<SelectionContext>(InternalNamedStates.SELECTION_CONTEXT)?.value.dropSelectionCache()
        super.dispose()
    }

    get text(): string {
        return this._text
    }

    set text(value: string) {
        if (this._text !== value) {
            this._text = value
            SemanticsDirtyTracker.current().markDirty()
            this.requestRedraw()
        }
    }

    updateSelection(start: Position = Position.Zero,
        end: Position = Position.Zero,
        scrollOffset: number = 0,
        position: SelectionPosition = SelectionPosition.NotSelected): void {
        const offsetX: float = -this.globalX
        const offsetY: float = -this.globalY - scrollOffset.toFloat()
        const selection = new SelectionData(start.translate(offsetX, offsetY),
            end.translate(offsetX, offsetY), position)
        this.textDrawer.paragraphHolder?.updateSelection(selection)
        this.markFxDirty()
    }

    get selectedText(): string {
        return this.textDrawer.paragraphHolder?.selectedText ?? ""
    }

    requestRedraw(): void {
        super.requestRedraw()
        this.textDrawer.paragraphHolder?.requestUpdate()
    }

    override invalidateStyle(): void {
        super.invalidateStyle()
        this.textDrawer.paragraphHolder?.requestUpdate()
    }

    protected onComponentsChanged(components: ReadonlyArray<ComponentNode>): void {
        super.onComponentsChanged(components)
        // Fragments were added/removed/replaced — the cached paragraph is stale,
        // so ask the holder to rebuild it on the next measure.
        this.textDrawer.paragraphHolder?.requestUpdate()
    }


    get foreground(): Color {
        // An explicit text color (textColor/foreground) wins over the merged
        // fill: `assignStyle` funnels backgroundColor into `color`, and on a
        // text core that fill would otherwise repaint the glyphs in the
        // background color (black text on a purple chip rendering purple).
        const explicit = this.style.foreground
        if (explicit !== undefined) return explicit
        const fill = this.style.color
        return Color.Transparent.equals(fill) ? super.foreground : fill
    }

    applyTypeface(typeface?: Typeface): void {
        let invalidated = false
        let sideEffect = () => { invalidated = true; }
        this.textOptions.typeface = apply(this.textOptions.typeface, typeface, sideEffect)
        if (invalidated) {
            this.requestRedraw()
        }
    }

    applyTextOptions(addend: TextStyle): void {
        let invalidated = false
        let sideEffect = () => { invalidated = true; }
        this.textOptions.fontStyle = apply(this.textOptions.fontStyle, addend.fontStyle, sideEffect)
        this.textOptions.fontSize = apply(this.textOptions.fontSize, addend.fontSize, sideEffect)
        this.textOptions.fontFamily = apply(this.textOptions.fontFamily, addend.fontFamily, sideEffect)
        this.textOptions.oneline = apply(this.textOptions.oneline, addend.oneline, sideEffect)
        this.textOptions.layouter = apply(this.textOptions.layouter, addend.layouter, sideEffect)
        this.textOptions.textShadow = apply(this.textOptions.textShadow, addend.textShadow, sideEffect)
        this.textOptions.underline = apply(this.textOptions.underline, addend.underline, sideEffect)
        this.textOptions.strikeThrough = apply(this.textOptions.strikeThrough, addend.strikeThrough, sideEffect)
        this.textOptions.textOverflow = apply(this.textOptions.textOverflow, addend.textOverflow, sideEffect)
        this.textOptions.thicknessMultiplier = apply(this.textOptions.thicknessMultiplier, addend.thicknessMultiplier, sideEffect)
        this.textOptions.lineSpacing = apply(this.textOptions.lineSpacing, addend.lineSpacing, sideEffect)
        this.textOptions.letterSpacing = apply(this.textOptions.letterSpacing, addend.letterSpacing, sideEffect)
        this.textOptions.textAlign = apply(this.textOptions.textAlign, addend.textAlign, sideEffect)
        this.textOptions.maxLines = apply(this.textOptions.maxLines, addend.maxLines, sideEffect)
        this.textOptions.selectable = apply(this.textOptions.selectable, addend.selectable, sideEffect)
        this.textOptions.selectionBackground = apply(this.textOptions.selectionBackground, addend.selectionBackground, sideEffect)
        this.textOptions.textStroke = apply(this.textOptions.textStroke, addend.textStroke, sideEffect)
        this.textOptions.textStrokeWidth = apply(this.textOptions.textStrokeWidth, addend.textStrokeWidth, sideEffect)
        this.textOptions.minFontSize = apply(this.textOptions.minFontSize, addend.minFontSize, sideEffect)
        this.textOptions.maxFontSize = apply(this.textOptions.maxFontSize, addend.maxFontSize, sideEffect)
        this.textOptions.fontScaleMode = apply(this.textOptions.fontScaleMode, addend.fontScaleMode, sideEffect)
        this.textOptions.minFontScale = apply(this.textOptions.minFontScale, addend.minFontScale, sideEffect)
        this.textOptions.maxFontScale = apply(this.textOptions.maxFontScale, addend.maxFontScale, sideEffect)
        if (invalidated) {
            this.requestRedraw()
        }
    }

    isFragmentsUpdated: boolean = false
    get fragments(): ReadonlyArray<TextFragmentNode | ImageFragmentNode> | undefined {
        // No caching: TextFragmentNode children are added/removed as a streamed
        // line grows, and onChildChanged does not invalidate this node for them
        // (they are IncrementalNodes, not ComponentNodes). A cached list therefore
        // goes stale and clips the tail of a line ("literal is cut"). Walk children
        // on each access — this runs in createParagraph (per rebuild), not per frame.
        const fragments = new Array<TextFragmentNode | ImageFragmentNode>()
        // @SuppressWarnings("redundant-non-null-assertion")
        for (let child = this.firstChild; child; child = child!.nextSibling) {
            // @SuppressWarnings("redundant-non-null-assertion")
            if (child!.isKind(ComponentType.TextFragmentNode)) fragments.push(child as TextFragmentNode)
            // @SuppressWarnings("redundant-non-null-assertion")
            else if (child!.isKind(ComponentType.ImageFragmentNode)) fragments.push(child as ImageFragmentNode)
        }
        return fragments
    }

    get baseline(): number {
        return this.textDrawer.paragraphHolder?.paragraph.alphabeticBaseline ?? 0
    }
}

@memo
function SetText(text: string) {
    contextNode<TextCoreNode>(ComponentType.TextCoreNode, "SetText")
        .text = text
}

@memo
export function withMemoTextOptions(
    textOptions: TextOptions,
    style: TextStyle = {}
): TextStyle {
    return withTextOptions(textOptions, style)
}

export function withTextOptions(
    textOptions: TextOptions,
    style: TextStyle = {}
): TextStyle {
    const result: TextStyle = {}
    appendDefinedStyle(result, style)
    result.fontStyle = apply(result.fontStyle, textOptions.fontStyle)
    result.fontSize = apply(result.fontSize, textOptions.fontSize)
    result.fontFamily = apply(result.fontFamily, textOptions.fontFamily)
    result.oneline = apply(result.oneline, textOptions.oneline)
    result.layouter = apply(result.layouter, textOptions.layouter)
    result.textShadow = apply(result.textShadow, textOptions.textShadow)
    result.underline = apply(result.underline, textOptions.underline)
    result.strikeThrough = apply(result.strikeThrough, textOptions.strikeThrough)
    result.textOverflow = apply(result.textOverflow, textOptions.textOverflow)
    result.thicknessMultiplier = apply(result.thicknessMultiplier, textOptions.thicknessMultiplier)
    result.lineSpacing = apply(result.lineSpacing, textOptions.lineSpacing)
    result.letterSpacing = apply(result.letterSpacing, textOptions.letterSpacing)
    result.textAlign = apply(result.textAlign, textOptions.textAlign)
    result.maxLines = apply(result.maxLines, textOptions.maxLines)
    result.selectable = apply(result.selectable, textOptions.selectable)
    result.selectionBackground = apply(result.selectionBackground, textOptions.selectionBackground)
    result.textStroke = apply(result.textStroke, textOptions.textStroke)
    result.textStrokeWidth = apply(result.textStrokeWidth, textOptions.textStrokeWidth)
    result.minFontSize = apply(result.minFontSize, textOptions.minFontSize)
    result.maxFontSize = apply(result.maxFontSize, textOptions.maxFontSize)
    result.fontScaleMode = apply(result.fontScaleMode, textOptions.fontScaleMode)
    result.minFontScale = apply(result.minFontScale, textOptions.minFontScale)
    result.maxFontScale = apply(result.maxFontScale, textOptions.maxFontScale)
    return result
}

@memo
export function UseTextOptions(textStyle: TextStyle): void {
    contextNode<TextCoreNode>(ComponentType.TextCoreNode, "UseTextOptions")
        .applyTextOptions(textStyle)
    if (textStyle.fontFamily) {
        const typeface = rememberAsyncStateWithKey<FontFamily, Typeface>(
                textStyle.fontFamily!,
                (fontFamily: FontFamily) => FontLoader.load(fontFamily),
                FontLoader.getLoaded(textStyle.fontFamily!)
        )
        /* TODO: check lazy variant
        const typeface = rememberMutableState<Typeface | undefined>(FontLoader.getLoaded(textStyle.fontFamily))
        RunEffect(textStyle.fontFamily!, (value: FontFamily) => {
            FontLoader.load(value)
                .then((font: Typeface | undefined) => { typeface.value = font })
                .catch((error: Error) => {})
        })
        */
        contextNode<TextCoreNode>(ComponentType.TextCoreNode, "SetLoadingStatus")
            .applyTypeface(typeface.value)
    }
}

/*
Displays a string of text with the given style.

[Text] is the primary way to show text in the UI. It sizes to fit its
content by default ([SizePolicy.Wrapped]). Use [TextStyle] to control
font size, weight, color, alignment, overflow behavior, and more.

Remember that color is responsible not for text color but for
background of the Text component. Use [TextStyle.textColor] to set the text color.

```ets
// Simple label
Text("Hello, World!")

// Styled single-line text
Text("Important", {
  fontSize: 20,
  fontStyle: FontStyle.BOLD,
  textColor: Color.Red
})

// Multi-line with ellipsis
Text("A long message that should be clipped.",
  { maxLines: 2, textOverflow: TextOverflow.Ellipsis }
)

// With child content (for rich text / inline spans)
Text("Hello", { textColor: Color.Blue }) {
  Text(" World", { textColor: Color.Green })
}
```

The optional content lambda allows nesting additional [Text] components
as inline spans. The outer text and inner spans are rendered as a single
paragraph with each span's own style.

## Related components

[Button] — uses [TextStyle] via [ButtonStyle.textStyle] for auto-generated labels.
[TextStyle] — the style type controlling appearance.
[TextOverflow] — overflow behavior options.
[TextAlignment] — horizontal alignment within the text box.
[FontStyle] — font weight/slant/width presets.
[FontFamily] — custom font loading.
*/
@memo
export function Text(
    text: string,
    textStyle?: TextStyle,
    @memo
    content?: () => void
): void {
    NodeAttach(() => new TextCoreNode(), (_node: TextCoreNode) => {
        UseLayout(remember((): Layout => new TextLayout<TextCoreNode>()))
        UseStyle({
            hoverable: false,
            focusable: false,
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
        })
        UseComponentInfo({ name: "Text" })
        SetText(text)
        const selection = AmbientSelection()
        if (textStyle != undefined) {
            UseStyle(ThemeStyle("Text"))
            // @SuppressWarnings("redundant-non-null-assertion")
            UseStyle(textStyle!)
            // @SuppressWarnings("redundant-non-null-assertion")
            UseTextOptions(textStyle!)
            if (selection.selectable) {
                UseTextOptions({
                    selectable: selection.selectable,
                    selectionBackground: textStyle?.selectionBackground ?? selection.style.selectionBackground ?? ThemeStyle("Text", "Selection").color
                })
            }
        } else {
            UseStyle(ThemeStyle("Text"))
            if (selection.selectable) {
                UseTextOptions({
                    selectable: selection.selectable,
                    selectionBackground: selection.style.selectionBackground ?? ThemeStyle("Text", "Selection").color
                })
            }
        }
        content?.()
    })
}
