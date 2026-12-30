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

import { memo } from "arkui.incremental.runtime.annotations"
import { RepeatByArray } from "arkui.incremental.runtime"
import {
    FontCollection,
    FontStyle,
    ParagraphBuilder,
    ParagraphStyle,
    Platform,
    TextStyle,
} from "arktsx.graphics"
import { makeFontCollection } from "arktsx.diagram"
import {
    Color,
    Column,
    Container,
    HorizontalAlignment,
    indents,
    lerpRGB,
    IconColorLayer,
    MultiColorIcon,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    TextAlignment,
    VerticalAlignment,
} from "arktsx.ui"
import { DenseSlide } from "./dense"
import { SlideImage } from "./media"
import { RevealDirection, RevealFrom } from "./fragment"
import { SlideHeader } from "./slides"
import { currentSlideTheme, SlideTheme } from "./theme"

/**
 * Org charts — the 组织架构图 of a corporate deck: a team tree of identical
 * boxes hung on a hairline elbow tree.
 *
 * Two things make it read as a corporate chart rather than a diagram of boxes.
 * Cards are sized **per level, not per node**: every card in a band is exactly
 * as wide and as tall as its siblings, so a level reads as a row of identical
 * boxes that the connectors articulate instead of a ragged line of panels sized
 * to their own copy. And the boxes are shaded by level (由深入浅): a solid brand
 * card at the root, a wash of the same hue for its direct reports, plain panels
 * below.
 *
 * The tree is built from layout primitives rather than drawn on a canvas, so
 * every card stays live text: it reads the ambient slide theme, carries 【…】
 * emphasis at the deck's own type scale, animates with the reveal fragments,
 * and rasterizes with the rest of the slide on PDF/PPTX export.
 */

/** A node in an org tree: a unit, a team, or a person. */
export interface OrgNode {
    /** Card headline. */
    name: string
    /** Second line — the role, or the unit's counterpart name. */
    // @SuppressWarnings("optional-interface-property")
    role?: string
    /** Muted third line — the unit's scope or responsibilities. */
    // @SuppressWarnings("optional-interface-property")
    detail?: string
    /** Short tag in a chip above the name (a role abbreviation, e.g. `"SR"`). */
    // @SuppressWarnings("optional-interface-property")
    abbr?: string
    /** Portrait for the card's name row, as an asset URL or path. Rendered square-cropped at [CARD_AVATAR_SIZE]. */
    // @SuppressWarnings("optional-interface-property")
    photo?: string
    /**
     * Mark for a unit card's head: SVG path layers drawn by [MultiColorIcon]
     * beside the name, in place of a portrait. Layers are painted in array
     * order, so a tile and its glyph stack without a second box. A node that
     * carries both a [photo] and a `mark` shows the portrait — the two are
     * alternatives, not a pair.
     */
    // @SuppressWarnings("optional-interface-property")
    mark?: Array<IconColorLayer>
    /** Figure pinned to the card's bottom edge, in the accent color (a headcount, a FY target). */
    // @SuppressWarnings("optional-interface-property")
    metric?: string
    /**
     * Card treatment. `"unit"` (the default) shades by depth; `"lead"` forces
     * the solid brand card; `"support"` moves the card and its wash onto the
     * secondary hue, so a functional (支撑线) branch reads off the core
     * delivery line at a glance.
     */
    // @SuppressWarnings("optional-interface-property")
    kind?: string
    /** Direct reports. */
    // @SuppressWarnings("optional-interface-property")
    children?: Array<OrgNode>
}

/**
 * Knobs for [OrgChart]. Geometry is a property of the deck's density, so the
 * defaults come from the theme and a dense deck gets a tighter chart than a
 * spacious one; every field is clamped to a range a slide body can hold.
 */
export interface OrgChartOptions {
    /**
     * Card width in dp, clamped to 96…480. Setting it takes over the geometry:
     * the chart is then laid out at exactly this width and may run past the
     * slide. Unset (the default) fits the tree to [fitWidth] instead.
     */
    // @SuppressWarnings("optional-interface-property")
    cardWidth?: int
    /**
     * Width the tree is fitted into, in dp (default 1200 — the body of a
     * 1280×720 slide at the dense gutter). The chart prefers [maxCardWidth]
     * cards and narrows them only as far as the widest band requires; pass 0 to
     * lay the tree out at [maxCardWidth] regardless of width.
     */
    // @SuppressWarnings("optional-interface-property")
    fitWidth?: int
    /** The card width the fitting pass prefers, capped by [fitWidth] (default 236, clamped to 96…480). */
    // @SuppressWarnings("optional-interface-property")
    maxCardWidth?: int
    /** Clear gutter around a card, in dp — half of it on each side (default: the theme gap, clamped to 12…28). */
    // @SuppressWarnings("optional-interface-property")
    cardGap?: int
    /** Vertical run of one connector elbow, in dp (default: the theme gap, clamped to 24…40). */
    // @SuppressWarnings("optional-interface-property")
    connector?: int
    /**
     * Fragment step the chart reveals at; 0 (the default) renders it
     * immediately. The tree is revealed as one block, and the slide's
     * `fragmentCount` must cover this step.
     */
    // @SuppressWarnings("optional-interface-property")
    revealFrom?: int
}

const NO_CHILDREN: Array<OrgNode> = []

function clampInt(value: int, low: int, high: int): int {
    if (value < low) return low
    if (value > high) return high
    return value
}

const CARD_MIN_WIDTH: int = 96
const CARD_MAX_WIDTH: int = 480
/** Narrowest the line owner's card is allowed to get when the tree is fitted tight. */
const LEAD_MIN_WIDTH: int = 208
/** Default width the tree is fitted into: a 1280×720 slide at the dense gutter. */
const DEFAULT_FIT_WIDTH: int = 1200
/** Default preferred card width — a two-line unit card with room for a role line. */
const DEFAULT_CARD_WIDTH: int = 236
/** Card padding and the gap between its text fields. */
const CARD_PAD_H: int = 14
const CARD_PAD_V: int = 10
const CARD_LINE_GAP: int = 3
/** The chip's own vertical padding, inside its pill. */
const CHIP_PAD_V: int = 2
/** Portrait box beside a name, in dp. */
const CARD_AVATAR_SIZE: int = 44
/** Gap between a portrait and the name it sits beside. */
const CARD_AVATAR_GAP: int = 8
/** Mark box in a card head, in dp. */
const CARD_MARK_SIZE: int = 32
/**
 * Narrowest the line owner's card may get when its root carries a head mark.
 * The mark is drawn out of the name's width, so the owner's card has to be
 * wider than [LEAD_MIN_WIDTH] for a title-sized name to still break at the
 * space rather than mid-phrase — a root whose name wraps to three lines reads
 * as a squeezed box, not a heading.
 */
const LEAD_MARK_MIN_WIDTH: int = 248
/** No mark, for the `??` fallbacks — a shared empty list rather than a fresh one per node. */
const NO_MARK: Array<IconColorLayer> = []
/**
 * Slack added to a level's measured height. The same text measured here and
 * laid out inside the card agree to within a pixel — the engine rounds the
 * padding and gap stack on its own side — and a box a pixel short clips the
 * last line, which reads far worse than a box a pixel loose.
 */
const CARD_HEIGHT_SLACK: int = 2
/** Fraction of the content width the measurement gives up, so it wraps no later than the renderer does. */
const CARD_MEASURE_MARGIN: float = 0.02f

/**
 * Measures card fields with the same paragraph engine that paints them: the
 * text is laid out at the card's content width and the paragraph reports its
 * own height. The chart sizes every box from these numbers, so they have to be
 * the renderer's rather than an estimate's — an under-estimate clips the copy,
 * and an over-estimate spends air on every card in the level.
 *
 * The face is the platform default, which is what `FontFamily.Default` resolves
 * to for every built-in preso theme; a deck on [themeWithFont] measures against
 * the default face, so its boxes come out a little loose.
 */
class CardMeasure {
    private readonly fontCollection: FontCollection
    private readonly style: TextStyle

    constructor() {
        this.fontCollection = makeFontCollection()
        this.style = TextStyle.make()
        this.style.setFontFamilies(Platform.defaultFontFamilies)
    }

    /** Wrapped height of `text` at `fontSize` inside `contentWidth`, in dp (0 for empty text). */
    heightOf(text: string, fontSize: int, contentWidth: int): int {
        if (text == "") return 0
        this.style.setFontSize(fontSize.toFloat())
        const builder = ParagraphBuilder.make(ParagraphStyle.make(), this.fontCollection)
        const paragraph = builder.pushStyle(this.style).addText(text).popStyle().build()
        builder.close()
        paragraph.layout(contentWidth.toFloat())
        const height = Math.ceil(paragraph.height).toInt()
        paragraph.close()
        return height
    }

    close(): void {
        this.style.close()
    }
}

/** The card type scale, resolved from the theme once per render. */
export class OrgTypeScale {
    readonly name: int
    readonly role: int
    readonly detail: int
    readonly chip: int

    constructor(name: int, role: int, detail: int, chip: int) {
        this.name = name
        this.role = role
        this.detail = detail
        this.chip = chip
    }
}

/**
 * Card type steps below the slide's body scale: a chart stacks three or four
 * level bands into a single body, where a name at `subtitleSize` (26 on the
 * dense scale) wraps a four-character unit name inside a 236dp card. Every size
 * derives from the theme's caption, so the spacious and dense profiles each get
 * a proportionate face rather than one hardcoded scale.
 */
export function orgTypeScale(theme: SlideTheme): OrgTypeScale {
    return new OrgTypeScale(
        Math.max((theme.captionSize.toFloat() * 1.4f).toInt(), 20).toInt(),
        Math.max((theme.captionSize.toFloat() * 1.0f).toInt(), 15).toInt(),
        Math.max((theme.captionSize.toFloat() * 0.9f).toInt(), 13).toInt(),
        Math.max((theme.captionSize.toFloat() * 0.85f).toInt(), 12).toInt())
}

/**
 * The width a card is drawn at. The line owner is the one heterogeneous card in
 * the chart — a title-sized box over its reports, which is what makes the tree
 * read as a tree. It never widens a band (a card is centred over its reports,
 * so it only has to fit within them), only its own box.
 */
function nodeWidth(depth: int, kind: string, cardWidth: int, leadWidth: int): int {
    return (depth <= 0 || kind == "lead") ? leadWidth : cardWidth
}

/**
 * One field's box height on a card of `cardWidth`.
 *
 * Measured a little narrower than the card's real content box, on purpose. This
 * measurement and the renderer lay the same string out in parallel, and they
 * disagree by a fraction of a percent — a name that comes to 207.4dp in a 208dp
 * box measures as one line here and wraps to two in the card. Erring narrow
 * costs a line of air on the handful of strings that sit on the boundary; erring
 * wide clips the last line of the card, which is what a reader actually sees.
 */
function fieldHeight(measure: CardMeasure, text: string, fontSize: int, cardWidth: int, reserve: int): int {
    const contentWidth = Math.max(cardWidth - CARD_PAD_H * 2 - reserve, 1).toInt()
    const margin = Math.max(2, Math.round(contentWidth.toFloat() * CARD_MEASURE_MARGIN).toInt())
    return measure.heightOf(text, fontSize, Math.max(contentWidth - margin, 1).toInt())
}

/** The chip's own band: its own line plus the pill's vertical padding. */
function chipHeight(measure: CardMeasure, abbr: string, type: OrgTypeScale, cardWidth: int): int {
    return fieldHeight(measure, abbr, type.chip, cardWidth, 0) + CHIP_PAD_V * 2
}

/**
 * The height of one card's content: its fields measured at the width the card
 * is drawn at, plus padding and the gaps between them. This is the *content*
 * height — the card's box is then set to its level's uniform height, and the
 * spacer inside takes up whatever slack that leaves.
 */
export function measuredCardHeight(node: OrgNode, cardWidth: int, type: OrgTypeScale): int {
    const measure = new CardMeasure()
    try {
        return cardContentHeight(measure, node, cardWidth, type)
    } finally {
        measure.close()
    }
}

function cardContentHeight(measure: CardMeasure, node: OrgNode, cardWidth: int, type: OrgTypeScale): int {
    const photo = node.photo ?? ""
    const abbr = node.abbr ?? ""
    const role = node.role ?? ""
    let children = 0
    let height = CARD_PAD_V * 2
    if (photo != "" || abbr != "") {
        let head = abbr != "" ? chipHeight(measure, abbr, type, cardWidth) : 0
        if (photo != "") head = Math.max(head, CARD_AVATAR_SIZE).toInt()
        height += head
        children++
    }
    if (hasMarkHead(node)) {
        // The mark sits in the name's own row rather than in a row above it, so
        // it costs the name no height — only the width it reserves, which is
        // why the head is measured at the reserved width and why the line
        // owner's card widens for it. The row is as tall as the taller of the
        // tile and the two text lines beside it.
        const reserve = CARD_MARK_SIZE + CARD_AVATAR_GAP
        let stacked = fieldHeight(measure, node.name, type.name, cardWidth, reserve)
        if (role != "") stacked += CARD_LINE_GAP + fieldHeight(measure, role, type.role, cardWidth, reserve)
        height += Math.max(CARD_MARK_SIZE, stacked).toInt()
        children++
    } else {
        height += fieldHeight(measure, node.name, type.name, cardWidth, 0)
        children++
        if (role != "") {
            height += fieldHeight(measure, role, type.role, cardWidth, 0)
            children++
        }
    }
    const detail = node.detail ?? ""
    if (detail != "") {
        height += fieldHeight(measure, detail, type.detail, cardWidth, 0)
        children++
    }
    const metric = node.metric ?? ""
    if (metric != "") {
        height += fieldHeight(measure, metric, type.role, cardWidth, 0)
        children += 2
    }
    return height + (children - 1) * CARD_LINE_GAP + CARD_HEIGHT_SLACK
}

/**
 * The uniform card height for each level, indexed by depth: a level's cards are
 * all drawn at the height of its tallest content. That is what makes a band
 * read as a row of identical boxes — sizing each card to its own copy gives a
 * ragged line instead, and one height for the whole chart spends a level's
 * longest line on every box in the tree. The cost is that the longest line in a
 * level sets that level's height, so copy should stay as terse as the level it
 * describes.
 */
export function orgLevelHeights(root: OrgNode, cardWidth: int, leadWidth: int, type: OrgTypeScale): Array<int> {
    const measure = new CardMeasure()
    try {
        const heights: Array<int> = []
        collectLevelHeights(measure, root, 0, cardWidth, leadWidth, type, heights)
        return heights
    } finally {
        measure.close()
    }
}

function collectLevelHeights(
    measure: CardMeasure,
    node: OrgNode,
    depth: int,
    cardWidth: int,
    leadWidth: int,
    type: OrgTypeScale,
    heights: Array<int>,
): void {
    while (heights.length <= depth) {
        heights.push(0)
    }
    const card = cardContentHeight(measure, node, nodeWidth(depth, node.kind ?? "", cardWidth, leadWidth), type)
    if (card > heights[depth]) {
        heights[depth] = card
    }
    const reports = node.children ?? NO_CHILDREN
    for (let i = 0; i < reports.length; i++) {
        collectLevelHeights(measure, reports[i], depth + 1, cardWidth, leadWidth, type, heights)
    }
}

/** Resolved geometry and type for one render — the recursion threads a single value instead of a parameter list. */
export class OrgLayout {
    /** The width every unit card is drawn at. */
    readonly cardWidth: int
    /** The line owner's card width — the chart's one heterogeneous box (see [nodeWidth]). */
    readonly leadWidth: int
    /** The uniform card height per level, indexed by depth (see [orgLevelHeights]). */
    readonly heights: Array<int>
    readonly cardGap: int
    /** One full connector elbow: the stub above a band bus plus a cell's drop below it. */
    readonly run: int
    /** Half a run — the stub, and separately each drop. */
    readonly half: int
    readonly revealFrom: int
    readonly type: OrgTypeScale

    constructor(cardWidth: int, leadWidth: int, heights: Array<int>, cardGap: int, run: int, revealFrom: int, type: OrgTypeScale) {
        this.cardWidth = cardWidth
        this.leadWidth = leadWidth
        this.heights = heights
        this.cardGap = cardGap
        this.run = run
        this.half = Math.max((run.toFloat() / 2.0f).toInt(), 8).toInt()
        this.revealFrom = revealFrom
        this.type = type
    }
}

/**
 * The widest card whose tree still fits `target`. A chart that runs off the
 * slide is worse than a narrow one: cards keep their type and wrap, the band
 * only gets tighter. `orgSubtreeWidth` is monotonic in the card width, so the
 * search halves the range a handful of times.
 */
export function fitCardWidth(root: OrgNode, cardGap: int, target: int, ceiling: int): int {
    const cap = clampInt(ceiling, CARD_MIN_WIDTH, CARD_MAX_WIDTH)
    if (target <= 0) return cap
    if (fitsWithin(root, cap, cardGap, target)) return cap
    let low = CARD_MIN_WIDTH
    let high = cap
    for (let i = 0; i < 8; i++) {
        const mid = (low + high) / 2
        if (fitsWithin(root, mid, cardGap, target)) {
            low = mid
        } else {
            high = mid
        }
    }
    return low
}

/**
 * Whether a tree laid out at `cardWidth` stays inside `target` — the predicate
 * the fitting search halves on. The root's wider lead card counts: it is drawn
 * outside its band, so a root with no reports (or very few) is as wide as that
 * card and nothing else would notice.
 */
function fitsWithin(root: OrgNode, cardWidth: int, cardGap: int, target: int): boolean {
    return Math.max(orgSubtreeWidth(root, cardWidth, cardGap), leadWidthFor(cardWidth, root) + cardGap * 2) <= target
}

/** Whether a node's card draws the mark head — a mark, and no portrait to take its place. */
function hasMarkHead(node: OrgNode): boolean {
    return (node.mark ?? NO_MARK).length > 0 && (node.photo ?? "") == ""
}

/** The line owner's card width for a given unit width. */
function leadWidthFor(cardWidth: int, root?: OrgNode): int {
    const base = Math.max(cardWidth, LEAD_MIN_WIDTH).toInt()
    if (root === undefined || !hasMarkHead(root)) return base
    return Math.max(base, LEAD_MARK_MIN_WIDTH).toInt()
}

/** Resolves the caller's options against the theme and the tree, clamping every value to a range a slide body can hold. */
export function resolveOrgLayout(theme: SlideTheme, root: OrgNode, options?: OrgChartOptions): OrgLayout {
    const o = options
    const cardGap = clampInt(o?.cardGap ?? theme.gap, 12, 28)
    const ceiling = clampInt(o?.maxCardWidth ?? DEFAULT_CARD_WIDTH, CARD_MIN_WIDTH, CARD_MAX_WIDTH)
    const explicit = o?.cardWidth
    const cardWidth = explicit !== undefined
        // @SuppressWarnings("redundant-non-null-assertion")
        ? clampInt(explicit!, CARD_MIN_WIDTH, CARD_MAX_WIDTH)
        : fitCardWidth(root, cardGap, o?.fitWidth ?? DEFAULT_FIT_WIDTH, ceiling)
    const type = orgTypeScale(theme)
    const leadWidth = leadWidthFor(cardWidth, root)
    return new OrgLayout(
        cardWidth,
        leadWidth,
        orgLevelHeights(root, cardWidth, leadWidth, type),
        cardGap,
        clampInt(o?.connector ?? theme.gap, 24, 40),
        Math.max(o?.revealFrom ?? 0, 0).toInt(),
        type)
}

/** A card's paints, resolved once per node from the ambient slide theme. */
export class OrgFace {
    readonly fill: Color
    readonly border: Color
    readonly name: Color
    readonly body: Color
    readonly detail: Color
    readonly metric: Color

    constructor(fill: Color, border: Color, name: Color, body: Color, detail: Color, metric: Color) {
        this.fill = fill
        this.border = border
        this.name = name
        this.body = body
        this.detail = detail
        this.metric = metric
    }
}

/**
 * The level grammar (由深入浅): the line owner is a solid brand card, its direct
 * reports a light wash of the same hue with that hue as their name color, and
 * everything below a plain panel whose hairline fades with each further level.
 * A `"support"` node swaps in the secondary hue, which is how the corporate
 * charts mark the functional line — by color, not by shape.
 *
 * The root is the only large accent field in the chart: the corporate style
 * guides cap brand red at roughly a tenth of a page, and the graded washes plus
 * white panels below it are what keeps the chart inside that budget.
 */
export function orgFace(theme: SlideTheme, depth: int, kind: string): OrgFace {
    const hue = kind == "support" ? theme.accentAlt : theme.accent
    if (kind == "lead" || depth <= 0) {
        return new OrgFace(hue, hue, theme.onAccent,
            theme.onAccent.withAlpha(216), theme.onAccent.withAlpha(170), theme.onAccent)
    }
    if (depth == 1) {
        return new OrgFace(
            lerpRGB(0.12, theme.surface, hue),
            lerpRGB(0.45, theme.surfaceBorder, hue),
            hue, theme.textSecondary, theme.textMuted, hue)
    }
    // Deeper bands step the rule toward the page, so the hairline recedes with
    // the level instead of brightening against it.
    const rule = depth >= 3 ? lerpRGB(0.55, theme.surfaceBorder, theme.background) : theme.surfaceBorder
    return new OrgFace(theme.surface, rule, theme.textPrimary, theme.textSecondary, theme.textMuted, theme.accent)
}

/** The abbreviation chip above a name — a tint of the card's own accent, so it reads on any level's fill. */
@memo
function OrgChip(text: string, face: OrgFace, size: int): void {
    const theme = currentSlideTheme()
    Container({
        // A box defaults to stretched on both axes; the chip has to hug its tag
        // or it inflates into a tinted block across the card. A hugging child
        // also places itself by its OWN alignment, not the column's, so the
        // chip carries Start to stay on the card's left edge.
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        horizontalAlignment: HorizontalAlignment.Start,
        backgroundColor: face.metric.withAlpha(30),
        corners: RoundedCorners.dp(Math.max(theme.radius, 3)),
        padding: indents(8, CHIP_PAD_V, 8, CHIP_PAD_V),
    }) {
        Text(text, {
            fontSize: size,
            color: face.name,
            fontFamily: theme.fontFamily,
            fontStyle: FontStyle.BOLD,
            letterSpacing: 1,
        })
    }
}

/**
 * One unit card at the chart's single card size: optional chip, name, role,
 * detail, and the metric pinned to the bottom edge. The box is a fixed height,
 * so the column stretches to fill it and a spacer pushes the metric down —
 * every card's metric then sits on the same line across the whole chart.
 */
@memo
function OrgCard(node: OrgNode, depth: int, layout: OrgLayout): void {
    const theme = currentSlideTheme()
    const face = orgFace(theme, depth, node.kind ?? "")
    const type = layout.type
    const metric = node.metric ?? ""
    // A level's height is uniform by construction, and [orgLevelHeights] always
    // covers at least the root, so the lookup cannot fall off the end.
    const level = Math.min(depth, layout.heights.length - 1).toInt()
    Container({
        width: nodeWidth(depth, node.kind ?? "", layout.cardWidth, layout.leadWidth),
        height: layout.heights[level],
        margin: indents(layout.cardGap, 0, layout.cardGap, 0),
        backgroundColor: face.fill,
        stroke: stroke(1, face.border),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(CARD_PAD_H, CARD_PAD_V, CARD_PAD_H, CARD_PAD_V),
    }) {
        Column({
            contentGap: CARD_LINE_GAP,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            if ((node.photo ?? "") != "" || (node.abbr ?? "") != "") {
                Row({
                    contentGap: CARD_AVATAR_GAP,
                    verticalAlignment: VerticalAlignment.Center,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    if ((node.photo ?? "") != "") {
                        SlideImage(node.photo!, CARD_AVATAR_SIZE, CARD_AVATAR_SIZE,
                            Math.max(theme.radius, CARD_AVATAR_SIZE / 8).toInt())
                    }
                    if ((node.abbr ?? "") != "") {
                        OrgChip(node.abbr!, face, type.chip)
                    }
                }
            }
            if (hasMarkHead(node)) {
                // Tile and title block share one row, the tile aligned to the
                // name's own line box: a 32dp tile against a 30dp line sits on
                // the heading, where centring it on a two-line block would drop
                // it to the role and read as a bullet rather than a mark.
                Row({
                    contentGap: CARD_AVATAR_GAP,
                    verticalAlignment: VerticalAlignment.Top,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    // The mark's own cell, hugging exactly the tile: an image
                    // stretches to the row's cross axis, and a 32dp tile drawn
                    // centred inside an 85dp box lands beside the role line
                    // however the row is aligned. Boxed to its own size, the
                    // row's Top alignment is what places it.
                    Container({
                        width: CARD_MARK_SIZE,
                        height: CARD_MARK_SIZE,
                        widthPolicy: SizePolicy.Wrapped,
                        heightPolicy: SizePolicy.Wrapped,
                        // A hugging child places itself by its OWN alignment, not
                        // the row's — the row's Top is what the box would use if
                        // it stretched, and it does not. Same rule as the chip.
                        verticalAlignment: VerticalAlignment.Top,
                    }) {
                        MultiColorIcon(CARD_MARK_SIZE, node.mark!)
                    }
                    Column({
                        contentGap: CARD_LINE_GAP,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        contentHorizontalAlignment: HorizontalAlignment.Start,
                    }) {
                        Text(node.name, {
                            fontSize: type.name,
                            color: face.name,
                            fontFamily: theme.fontFamily,
                            fontStyle: FontStyle.BOLD,
                            widthPolicy: SizePolicy.Stretched,
                        })
                        if ((node.role ?? "") != "") {
                            Text(node.role!, {
                                fontSize: type.role,
                                color: face.body,
                                fontFamily: theme.fontFamily,
                                widthPolicy: SizePolicy.Stretched,
                            })
                        }
                    }
                }
            } else {
                Text(node.name, {
                    fontSize: type.name,
                    color: face.name,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    widthPolicy: SizePolicy.Stretched,
                })
                if ((node.role ?? "") != "") {
                    Text(node.role!, {
                        fontSize: type.role,
                        color: face.body,
                        fontFamily: theme.fontFamily,
                        widthPolicy: SizePolicy.Stretched,
                    })
                }
            }
            if ((node.detail ?? "") != "") {
                Text(node.detail!, {
                    fontSize: type.detail,
                    color: face.detail,
                    fontFamily: theme.fontFamily,
                    widthPolicy: SizePolicy.Stretched,
                })
            }
            if (metric != "") {
                // Slack goes to the spacer, not into the metric's own gap.
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                })
                Text(metric, {
                    fontSize: type.role,
                    color: face.metric,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    widthPolicy: SizePolicy.Stretched,
                    textAlign: TextAlignment.End,
                })
            }
        }
    }
}

/**
 * One cell of a band: the piece of bus between this child and its neighbour,
 * the drop to the child, then the child's own subtree.
 *
 * The bus is two explicit half-width runs rather than one spanning rule,
 * because a flow row cannot know where its siblings' centres land — but it does
 * know each cell's own width, so the halves stitch into a single rule across
 * first-centre → last-centre however unevenly the subtrees are sized. An only
 * child hides both halves (2 × transparent = no bus at all) and is reached by
 * the parent's trunk alone.
 */
@memo
function OrgBandCell(node: OrgNode, index: int, count: int, depth: int, cellWidth: int, layout: OrgLayout): void {
    const theme = currentSlideTheme()
    const rule = theme.surfaceBorder
    // Odd widths lose a pixel on the right half; the two halves must still sum
    // to the cell's width or the bus walks off its neighbours.
    const leftWidth = cellWidth / 2
    const rightWidth = cellWidth - leftWidth
    Column({
        contentGap: 0,
        width: cellWidth,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        // A flow row centres its children in the cross axis by default, which
        // would sink the shorter cells below their siblings' cards and bend the
        // whole band out of line.
        verticalAlignment: VerticalAlignment.Top,
    }) {
        Row({
            contentGap: 0,
            width: cellWidth,
            height: 1,
        }) {
            Container({
                width: leftWidth,
                height: 1,
                backgroundColor: index > 0 ? rule : Color.Transparent,
            })
            Container({
                width: rightWidth,
                height: 1,
                backgroundColor: index < count - 1 ? rule : Color.Transparent,
            })
        }
        Container({ width: 1, height: layout.half, backgroundColor: rule })
        OrgSubtree(node, depth + 1, layout)
    }
}

/** A band of siblings: cells packed edge to edge (the clear space is each card's own gutter) and top-aligned, so every bus in the band lands on one y. */
@memo
function OrgBand(reports: Array<OrgNode>, depth: int, layout: OrgLayout): void {
    Row({
        contentGap: 0,
        contentVerticalAlignment: VerticalAlignment.Top,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        RepeatByArray(reports, (node: OrgNode, index: int): int => index,
            (node: OrgNode, index: int): void => {
                OrgBandCell(node, index, reports.length, depth,
                    orgSubtreeWidth(node, layout.cardWidth, layout.cardGap), layout)
            })
    }
}

/**
 * A node and everything under it: card, stub, band. The column is wrapped-width
 * and centred, so a card sits over the middle of its own reports however wide
 * the band below it grows.
 */
@memo
function OrgSubtree(node: OrgNode, depth: int, layout: OrgLayout): void {
    const theme = currentSlideTheme()
    const reports = node.children ?? NO_CHILDREN
    Column({
        contentGap: 0,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        // The gutter rides on the card as a margin, not on the cell: the cell
        // must stay edge-to-edge for its bus halves to meet its neighbours'.
        OrgCard(node, depth, layout)
        if (reports.length > 0) {
            // The trunk out of the line owner carries the brand hue; everything
            // below it is the hairline the cards' own borders use.
            Container({
                width: 1,
                height: layout.half,
                backgroundColor: depth == 0 ? theme.accent : theme.surfaceBorder,
            })
            OrgBand(reports, depth, layout)
        }
    }
}

/**
 * Total width one node's subtree occupies: its own card plus the clear gutter
 * either side, or the run of its reports — whichever is wider. The recursive
 * maximum is what packs subtrees of different sizes without overlap.
 *
 * Widths are computed here rather than left to stretched children: a stretched
 * child inside a hug-width column resolves against the slide rather than its
 * siblings, which collapses an entire band into its first cell. The components
 * therefore only ever place exact numbers.
 */
export function orgSubtreeWidth(node: OrgNode, cardWidth: int, cardGap: int): int {
    const own = cardWidth + cardGap * 2
    const reports = node.children ?? NO_CHILDREN
    if (reports.length == 0) return own
    let total = 0
    for (let i = 0; i < reports.length; i++) {
        total += orgSubtreeWidth(reports[i], cardWidth, cardGap)
    }
    return Math.max(total, own).toInt()
}

@memo
function OrgTree(root: OrgNode, layout: OrgLayout): void {
    Column({
        contentGap: 0,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        contentVerticalAlignment: VerticalAlignment.Center,
    }) {
        OrgSubtree(root, 0, layout)
    }
}

/**
 * A team tree as an org chart, fitted to the region its slide gives it (it
 * centres in the parent and takes the parent's full size). Author the tree as
 * [OrgNode] data — see [OrgChartSlide] for the full-slide scaffold.
 */
@memo
export function OrgChart(root: OrgNode, options?: OrgChartOptions): void {
    const layout = resolveOrgLayout(currentSlideTheme(), root, options)
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        // The whole tree reveals as one block rather than level by level: a
        // hidden [AnimatedVisibility] paints no content and reports no size, so
        // a per-level reveal would re-flow the tree on every advance — cards
        // measured at padding height, bands pulled up, the shape visibly
        // rebuilding itself. One wrapper keeps the tree's own layout fixed and
        // only the chart's entrance animates.
        if (layout.revealFrom > 0) {
            RevealFrom(layout.revealFrom, RevealDirection.Up) {
                OrgTree(root, layout)
            }
        } else {
            OrgTree(root, layout)
        }
    }
}

/** Full-slide org chart: themed background + optional header, then the tree fills the body. */
@memo
export function OrgChartSlide(
    title: string,
    root: OrgNode,
    kicker: string = "",
    subtitle: string = "",
    options?: OrgChartOptions,
): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            SlideHeader(title, kicker, subtitle)
            OrgChart(root, options)
        }
    }
}

/** Full-slide org chart on the dense corporate chrome (accent-bar title over a hairline rule). */
@memo
export function DenseOrgSlide(
    title: string,
    root: OrgNode,
    subtitle: string = "",
    section: string = "",
    slideNumber: string = "",
    options?: OrgChartOptions,
): void {
    DenseSlide(title, (): void => {
        OrgChart(root, options)
    }, subtitle, section, slideNumber)
}
