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

/*
--- cardkit -------------------------------------------------------------------

One grid that divides itself, and leaves that fill whatever cell they are
handed. The aim is cards without emptiness: every rectangle is occupied, and
what sits in it adapts rather than being clipped.

[CardGrid] sizes its own height — there is no height argument. It divides the
width it is offered by its lattice, and the cell aspect decides the rest, so a
card is square-celled at any width. When the box is already determined (a nested
grid inside a cell) the box is what it is, and the cell aspect becomes the
preference that steers the lattice instead.

```ets
CardGrid({ cells: 3 }) {                     // 3 children -> 3x2 lattice
    CardText("Revenue")
    CardSvgImage(chart)
    CardSlider({ value: 40 })
}

CardGrid({ pieces: [[4,3],[4,1],[1,3],[3,2],[1,1],[2,1]] }) {
    CardText("Total")
    CardGrid() { ... }                       // nested: box comes from the cell
}
```

Children are placed by a [Layout], not by a Row/Column tree: the grid knows each
cell's rectangle and puts the child in it. That is what makes spans and nesting
work without the grid component's constraints — in particular without `rowSpan`,
which only takes effect on the auto-row path, and without a rows template, which
disables spans altogether.

Height comes out of [CardGridLayout.measureChildren], which receives the offered
width and calls `setNodeSize` itself. The style-based route (a measured width
kept in state and fed back as `Style.height`) does not survive a layout pass;
this one is the measure path, and it is how [ImageLayout] keeps an aspect ratio.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, rememberMutableState, scheduleCallback } from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientTheme,
    BoxLayout,
    Button,
    ButtonCornersType,
    ButtonShapeType,
    ButtonStyle,
    CheckBox,
    CheckedButtonStyle,
    Color,
    Column,
    ComponentNode,
    Constraints,
    Container,
    Image,
    ImageFit,
    ImageStyle,
    Orientation,
    PointerEvent,
    RadioButton,
    Row,
    SizePolicy,
    Slider,
    SliderState,
    SliderStyle,
    Style,
    SVGImage,
    SVGImageFromUrl,
    AnimatedSVG,
    AnimatedSVGFromUrl,
    Text,
    TextAlignment,
    TextField,
    TextFieldState,
    TextFieldStyle,
    TextOverflow,
    TextStyle,
    UseLayout,
    UseStyle,
    getWidthForConstraints,
    indents,
    rememberSliderState,
    rememberTextFieldState,
    roundedCorners,
    setNodeSize,
} from 'arktsx.ui'
import { FontStyle } from 'arktsx.graphics'
import { GridShape, Rect, columnsForPool, cutBoard, placeSpans, shuffleCells, squareRows } from './cardsplit'

export enum CardFill {
    /** Cells are handed out in the tiling's reading order, top-left first. */
    Order,
    /** Cells are handed out largest area first; declaration order still wins. */
    LargestFirst,
}

export interface CardGridStyle extends Style {
    /** An explicit dissection as [columnSpan, rowSpan] pairs, in reading order. */
    // @SuppressWarnings("optional-interface-property")
    pieces?: number[][]
    /** An explicit lattice. Otherwise the board comes from the seed and the box. */
    // @SuppressWarnings("optional-interface-property")
    columns?: number
    // @SuppressWarnings("optional-interface-property")
    rows?: number
    /** Which cell each child is given. Default [CardFill.Order]. */
    // @SuppressWarnings("optional-interface-property")
    fill?: CardFill
    /**
     * The values that choose the board and the cut, drawn once per card and kept
     * for its lifetime. Because they are held rather than drawn again, the plan
     * is a pure function of them: re-measuring a card — on scroll, on relayout,
     * on any frame — reproduces the same layout instead of inventing a new one.
     */
    // @SuppressWarnings("optional-interface-property")
    random?: number[]
    /** Space between cells. Default 4. */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
}

const DEFAULT_GAP: number = 4.0
const PLAN_TRACE: boolean = true

function poolValue0(pool: number[]): string {
    // The first eight values, because the cut consumes them in order: index 0
    // picks the column count, then each cut takes one for its axis and one for
    // its position. Printing them makes a suspicious run of cuts explainable
    // instead of guessed at.
    const head: string[] = []
    for (let index: int = 0; index < 8 && index < pool.length; index++) {
        head.push(pool[index].toFixed(3))
    }
    return head.join(',')
}
// A cell is never proposed below this, so a card never asks for an untappable
// control. The framework enforces no touch-target minimum of its own — the
// closest it gets is the slider's 46pt track.
//
// It is a *label* floor as much as a touch floor, which is what the number
// answers to. A cell narrower than a short label does not shrink it — a leaf
// that adapts, like [CardText], gives up its font size, but a [CardButton]
// draws its text at one size and the cell crops it, so a five-character label
// in a 50px cell arrives on screen as its first two characters and a cut. The
// floor only caps the column count of a *narrow* box: on a card-wide box the
// column count is what the pool asked for, because `fits` comes out far above
// it. Raising this therefore leaves the outer grid — and every wide nested grid
// — exactly as it was, and only makes a narrow card divide itself into two or
// three usable columns instead of five slivers.
const MIN_CELL_SIZE: number = 96.0
// Text grows to fill its cell between these bounds.
// The whole range, at both ends: text is sized by the cell it lands in and by
// nothing else. A floor would be a promise the layout cannot keep — a cell
// smaller than it overflows rather than shrinking further — and a ceiling is a
// hierarchy decision, which belongs to the card rather than to whoever wrote
// the line. Roles, if the card ever needs caption-versus-headline again, are the
// place to say so.
const DEFAULT_MIN_FONT: number = 1
const DEFAULT_MAX_FONT: number = 512

interface CardCell {
    x: number
    y: number
    width: number
    height: number
}

interface CardPlan {
    shape: GridShape
    // One rectangle per child, in child order — already in the order the fill
    // mode asked for.
    cells: Rect[]
    height: number
}

class CardGridLayout extends BoxLayout {
    private readonly cardStyle: CardGridStyle
    private cells: CardCell[] = []
    // The plan is kept until the box or the child count changes, so a re-measure
    // that changes neither — a scroll, a relayout, any frame — is not a re-plan.
    private plannedFor: string = ''
    private plan: CardPlan | undefined = undefined

    constructor(cardStyle: CardGridStyle) {
        super()
        this.cardStyle = cardStyle
    }

    protected override measureChildren(
        node: ComponentNode,
        constraints: Constraints,
        children: readonly ComponentNode[],
        width: number,
        height: number,
    ): void {
        const boxWidth: number = getWidthForConstraints(node, constraints)
        const visible: ComponentNode[] = []
        for (const child of children) {
            if (child.style.visible) visible.push(child)
        }
        // A grid that was handed a *fixed* box is nested inside someone else's
        // cell: it fills that box instead of computing one of its own, which is
        // what makes nesting free. A merely bounded height is not the same thing
        // — a scrolling parent bounds every child by the viewport.
        const offered: number = constraints.maxHeight
        const boxed: boolean = isFinite(offered) && offered > 0
            && constraints.minHeight > 0 && constraints.minHeight === constraints.maxHeight
        const boxHeight: number = boxed ? offered : 0
        const planKey: string = `${boxWidth.toFixed(1)}x${boxHeight.toFixed(1)}/${visible.length}`
        if (planKey !== this.plannedFor) {
            this.plannedFor = planKey
            this.plan = planCard(this.cardStyle, visible.length, boxWidth, boxHeight)
        }
        const plan: CardPlan | undefined = this.plan
        if (plan === undefined) {
            this.cells = []
            setNodeSize(node, boxWidth, 0)
            return
        }
        const gap: number = this.cardStyle.gap ?? DEFAULT_GAP
        const cellWidth: number = boxWidth / plan.shape.columns
        const cellHeight: number = plan.height / plan.shape.rows
        this.cells = []
        for (let index: int = 0; index < visible.length; index++) {
            if (index >= plan.cells.length) break
            const rect: Rect = plan.cells[index]
            const x: number = rect.column * cellWidth
            const y: number = rect.row * cellHeight
            const cellW: number = Math.max(0, rect.columns * cellWidth - gap)
            const cellH: number = Math.max(0, rect.rows * cellHeight - gap)
            this.cells.push({ x: x, y: y, width: cellW, height: cellH } as CardCell)
            // Both bounds are fixed, so a leaf sees a definite box: that is what
            // lets text size its font to the cell instead of overflowing it.
            this.measureChild(visible[index], Constraints.someThatFitsWithOffset(constraints, 0, 0)
                .withFixedWidth(cellW)
                .withFixedHeight(cellH))
        }
        setNodeSize(node, boxWidth, plan.height)
    }

    protected override layoutChildren(
        node: ComponentNode,
        children: readonly ComponentNode[],
        x: number,
        y: number,
        width: number,
        height: number,
    ): void {
        const gap: number = this.cardStyle.gap ?? DEFAULT_GAP
        let index: int = 0
        const trace: string[] = []
        for (const child of children) {
            if (!child.style.visible) continue
            if (index >= this.cells.length) break
            const cell: CardCell = this.cells[index]
            if (PLAN_TRACE) {
                trace.push(`#${index}@${(x + cell.x + gap / 2).toFixed(0)},${(y + cell.y + gap / 2).toFixed(0)} ${cell.width.toFixed(0)}x${cell.height.toFixed(0)}`)
            }
            this.layoutChild(child, x + cell.x + gap / 2, y + cell.y + gap / 2, cell.width, cell.height)
            index++
        }
        if (PLAN_TRACE) {
            console.error(`[CardGridLayout] box=${width.toFixed(0)}x${height.toFixed(0)} at ${x.toFixed(0)},${y.toFixed(0)}  ${trace.join('  ')}`)
        }
    }
}

function widestSpan(spans: number[][]): int {
    let widest: int = 1
    for (let index: int = 0; index < spans.length; index++) {
        widest = Math.max(widest, spans[index][0].toInt()).toInt()
    }
    return widest
}

function extentOf(rects: Rect[], along: boolean): int {
    let extent: int = 1
    for (let index: int = 0; index < rects.length; index++) {
        const rect = rects[index]
        const edge: int = (along ? rect.column + rect.columns : rect.row + rect.rows)
        extent = Math.max(extent, edge).toInt()
    }
    return extent
}

/**
 * Hands the cut rectangles to the children. With no fill mode asked for, the
 * rectangles are shuffled, which is what lets the picture land anywhere on the
 * card instead of always in the top-left corner.
 */
function assignCells(pieces: Rect[], fill: CardFill | undefined, pool: number[]): Rect[] {
    if (fill === undefined) return shuffleCells(pieces, pool)
    if (fill === CardFill.Order) return pieces
    const sorted: Rect[] = []
    for (let index: int = 0; index < pieces.length; index++) sorted.push(pieces[index])
    sorted.sort((a: Rect, b: Rect): int => (b.columns * b.rows - a.columns * a.rows).toInt())
    return sorted
}

/*
Resolves the board, the cut and the box height. Two authoring modes, in order of
precedence: an explicit dissection, or a cut of a board — an explicit one, or one
taken from the seed. Either way the board is `columns` x `rows` square cells and
the cut divides it into one piece per child.
*/
function planCard(style: CardGridStyle, childCount: int, boxWidth: number, boxHeight: number): CardPlan | undefined {
    if (childCount <= 0 || boxWidth <= 0) return undefined
    const fill: CardFill | undefined = style.fill
    const pool: number[] = style.random ?? []

    if (style.pieces !== undefined) {
        const spans: number[][] = style.pieces!
        // @SuppressWarnings("union-call")
        const columns: int = (style.columns ?? widestSpan(spans)).toInt()
        const placed: Rect[] | undefined = placeSpans(columns, spans)
        if (placed === undefined) return undefined
        const shape: GridShape = {
            columns: extentOf(placed, true),
            rows: extentOf(placed, false),
        } as GridShape
        const height: number = boxHeight > 0 ? boxHeight : boxWidth * shape.rows / shape.columns
        return { shape: shape, cells: assignCells(placed, fill, pool), height: height } as CardPlan
    }

    // The board is drawn from the range, then capped by what the box can hold
    // at a usable cell size — a nested grid handed a quarter of the card must
    // not cut itself into eight 25px columns.
    const wanted: int = columnsForPool(pool)
    const fits: int = Math.max(1, Math.floor(boxWidth / MIN_CELL_SIZE)).toInt()
    const columns: int = (style.columns ?? Math.min(wanted, fits)).toInt()
    // Square cells, but never fewer of them than there are children: the cut
    // stops when it runs out of board, and a child past the last piece is a
    // child the card silently drops. A box wide enough for two columns and too
    // short for two rows is the case — the square-cell row count would leave the
    // board with one piece fewer than the card has leaves.
    const rows: int = (style.rows ?? Math.max(
        squareRows(columns, boxWidth, boxHeight),
        Math.ceil(childCount / columns).toInt())).toInt()
    const shape: GridShape = { columns: columns, rows: rows } as GridShape
    const pieces: Rect[] = cutBoard(columns, rows, childCount, pool)
    if (PLAN_TRACE) {
        const sig: string[] = []
        for (let index: int = 0; index < pieces.length; index++) {
            const r = pieces[index]
            sig.push(`${r.columns}x${r.rows}@${r.column},${r.row}`)
        }
        console.error(`[CardGridPlan] pool0=${poolValue0(pool)} children=${childCount} box=${boxWidth.toFixed(0)}x${boxHeight.toFixed(0)} board=${columns}x${rows} pieces=${sig.join(' ')}`)
    }
    const height: number = boxHeight > 0 ? boxHeight : boxWidth * rows / columns
    return { shape: shape, cells: assignCells(pieces, fill, pool), height: height } as CardPlan
}

/*
Divides the box it is given into cells, one child per cell. The board is square
cells, so it is a picture of the card; the cut across it is random and seeded, so
one card's composition differs from the next.
*/
@memo
export function CardGrid(style: CardGridStyle, @memo content?: () => void): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        UseLayout(new CardGridLayout(style))
        UseStyle(style)
        content?.()
    }
}

export interface CardTextStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    // @SuppressWarnings("optional-interface-property")
    fontStyle?: FontStyle
    // @SuppressWarnings("optional-interface-property")
    textAlign?: TextAlignment
    // @SuppressWarnings("optional-interface-property")
    maxLines?: number
}

/*
Text that fills its cell: it wraps, and its font size is the free variable. The
framework searches for the largest size that fits between the two bounds
(`computeAdaptiveFontSize`, a bisection bounded to 20 paragraph layouts), which
covers both the shrink and the grow direction.
*/
@memo
export function CardText(text: string, style?: CardTextStyle): void {
    Text(text, {
        minFontSize: DEFAULT_MIN_FONT,
        maxFontSize: DEFAULT_MAX_FONT,
        color: style?.color,
        fontStyle: style?.fontStyle,
        // Left by default: a cell is read as a block of content, and centred
        // text wobbles as the box grows.
        textAlign: style?.textAlign ?? TextAlignment.Start,
        maxLines: style?.maxLines,
        // Wrapping, and never cut: the font size is what gives, not the glyphs.
        textOverflow: TextOverflow.WrappingOverflow,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
        // The same inset the button in the next cell takes, read from the theme
        // rather than written here so the two move together. Without it the text
        // is sized to the whole cell and its first and last glyph sit on the
        // cell's edges, while the button beside it keeps a margin — the text
        // looks cramped next to it even though both fill the same box.
        padding: AmbientTheme().padding.buttonPadding,
    } as TextStyle)
}

export interface CardImageStyle extends Style {
    /** How the content meets the cell. Default [ImageFit.Contain] — the picture
        is scaled until its *smaller* side meets the cell, so the whole drawing
        stays visible and the leftover cell space falls outside it. A raster
        image may prefer [ImageFit.Cover], which fills the cell and crops. */
    // @SuppressWarnings("optional-interface-property")
    fit?: ImageFit
    /** Play the picture's CSS `@keyframes`. Default false. */
    // @SuppressWarnings("optional-interface-property")
    animated?: boolean
}

/*
An image in a cell. The cell is filled; the picture is grown as far as it can go
without cropping, preserving its aspect ratio.
*/
@memo
export function CardImage(url: string, style?: CardImageStyle, @memo content?: () => void): void {
    Image(url, {
        imageFit: style?.fit ?? ImageFit.Contain,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
    } as ImageStyle, content)
}

/*
An SVG in a cell, with the same sizing rule as [CardImage].

Both bounds are stretched, which is the whole point of this leaf: the picture
fills the cell it is handed rather than keeping the width and height written in
its own markup. An SVG that sizes itself is a picture floating in the middle of
a cell with dead space around it, and — because it is centred — one wider than
its cell hangs over the neighbour's.
*/
/* The radius an SVG is cropped to, matching the corner the cell-filling controls
paint on themselves. The picture is scaled to meet the cell on its smaller side,
so a drawing drawn to the viewBox edges reaches the cell's edges only on one axis
— and without a crop at the cell it comes out square-cornered there while every
control beside it is round. */
const CARD_SVG_CORNERS: number = 12

/*
An illustration fetched from its url, once.

Same contract as a photograph: the component is handed a url and paints what is
there. The cell is placed with an empty url and the server patches it to the
finished drawing when it is ready (see the spark op's startCardSvgDraw), so a
url arriving at all means the picture is already written — the cell fetches each
url once and never asks again. Nothing here is a poll: the server says when there
is a picture, the client does not ask.
*/
@memo
export function CardSvgFromUrl(url: string, style?: CardImageStyle): void {
    if (url.length === 0) {
        // The drawing has not been placed yet. The cell keeps the card's own
        // surface rather than a placeholder.
        return
    }
    const imageStyle: ImageStyle = {
        imageFit: style?.fit ?? ImageFit.Contain,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
        corners: roundedCorners(CARD_SVG_CORNERS),
        clippable: true,
    } as ImageStyle
    if (style?.animated === true) {
        // The drawing carries a `<style>` block of `@keyframes`: play them on the
        // animated painter (and its clock) rather than the static one, which
        // would ignore the CSS and paint only the first frame.
        AnimatedSVGFromUrl(url, imageStyle)
    } else {
        SVGImageFromUrl(url, imageStyle)
    }
}

/*
A photograph in a cell, once the server has one.

There is no fetch to make and nothing to wait for: the cell was placed with an
empty url and the server searches behind it, so a url arriving at all means the
picture is already written and the client's own fetch will land. That is why
this leaf is the plain [CardImage] — the picture is loaded once, by the loader
that loads every other picture in the app.

What this deliberately is *not* is a poll. Asking again on a clock looks harmless
— one request per second and a half per cell — but the leaf is re-composed on
every frame of that clock, and a re-composition that allocates a painter is a
native allocation per frame; the graphics layer does not survive many cards of
that. The server says when there is a picture; the client does not ask.
*/
@memo
export function CardImageFromUrl(url: string, style?: CardImageStyle): void {
    if (url.length === 0) {
        // The search has not answered yet. The cell keeps the card's own
        // surface rather than a placeholder — a placeholder would be a picture
        // of nothing, and nothing downstream could tell it from the real one.
        return
    }
    CardImage(url, {
        fit: style?.fit ?? ImageFit.Cover,
    } as CardImageStyle)
}

@memo
export function CardSvgImage(svgContent: string, style?: CardImageStyle): void {
    const imageStyle: ImageStyle = {
        // Contain, not Cover: an illustration is drawn whole or not at all, and a
        // 2:1 drawing cropped to fill a tall cell loses both its sides. The
        // rounding still applies, because the leftover space is still inside the
        // cell the corners are cut from.
        imageFit: style?.fit ?? ImageFit.Contain,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
        corners: roundedCorners(CARD_SVG_CORNERS),
        clippable: true,
    } as ImageStyle
    if (style?.animated === true) {
        AnimatedSVG(svgContent, imageStyle)
    } else {
        SVGImage(svgContent, imageStyle)
    }
}

/** A glyph in a cell: an image that is centred rather than stretched. */
@memo
export function CardIcon(url: string, style?: CardImageStyle): void {
    Image(url, {
        imageFit: ImageFit.Contain,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
    } as ImageStyle)
}

export interface CardSliderStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    value?: number
    // @SuppressWarnings("optional-interface-property")
    min?: number
    // @SuppressWarnings("optional-interface-property")
    max?: number
    /** Fixed [Orientation]. When omitted, the slider orients itself to the cell:
        a cell taller than it is wide is a vertical slider, wider is horizontal. */
    // @SuppressWarnings("optional-interface-property")
    orientation?: Orientation
    // @SuppressWarnings("optional-interface-property")
    label?: string
    // @SuppressWarnings("optional-interface-property")
    showTips?: boolean
    // @SuppressWarnings("optional-interface-property")
    trackThickness?: number
    // @SuppressWarnings("optional-interface-property")
    onValueChanged?: (value: number) => void
}

/*
A slider that fills its cell along its own axis, with its label beside it.

Orientation follows the box unless the caller fixed one: the first layout reports
the cell's bounds, and a cell taller than it is wide turns the slider vertical —
the drag axis and the thumb both re-orient, so the control stays usable in a
narrow cell instead of lying across it.
*/

// Detects the axis from the cell's box and re-orients via `scheduleCallback`,
// as [FixedCardLayout] does — mutating reactive state mid-measure would
// re-enter the layout.
class CardSliderLayout extends BoxLayout {
    private readonly vertical: MutableState<boolean>
    private readonly fixed: boolean

    constructor(vertical: MutableState<boolean>, fixed: boolean) {
        super()
        this.vertical = vertical
        this.fixed = fixed
    }

    override measure(node: ComponentNode, constraints: Constraints): void {
        super.measure(node, constraints)
        if (!this.fixed && node.boxWidth > 0 && node.boxHeight > 0) {
            const isVertical: boolean = node.boxHeight > node.boxWidth
            if (this.vertical.value !== isVertical) {
                const resolved: boolean = isVertical
                scheduleCallback(() => {
                    this.vertical.value = resolved
                })
            }
        }
    }
}

@memo
export function CardSlider(style?: CardSliderStyle): void {
    const state: SliderState = rememberSliderState(style?.value ?? 0)
    // Follow the box unless an orientation was fixed. The layout reports the
    // cell's bounds on the first measure, so the first paint is the horizontal
    // default and the slider re-orients the moment its cell is measured.
    const fixed: boolean = style?.orientation !== undefined
    const vertical = rememberMutableState<boolean>(style?.orientation === Orientation.Vertical)
    // The wrapping container carries the custom layout that reads the cell's box;
    // the Row/Column inside keeps the label beside (vertical) or below
    // (horizontal) the track. Each branch inlines its own Slider style, so the
    // orientation is decided by the branch: `vertical.value` is only read at the
    // `if`, never frozen into an outer `const`.
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        UseLayout(new CardSliderLayout(vertical, fixed))
        if (vertical.value) {
            Row({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.Center,
                contentGap: 4,
            }) {
                Slider(state, {
                    start: style?.min ?? 0,
                    end: style?.max ?? 100,
                    orientation: Orientation.Vertical,
                    trackThickness: style?.trackThickness,
                    // The themed track is nearly invisible on a dark card, so the
                    // slider borrows the surface's own contrast roles.
                    trackColor: AmbientTheme().colors.container.tertiary,
                    progressColor: AmbientTheme().colors.base.primary,
                    thumbColor: AmbientTheme().colors.base.primary,
                    showTips: style?.showTips ?? false,
                    onValueChanged: style?.onValueChanged,
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Stretched,
                } as SliderStyle)
                if (style?.label !== undefined) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    CardText(style!.label!, { maxLines: 1 } as CardTextStyle)
                }
            }
        } else {
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.Center,
                contentGap: 4,
            }) {
                Slider(state, {
                    start: style?.min ?? 0,
                    end: style?.max ?? 100,
                    orientation: Orientation.Horizontal,
                    trackThickness: style?.trackThickness,
                    // The themed track is nearly invisible on a dark card, so the
                    // slider borrows the surface's own contrast roles.
                    trackColor: AmbientTheme().colors.container.tertiary,
                    progressColor: AmbientTheme().colors.base.primary,
                    thumbColor: AmbientTheme().colors.base.primary,
                    showTips: style?.showTips ?? false,
                    onValueChanged: style?.onValueChanged,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                } as SliderStyle)
                if (style?.label !== undefined) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    CardText(style!.label!, { maxLines: 1 } as CardTextStyle)
                }
            }
        }
    }
}

export interface CardTextFieldStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    value?: string
    // @SuppressWarnings("optional-interface-property")
    placeholder?: string
    /** Keep the text on one line. Default false — a cell wraps its content. */
    // @SuppressWarnings("optional-interface-property")
    oneline?: boolean
    /** Smallest size the text may shrink to. Default 8. */
    // @SuppressWarnings("optional-interface-property")
    minFontSize?: number
    /** Largest size the text may grow to. Default 96. */
    // @SuppressWarnings("optional-interface-property")
    maxFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    onValueChanged?: (value: string) => void
}

/*
An editable field that fills its cell, the way [CardText] fills one.

Both bounds are stretched, so the field takes the box it is handed instead of
sizing to its content — the cell is the box, and a field that ignores it leaves
the card looking broken around it. The text wraps within that box, and its type
is allowed to give before the glyphs do: `minFontSize`/`maxFontSize` are the same
bounds [CardText] uses, so a field and a label in cells of one card read at
compatible scales.
*/
@memo
export function CardTextField(style?: CardTextFieldStyle): void {
    const state: TextFieldState = rememberTextFieldState(style?.value ?? "")
    TextField(state, {
        oneline: style?.oneline ?? false,
        minFontSize: DEFAULT_MIN_FONT,
        maxFontSize: DEFAULT_MAX_FONT,
        placeholderText: style?.placeholder,
        onValueChanged: style?.onValueChanged,
        copyable: true,
        pasteable: true,
        textOverflow: TextOverflow.WrappingOverflow,
        // Width stretched, height *wrapped* — the pair a2ui's own TextField pins,
        // and not a style preference. A wrapping field with an adaptive font that
        // is stretched on both axes inside a fixed cell never settles its
        // measured height: the layout re-measures every frame, the frame loop
        // spins (`passes=N drawn=false`) and the runtime aborts a minute or two
        // later. Every spark card carries one of these in its offer cell, which
        // is why the whole app kept dying. `alignment` keeps the text at the
        // bottom of the cell, which is where the line being written belongs.
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.StartBottom,
    } as TextFieldStyle)
}

export interface CardButtonStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    disabled?: boolean
}

/** A button whose label fills it, and whose tap area is the whole cell. */
@memo
export function CardButton(label: string, style?: CardButtonStyle): void {
    Button({
        text: label,
        disabled: style?.disabled,
        onClick: style?.onClick,
        // Width-driven rather than square, and rounded rather than a pill: a
        // card cell is a rectangle.
        buttonShape: ButtonShapeType.Rectangle,
        buttonCorners: ButtonCornersType.Rounded,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
    } as ButtonStyle)
}

export interface CardOptionStyle extends Style {
    /** Draw as a radio button rather than a checkbox. */
    // @SuppressWarnings("optional-interface-property")
    radio?: boolean
    /** Stack the marker above the label instead of beside it — what a tall or
        narrow cell wants. Defaults to the row form. */
    // @SuppressWarnings("optional-interface-property")
    orientation?: Orientation
    // @SuppressWarnings("optional-interface-property")
    onToggle?: () => void
}

/*
One choice in a cell. A picker is not a separate component: it is a [CardGrid]
with one cell per option, so the same option widget reads as a chip row in a
wide card and an option list in a tall one, with no variant to choose.
*/
@memo
export function CardOption(label: string, selected: boolean, style?: CardOptionStyle): void {
    const stacked: boolean = style?.orientation === Orientation.Vertical
    const checkedStyle: CheckedButtonStyle = {
        text: label,
        onClick: (event: PointerEvent): void => {
            event.consume()
            style?.onToggle?.()
        },
        orientation: stacked ? Orientation.Vertical : Orientation.Horizontal,
        alignment: stacked ? Alignment.CenterTop : Alignment.StartCenter,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    } as CheckedButtonStyle
    if (style?.radio === true) {
        RadioButton(selected, checkedStyle)
    } else {
        CheckBox(selected, checkedStyle)
    }
}

