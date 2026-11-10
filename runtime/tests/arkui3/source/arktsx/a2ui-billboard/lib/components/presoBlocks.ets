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
import { rememberMutableState } from 'arkui.incremental.runtime'
import { Color, Container, SizePolicy, Text } from "arktsx.ui"
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
    parseContentText,
} from "arktsx.a2ui"
import {
    CountUp,
    currentSlideTheme,
    diagramTheme,
    DiagramFigure,
    DiagramSlide,
    formatStatValue,
    LegendRow,
    NodeTile,
    SlideCursor,
    ProvidePresoCursor,
    ProvidePresoSlideIndex,
    RichRuns,
    RichSegment,
    RichText,
    SlideFigure,
    SlideTheme,
    SpecCard,
    SpecLine,
    Table,
    TableSlide,
    TransformSlide,
} from "arktsx.preso"
import { DisplayTextRole, parseDisplayTextRole } from "./text"
import { resolveStringField } from "./dynamicValue"

// Preso's structure vocabulary as A2UI components: markup and run text, zebra
// tables, mermaid figures, count-up numbers, the before → tool → after
// transform, and the journey-diagram atoms (node tiles, corner legends) plus
// the captioned figure — the blocks of a board that shows structure rather
// than prose.
//
// Theme: every block below reads `currentSlideTheme()`, i.e. the theme
// BillboardSurfaceRoot installed — the billboard density profile at the derived
// role set. The panel-shaped blocks (Table, DiagramFigure,
// NodeTile, LegendRow, SlideFigure) drop into any content column; the slide
// scaffolds (TableSlide, DiagramSlide, TransformSlide) are full-bleed
// Stretched layouts painting the theme background, so they read best as a
// surface root's body rather than as a column sibling.
//
// Wire grammar: headline text (titles, kickers, captions, labels) arrives as
// [DynamicString] so a live surface re-words itself from updateDataModel
// pushes; structured data (headers, rows, sources, urls) stays static.
//
// Reveal: TableSlide fades its body rows in through preso's fragment cursor
// (RevealFrom reads the player cursor, and [requirePresoCursor] throws when no
// player provided one). A billboard surface renders outside any player, so the
// wrapper provides the fully-revealed cursor the preso tests use — every row
// shows at once instead of the render throwing (cf. presoDense.ets and
// presoSlides.ets, which provide the same scope for the dense family).
//
// not wrapped: the explicit color overrides these blocks accept
// (TransformSlide's `transformFill`/`transformBorder`) and [RichSegment]'s
// per-run `color`/`fontSize` — the theme owns the palette and the type scale,
// so a run carries emphasis ("accent") instead, and its size comes from the
// line's `role`; SlideFigure's `radius` (theme chrome).

/** Fragment count past every scaffold's last reveal — the value preso's own tests use. */
const FULLY_REVEALED_FRAGMENT: int = 99

// The diagram draws in a fixed-height band: as a stretched child of a content
// column it could collapse to 0 or push siblings off-screen (cf. chart.ets's
// CHART_HEIGHT). Use BillboardDiagramSlide, whose scaffold gives the figure the
// whole slide body, for a bigger diagram.
const DIAGRAM_HEIGHT: int = 400

/**
 * The fragment scopes preso's reveal blocks require: [TableSlide] wraps its
 * body rows in `RevealFrom`, which reads the player cursor ([requirePresoCursor]
 * throws when no player provided one) and the rendered slide index. A billboard
 * surface renders outside any player, so the wrapper provides the
 * fully-revealed cursor (as preso/test/data.test.ets does) — the whole table
 * shows at once, with no row hidden behind a cursor nobody advances.
 */
@memo
function ProvideRevealedSlide(@memo content: () => void): void {
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_FRAGMENT))
    ProvidePresoCursor(cursor) {
        ProvidePresoSlideIndex(0) {
            content()
        }
    }
}

function parseDynamicStringField(jsonElement: jsonx.JsonElement, key: string): DynamicString | undefined {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined) return undefined
    return DynamicParser.parseDynamicString(elem)
}

function parseStringField(jsonElement: jsonx.JsonElement, key: string, fallback: string): string {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonString) return fallback
    return elem.asString()
}

function parseIntField(jsonElement: jsonx.JsonElement, key: string, fallback: int): int {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonNumber) return fallback
    return elem.tryAsLong()?.toInt() ?? fallback
}

function parseDoubleField(jsonElement: jsonx.JsonElement, key: string, fallback: double): double {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonNumber) return fallback
    return elem.asDouble()
}

function parseBooleanField(jsonElement: jsonx.JsonElement, key: string, fallback: boolean): boolean {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined) return fallback
    if (elem.jsonType === jsonx.JsonType.JsonTrue) return true
    if (elem.jsonType === jsonx.JsonType.JsonFalse) return false
    return fallback
}

function parseStringListField(jsonElement: jsonx.JsonElement, key: string, out: string[]): void {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return
    const arr = elem.asArray()
    for (let i = 0; i < arr.length; i++) {
        if (arr[i].jsonType === jsonx.JsonType.JsonString) out.push(arr[i].asString())
    }
}

/** A table's `rows`: an array of string rows, kept as sent — a short row is the table's business. */
function parseStringRowsField(jsonElement: jsonx.JsonElement, key: string, out: string[][]): void {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return
    const arr = elem.asArray()
    for (let i = 0; i < arr.length; i++) {
        const rowElem = arr[i]
        if (rowElem.jsonType !== jsonx.JsonType.JsonArray) continue
        const row: string[] = []
        const cells = rowElem.asArray()
        for (let j = 0; j < cells.length; j++) {
            if (cells[j].jsonType === jsonx.JsonType.JsonString) row.push(cells[j].asString())
        }
        out.push(row)
    }
}

function parseIntListField(jsonElement: jsonx.JsonElement, key: string, out: int[]): void {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return
    const arr = elem.asArray()
    for (let i = 0; i < arr.length; i++) {
        if (arr[i].jsonType === jsonx.JsonType.JsonNumber) out.push(arr[i].tryAsLong()?.toInt() ?? 0)
    }
}

/**
 * [RichSegment] carries a color, not an emphasis name: the theme owns the
 * palette, so the run grammar has exactly one emphasis kind — "accent" draws
 * the run in the theme accent color. Any other name degrades to the plain base
 * color (LLM-generated data must not kill the surface).
 */
function runIsAccent(emphasis: string): boolean {
    return emphasis === "accent"
}

/** Line height of the runs at `role` — preso's type scale under the billboard theme. */
function roleSize(theme: SlideTheme, role: DisplayTextRole): int {
    if (role == DisplayTextRole.Display) return theme.displaySize
    if (role == DisplayTextRole.Title) return theme.titleSize
    if (role == DisplayTextRole.Subtitle) return theme.subtitleSize
    if (role == DisplayTextRole.Caption) return theme.captionSize
    return theme.bodySize
}

/** Base color of the runs at `role` — body reads primary, subtitle secondary, caption muted. */
function roleColor(theme: SlideTheme, role: DisplayTextRole): Color {
    if (role == DisplayTextRole.Subtitle) return theme.textSecondary
    if (role == DisplayTextRole.Caption) return theme.textMuted
    return theme.textPrimary
}

/** One line of light markup (preso [RichText]): **bold**, *italic*, `code`, __underline__. */
export class BillboardRichTextOptions extends ComponentCommonOptions {
    /** The markup line; the preso parser emits one styled run per marked span. */
    content?: DynamicString
    /** Type role of the line: display, title, subtitle, body (default), or caption. */
    role: string = "body"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardRichTextOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardRichTextOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.content = parseContentText(jsonElement)
        options.role = parseStringField(jsonElement, "role", "body")
        return options
    }
}

@memo
export function BillboardRichText(options: BillboardRichTextOptions): void {
    const content = resolveStringField(options.content)
    const role = parseDisplayTextRole(options.role)
    const theme = currentSlideTheme()
    RichText(content, roleSize(theme, role), roleColor(theme, role), theme.fontFamily)
}

/** One run of a [BillboardRichRuns] line in the wire schema — preso's [RichSegment]. */
export class RichRunSpec {
    text: string = ""
    bold: boolean = false
    italic: boolean = false
    code: boolean = false
    underline: boolean = false
    /** "accent" draws the run in the theme accent color; "normal" is the default. */
    emphasis: string = "normal"
}

function parseRichRunSpec(elem: jsonx.JsonElement): RichRunSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new RichRunSpec()
    spec.text = parseStringField(elem, "text", "")
    spec.bold = parseBooleanField(elem, "bold", false)
    spec.italic = parseBooleanField(elem, "italic", false)
    spec.code = parseBooleanField(elem, "code", false)
    spec.underline = parseBooleanField(elem, "underline", false)
    spec.emphasis = parseStringField(elem, "emphasis", "normal")
    return spec
}

/** One line of pre-built runs (the API path: italic/bold/underline/code per run). */
export class BillboardRichRunsOptions extends ComponentCommonOptions {
    runs: RichRunSpec[] = []
    /** Type role of the line: display, title, subtitle, body (default), or caption. */
    role: string = "body"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardRichRunsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardRichRunsOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const runsElem = jsonElement.tryGetElement("runs")
        if (runsElem !== undefined && runsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = runsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseRichRunSpec(arr[i])
                if (spec !== undefined) options.runs.push(spec)
            }
        }
        options.role = parseStringField(jsonElement, "role", "body")
        return options
    }
}

@memo
export function BillboardRichRuns(options: BillboardRichRunsOptions): void {
    if (options.runs.length === 0) return
    const role = parseDisplayTextRole(options.role)
    const theme = currentSlideTheme()
    const segments: RichSegment[] = []
    for (let i = 0; i < options.runs.length; i++) {
        const spec: RichRunSpec = options.runs[i]
        const segment: RichSegment = {
            text: spec.text,
            bold: spec.bold,
            italic: spec.italic,
            code: spec.code,
            underline: spec.underline,
        }
        // An accented run rides the theme accent; `code` runs keep preso's
        // own accentAlt default (RichSegmentText).
        if (runIsAccent(spec.emphasis)) segment.color = theme.accent
        segments.push(segment)
    }
    RichRuns(segments, roleSize(theme, role), roleColor(theme, role), theme.fontFamily)
}

/** A zebra-striped table panel: header row over body rows, whole-row accent tints. */
export class BillboardTableOptions extends ComponentCommonOptions {
    header: string[] = []
    rows: string[][] = []
    /** Body row indices drawn with a whole-row accent tint (0 = first body row). */
    highlightRows: int[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTableOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTableOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        parseStringListField(jsonElement, "header", options.header)
        parseStringRowsField(jsonElement, "rows", options.rows)
        parseIntListField(jsonElement, "highlightRows", options.highlightRows)
        return options
    }
}

@memo
export function BillboardTable(options: BillboardTableOptions): void {
    // Nothing to draw: an empty table would still paint its card.
    if (options.header.length === 0 && options.rows.length === 0) return
    const highlight: int[] | undefined = options.highlightRows.length > 0 ? options.highlightRows : undefined
    Table(options.header, options.rows, highlight)
}

/** Full-slide table: themed background + header, then the zebra table body. */
export class BillboardTableSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    header: string[] = []
    rows: string[][] = []
    kicker?: DynamicString
    subtitle?: DynamicString
    /** Reveal offset for the body rows; inert under the billboard's fully-revealed cursor, but kept for parity with preso's signature. */
    startAt: int = 0
    /** Body row indices drawn with a whole-row accent tint (0 = first body row). */
    highlightRows: int[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTableSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTableSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        parseStringListField(jsonElement, "header", options.header)
        parseStringRowsField(jsonElement, "rows", options.rows)
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.startAt = parseIntField(jsonElement, "startAt", 0)
        parseIntListField(jsonElement, "highlightRows", options.highlightRows)
        return options
    }
}

@memo
export function BillboardTableSlide(options: BillboardTableSlideOptions): void {
    if (options.header.length === 0 && options.rows.length === 0) return
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const subtitle = resolveStringField(options.subtitle)
    const highlight: int[] | undefined = options.highlightRows.length > 0 ? options.highlightRows : undefined
    ProvideRevealedSlide(@memo () => {
        TableSlide(title, options.header, options.rows, kicker, subtitle, options.startAt, highlight)
    })
}

/** A Mermaid figure scaled to fit its band — preso [DiagramFigure]. */
export class BillboardDiagramFigureOptions extends ComponentCommonOptions {
    /** Mermaid source; arktsx.diagram parses it (flowchart, sequence, state, gantt, pie, er, class). */
    source: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDiagramFigureOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDiagramFigureOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.source = parseStringField(jsonElement, "source", "")
        return options
    }
}

@memo
export function BillboardDiagramFigure(options: BillboardDiagramFigureOptions): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: DIAGRAM_HEIGHT,
    }) {
        // The figure defaults to the diagram module's lavender theme, which
        // does not read on the billboard ground: project the active slide
        // theme onto it (the same projection preso's Diagram applies).
        DiagramFigure(options.source, diagramTheme(theme))
    }
}

/** Full-slide diagram: themed background + header, then the figure fills the rest. */
export class BillboardDiagramSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    /** Mermaid source; arktsx.diagram parses it. */
    source: string = ""
    kicker?: DynamicString
    subtitle?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDiagramSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDiagramSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.source = parseStringField(jsonElement, "source", "")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        return options
    }
}

@memo
export function BillboardDiagramSlide(options: BillboardDiagramSlideOptions): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const subtitle = resolveStringField(options.subtitle)
    DiagramSlide(title, options.source, kicker, subtitle)
}

/** A number that counts from 0 to `target` when the surface mounts. */
export class BillboardCountUpOptions extends ComponentCommonOptions {
    target: double = 0.0
    /** Fractional digits shown. */
    decimals: int = 0
    /** Suffix after the number, e.g. "%" or "x". */
    suffix: string = ""
    /** Type role of the number: display (default), title, subtitle, body, or caption. */
    role: string = "display"
    /** false renders the settled value instead of counting up. */
    animate: boolean = true
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCountUpOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCountUpOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.target = parseDoubleField(jsonElement, "target", 0.0)
        options.decimals = parseIntField(jsonElement, "decimals", 0)
        options.suffix = parseStringField(jsonElement, "suffix", "")
        options.role = parseStringField(jsonElement, "role", "display")
        options.animate = parseBooleanField(jsonElement, "animate", true)
        return options
    }
}

@memo
export function BillboardCountUp(options: BillboardCountUpOptions): void {
    const role = parseDisplayTextRole(options.role)
    const theme = currentSlideTheme()
    const valueSize = roleSize(theme, role)
    if (options.animate) {
        // `revealed` is true from the first frame: the transition counts up
        // once on mount and settles inside the exporters' capture window.
        CountUp(options.target, options.decimals, options.suffix, true, valueSize, theme.accent)
    } else {
        Text(formatStatValue(options.target, options.decimals, options.suffix), {
            fontSize: valueSize,
            color: theme.accent,
            fontFamily: theme.fontFamily,
        })
    }
}

/** One `label: value` line of a spec card (preso's [SpecLine]). */
export class SpecLineSpec {
    label: string = ""
    value: string = ""
}

function parseSpecLineSpec(elem: jsonx.JsonElement): SpecLineSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new SpecLineSpec()
    spec.label = parseStringField(elem, "label", "")
    spec.value = parseStringField(elem, "value", "")
    return spec
}

/**
 * A card of stacked spec lines under a bold title (preso's [SpecCard]) — one
 * endpoint of a before → tool → after transform.
 */
export class SpecCardSpec {
    title: string = ""
    specs: SpecLineSpec[] = []
    /** Optional closing line at caption size; 【…】 runs render in the accent color. */
    note: string = ""
}

function parseSpecCardSpec(elem: jsonx.JsonElement): SpecCardSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new SpecCardSpec()
    spec.title = parseStringField(elem, "title", "")
    const specsElem = elem.tryGetElement("specs")
    if (specsElem !== undefined && specsElem.jsonType === jsonx.JsonType.JsonArray) {
        const arr = specsElem.asArray()
        for (let i = 0; i < arr.length; i++) {
            const line = parseSpecLineSpec(arr[i])
            if (line !== undefined) spec.specs.push(line)
        }
    }
    spec.note = parseStringField(elem, "note", "")
    return spec
}

/** A card field, under its preso name or the `…Card` spelling — both are natural in wire JSON. */
function parseSpecCardField(jsonElement: jsonx.JsonElement, key: string, altKey: string): SpecCardSpec | undefined {
    const elem = jsonElement.tryGetElement(key)
    if (elem !== undefined) return parseSpecCardSpec(elem)
    const altElem = jsonElement.tryGetElement(altKey)
    if (altElem !== undefined) return parseSpecCardSpec(altElem)
    return undefined
}

/** Wire spec → preso [SpecCard]; a missing card renders empty (the three-card shape is fixed). */
function specCard(spec: SpecCardSpec | undefined): SpecCard {
    const lines: SpecLine[] = []
    if (spec !== undefined) {
        const specs = spec.specs
        for (let i = 0; i < specs.length; i++) {
            const line: SpecLineSpec = specs[i]
            lines.push({ label: line.label, value: line.value })
        }
        return { title: spec.title, specs: lines, note: spec.note }
    }
    return { title: "", specs: lines, note: "" }
}

/**
 * The before → tool → after slide (preso [TransformSlide]): two spec cards
 * flanking a wider tool card, joined by accent arrows, e.g.
 * "APP Android/iOS → AI Migration Tool → APP HarmonyOS".
 */
export class BillboardTransformSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    /** Before state, e.g. "APP Android/iOS". */
    fromCard?: SpecCardSpec
    /** The tool/step between the states, e.g. "AI Migration Tool". */
    transformCard?: SpecCardSpec
    /** After state, e.g. "APP HarmonyOS". */
    toCard?: SpecCardSpec
    subtitle?: DynamicString
    /** Right-edge section label of the title bar. */
    section?: DynamicString
    /** Muted footnote under the diagram, e.g. the tool's tagline. */
    caption?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTransformSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTransformSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.fromCard = parseSpecCardField(jsonElement, "from", "fromCard")
        options.transformCard = parseSpecCardField(jsonElement, "transform", "transformCard")
        options.toCard = parseSpecCardField(jsonElement, "to", "toCard")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.section = parseDynamicStringField(jsonElement, "section")
        options.caption = parseDynamicStringField(jsonElement, "caption")
        return options
    }
}

@memo
export function BillboardTransformSlide(options: BillboardTransformSlideOptions): void {
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const section = resolveStringField(options.section)
    const caption = resolveStringField(options.caption)
    const fromState: SpecCard = specCard(options.fromCard)
    const transformState: SpecCard = specCard(options.transformCard)
    const toState: SpecCard = specCard(options.toCard)
    // transformFill/transformBorder stay undefined: the theme owns the
    // palette, so the tool card reads as the themed surface (cf. presoDense's
    // fills). None of the color overrides this slide accepts is wrapped.
    TransformSlide(title, fromState, transformState, toState, subtitle, section, caption)
}

/** A hairline node tile — an input/output station of a journey diagram (preso [NodeTile]). */
export class BillboardNodeTileOptions extends ComponentCommonOptions {
    label?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardNodeTileOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardNodeTileOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.label = parseDynamicStringField(jsonElement, "label")
        return options
    }
}

@memo
export function BillboardNodeTile(options: BillboardNodeTileOptions): void {
    const label = resolveStringField(options.label)
    // Stretched width: the tile spans its column, so pair it with one.
    NodeTile(label)
}

/** A muted corner legend — `Tool · Skill · Agent` under a diagram (preso [LegendRow]). */
export class BillboardLegendRowOptions extends ComponentCommonOptions {
    labels: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardLegendRowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardLegendRowOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        parseStringListField(jsonElement, "labels", options.labels)
        return options
    }
}

@memo
export function BillboardLegendRow(options: BillboardLegendRowOptions): void {
    if (options.labels.length === 0) return
    LegendRow(options.labels)
}

/** A framed image with a muted caption underneath (preso [SlideFigure]). */
export class BillboardSlideFigureOptions extends ComponentCommonOptions {
    /** Raster asset url. */
    url: string = ""
    caption?: DynamicString
    /** Image box in dp; 0 in either dimension means "fill the parent" — put it in a stretched cell (SplitLayout, SplitSlide). */
    width: int = 0
    height: int = 0
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSlideFigureOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSlideFigureOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.url = parseStringField(jsonElement, "url", "")
        options.caption = parseDynamicStringField(jsonElement, "caption")
        options.width = parseIntField(jsonElement, "width", 0)
        options.height = parseIntField(jsonElement, "height", 0)
        return options
    }
}

@memo
export function BillboardSlideFigure(options: BillboardSlideFigureOptions): void {
    const caption = resolveStringField(options.caption)
    // `radius` stays undefined: the framed corner is the theme's chrome.
    SlideFigure(options.url, caption, options.width, options.height)
}
