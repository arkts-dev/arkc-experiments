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
import { memoBind, rememberMutableState } from 'arkui.incremental.runtime'
import { Color } from "arktsx.ui"
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
    renderChild,
} from "arktsx.a2ui"
import {
    CodeColumns,
    CodeWithNotes,
    currentSlideTheme,
    DenseArticle,
    DenseBody,
    DenseColumns,
    DenseFigure,
    DenseFlow,
    DenseNote,
    DenseSection,
    DenseTable,
    DenseText,
    DenseTitleBar,
    Grid,
    GridCell,
    MatrixSlide,
    SlideCursor,
    ProvidePresoCursor,
    ProvidePresoSlideIndex,
    Quadrant,
    ReportSlide,
    SlideTheme,
    StatChip,
    TextGrid,
    TextGridCell,
    TextRun,
    withDenseSlideTheme,
} from "arktsx.preso"
import { DisplayTextRole, parseDisplayTextRole } from "./text"
import { resolveStringField } from "./dynamicValue"

// Preso's dense (Chinese-corporate) vocabulary as A2UI components: the
// multi-block scaffolds and newspaper-band primitives of preso's dense.ets —
// many blocks per surface, hairline grids/tables/matrices, 【…】 accent runs.
// Where BillboardPanel and BillboardDisplayText give a board one idea, these
// give it a whole report page.
//
// Theme: every block below reads `currentSlideTheme()` and is written against
// preso's DENSE type scale — small type, tight gaps. Each wrapper re-projects
// the ambient theme at that scale with `withDenseSlideTheme`, which moves the
// type and the spacing and nothing else.
//
// It used to install `DENSE_HUAWEI_THEME` outright, and that theme is a palette
// as well as a scale: a dense block dropped onto a dark board came out flat
// white, hairlines and all, because the density change brought the corporate
// light palette with it. Density belongs to the layout; the colours belong to
// the surface the block was placed on.
//
// Reveal: DenseTable fades its body rows in through preso's fragment cursor
// (RevealFrom), and a billboard surface renders outside any player — its
// wrapper provides the fully-revealed cursor the preso tests use, so every row
// shows instead of the render throwing on a missing cursor scope.
//
// not wrapped: the explicit color overrides these blocks accept (ReportSlide's
// `canvas` tint, DenseTable's headerFill/cellFill, DenseFlow's iconColor) — the
// dense family owns its palette, and server-supplied colors fight it;
// TextGridCell's iconLayers (arktsx.ui multicolor icons) — the wire grammar
// stays UTF-8-safe SVG path strings.

/** Parse the cursor preso's reveal components need; a billboard always shows the whole slide. */
const FULLY_REVEALED_FRAGMENT: int = 99

/**
 * The fragment scopes preso's reveal blocks require: [DenseTable] wraps every
 * body row in `RevealFrom`, which reads the player cursor ([requirePresoCursor]
 * throws when no player provided one) and the rendered slide index. A billboard
 * surface renders outside any player, so the wrapper provides the
 * fully-revealed cursor (as preso/test/corporate.test.ets does) — the whole
 * table shows at once, with no row hidden behind a cursor nobody advances.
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

function parseIntField(jsonElement: jsonx.JsonElement, key: string, fallback: int): int {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonNumber) return fallback
    return elem.tryAsLong()?.toInt() ?? fallback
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

/** Per-column widths of a dense table, in dp (0 = equal share). */
function parseIntListField(jsonElement: jsonx.JsonElement, key: string, out: int[]): void {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return
    const arr = elem.asArray()
    for (let i = 0; i < arr.length; i++) {
        if (arr[i].jsonType === jsonx.JsonType.JsonNumber) out.push(arr[i].tryAsLong()?.toInt() ?? 0)
    }
}

/**
 * Preso's [TextRun] carries a boolean, not a weight scale: an accented run is
 * drawn in the theme accent color AND bold. Dense decks emphasize by color, so
 * "accent" is the only emphasis kind this grammar has; any other name degrades
 * to the plain base color (LLM-generated data must not kill the surface).
 */
function runIsAccent(emphasis: string): boolean {
    return emphasis === "accent"
}

/** A dense run's line height from the ambient slide theme's type scale. */
function denseRunSize(theme: SlideTheme, role: DisplayTextRole): int {
    if (role == DisplayTextRole.Display) return theme.displaySize
    if (role == DisplayTextRole.Title) return theme.titleSize
    if (role == DisplayTextRole.Subtitle) return theme.subtitleSize
    if (role == DisplayTextRole.Caption) return theme.captionSize
    return theme.bodySize
}

/** Base color of the runs at `role` — body reads primary, subtitle secondary, caption muted. */
function denseRunColor(theme: SlideTheme, role: DisplayTextRole): Color {
    if (role == DisplayTextRole.Subtitle) return theme.textSecondary
    if (role == DisplayTextRole.Caption) return theme.textMuted
    return theme.textPrimary
}

/** One run of a [BillboardDenseText] line in the wire schema. */
export class DenseRunSpec {
    text: string = ""
    /** "accent" draws the run in the theme accent color (bold); "normal" is the default. */
    emphasis: string = "normal"
}

function parseDenseRunSpec(elem: jsonx.JsonElement): DenseRunSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new DenseRunSpec()
    const textElem = elem.tryGetElement("text")
    if (textElem !== undefined && textElem.jsonType === jsonx.JsonType.JsonString) spec.text = textElem.asString()
    const emphasisElem = elem.tryGetElement("emphasis")
    if (emphasisElem !== undefined && emphasisElem.jsonType === jsonx.JsonType.JsonString) spec.emphasis = emphasisElem.asString()
    return spec
}

export class BillboardDenseTextOptions extends ComponentCommonOptions {
    runs: DenseRunSpec[] = []
    /** Type role of the line: display, title, subtitle, body (default), or caption. */
    role: string = "body"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseTextOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseTextOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const runsElem = jsonElement.tryGetElement("runs")
        if (runsElem !== undefined && runsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = runsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseDenseRunSpec(arr[i])
                if (spec !== undefined) options.runs.push(spec)
            }
        }
        const roleElem = jsonElement.tryGetElement("role")
        if (roleElem !== undefined && roleElem.jsonType === jsonx.JsonType.JsonString) options.role = roleElem.asString()
        return options
    }
}

/** One line of mixed-emphasis runs — preso [DenseText]. Theme: dense — face and accent color. */
@memo
export function BillboardDenseText(options: BillboardDenseTextOptions): void {
    const runs: TextRun[] = []
    for (let i = 0; i < options.runs.length; i++) {
        const spec: DenseRunSpec = options.runs[i]
        runs.push({ text: spec.text, accent: runIsAccent(spec.emphasis) })
    }
    const role = parseDisplayTextRole(options.role)
    withDenseSlideTheme() {
        const theme = currentSlideTheme()
        DenseText(runs, denseRunSize(theme, role), denseRunColor(theme, role))
    }
}

export class BillboardDenseTitleBarOptions extends ComponentCommonOptions {
    title?: DynamicString
    subtitle?: DynamicString
    section?: DynamicString
    slideNumber?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseTitleBarOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseTitleBarOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.section = parseDynamicStringField(jsonElement, "section")
        options.slideNumber = parseDynamicStringField(jsonElement, "number")
        return options
    }
}

/** The dense slide banner: accent bar, title (+ subtitle) left, section/number right — preso [DenseTitleBar]. Theme: dense — bar, rule and face. */
@memo
export function BillboardDenseTitleBar(options: BillboardDenseTitleBarOptions): void {
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const section = resolveStringField(options.section)
    const slideNumber = resolveStringField(options.slideNumber)
    withDenseSlideTheme() {
        DenseTitleBar(title, subtitle, section, slideNumber)
    }
}

export class BillboardDenseSectionOptions extends ComponentCommonOptions {
    label?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseSectionOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseSectionOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.label = parseDynamicStringField(jsonElement, "label")
        return options
    }
}

/** An accent tag over a hairline, then the section body — preso [DenseSection]. Theme: dense — tag color and the rule. */
@memo
export function BillboardDenseSection(options: BillboardDenseSectionOptions, @memo content?: () => void): void {
    const label = resolveStringField(options.label)
    withDenseSlideTheme() {
        DenseSection(label, content ?? @memo () => {})
    }
}

export class BillboardDenseFlowOptions extends ComponentCommonOptions {
    steps: string[] = []
    /** Optional SVG path per step (preso's SvgIcons); an empty entry renders the bare step box. */
    icons: string[] = []
    /** Tight padding and gaps — for a flow pinned inside a dense band rather than a slide. */
    compact: boolean = false
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseFlowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseFlowOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        parseStringListField(jsonElement, "steps", options.steps)
        parseStringListField(jsonElement, "icons", options.icons)
        options.compact = parseBooleanField(jsonElement, "compact", false)
        return options
    }
}

/** A row of step boxes joined by arrows — preso [DenseFlow]. Theme: dense — box fill, border and radius. */
@memo
export function BillboardDenseFlow(options: BillboardDenseFlowOptions): void {
    if (options.steps.length === 0) return
    const icons: string[] | undefined = options.icons.length > 0 ? options.icons : undefined
    withDenseSlideTheme() {
        // iconColor stays undefined: the flow icons ride the dense accent.
        DenseFlow(options.steps, icons, undefined, options.compact)
    }
}

export class BillboardDenseBodyOptions extends ComponentCommonOptions {
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseBodyOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseBodyOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        return options
    }
}

/** The dense slide body column: band gap plus the footer clearance dense decks need — preso [DenseBody]. Theme: dense — gap and padding. */
@memo
export function BillboardDenseBody(options: BillboardDenseBodyOptions, @memo content?: () => void): void {
    withDenseSlideTheme() {
        DenseBody(content ?? @memo () => {})
    }
}

export class BillboardDenseNoteOptions extends ComponentCommonOptions {
    headline?: DynamicString
    lines: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseNoteOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseNoteOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.headline = parseDynamicStringField(jsonElement, "headline")
        parseStringListField(jsonElement, "lines", options.lines)
        return options
    }
}

/** A bordered prose card: accent headline over 【…】 body lines — preso [DenseNote]. Theme: dense — surface, border and radius. */
@memo
export function BillboardDenseNote(options: BillboardDenseNoteOptions): void {
    const headline = resolveStringField(options.headline)
    withDenseSlideTheme() {
        DenseNote(headline, options.lines)
    }
}

export class BillboardDenseArticleOptions extends ComponentCommonOptions {
    label?: DynamicString
    lines: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseArticleOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseArticleOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.label = parseDynamicStringField(jsonElement, "label")
        parseStringListField(jsonElement, "lines", options.lines)
        return options
    }
}

/** A section label over a short stack of 【…】 body lines — preso [DenseArticle]. Theme: dense — label accent and rule. */
@memo
export function BillboardDenseArticle(options: BillboardDenseArticleOptions): void {
    const label = resolveStringField(options.label)
    withDenseSlideTheme() {
        DenseArticle(label, options.lines)
    }
}

export class BillboardDenseColumnsOptions extends ComponentCommonOptions {
    /** Child component id rendered as the right column; empty leaves it blank. */
    right: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseColumnsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseColumnsOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const rightElem = jsonElement.tryGetElement("right")
        if (rightElem !== undefined && rightElem.jsonType === jsonx.JsonType.JsonString) options.right = rightElem.asString()
        return options
    }
}

/**
 * Two top-aligned columns at their intrinsic height — preso [DenseColumns].
 * The A2UI `content` closure is the left column; `right` names a child for the
 * right one (where a single closure would have to interleave both). Theme:
 * dense — column gap.
 */
@memo
export function BillboardDenseColumns(options: BillboardDenseColumnsOptions, @memo content?: () => void): void {
    withDenseSlideTheme() {
        DenseColumns(content ?? @memo () => {}, memoBind(renderChild, options.right))
    }
}

export class BillboardDenseFigureOptions extends ComponentCommonOptions {
    caption?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseFigureOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseFigureOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.caption = parseDynamicStringField(jsonElement, "caption")
        return options
    }
}

/** An accent caption over a hairline, then a child that fills the remaining height — preso [DenseFigure]. Theme: dense — caption accent and rule. */
@memo
export function BillboardDenseFigure(options: BillboardDenseFigureOptions, @memo content?: () => void): void {
    const caption = resolveStringField(options.caption)
    withDenseSlideTheme() {
        DenseFigure(caption, content ?? @memo () => {})
    }
}

export class BillboardDenseTableOptions extends ComponentCommonOptions {
    title?: DynamicString
    subtitle?: DynamicString
    section?: DynamicString
    headers: string[] = []
    rows: string[][] = []
    /** Cell type size; 0 (default) uses the theme's caption size. */
    cellSize: int = 0
    /** Per-column widths in dp (0 = equal share); the last column stretches. */
    columnWidths: int[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardDenseTableOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardDenseTableOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.section = parseDynamicStringField(jsonElement, "section")
        parseStringListField(jsonElement, "headers", options.headers)
        parseStringRowsField(jsonElement, "rows", options.rows)
        options.cellSize = parseIntField(jsonElement, "cellSize", 0)
        parseIntListField(jsonElement, "columnWidths", options.columnWidths)
        return options
    }
}

/**
 * A full dense table slide: title bar over a contrast header row, hairline
 * gridlines and alternating row tint — preso [DenseTable]. Its body rows fade
 * in one at a time through the reveal cursor (see [ProvideRevealedSlide]).
 * Theme: dense — fills, gridlines and type scale.
 */
@memo
export function BillboardDenseTable(options: BillboardDenseTableOptions): void {
    if (options.headers.length === 0) return
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const section = resolveStringField(options.section)
    withDenseSlideTheme() {
        ProvideRevealedSlide(@memo () => {
            // headerFill / cellFill stay undefined: the dense theme owns both fills.
            DenseTable(title, options.headers, options.rows, subtitle, section, options.cellSize, undefined, undefined, options.columnWidths)
        })
    }
}

/** One cell of a [BillboardGrid] in the wire schema. */
export class DenseGridCellSpec {
    title: string = ""
    /** SVG path drawn before the title (preso's SvgIcons); empty renders no icon. */
    icon: string = ""
    /** Child component id rendered as the cell body; empty renders an empty cell. */
    child: string = ""
}

function parseDenseGridCellSpec(elem: jsonx.JsonElement): DenseGridCellSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new DenseGridCellSpec()
    const titleElem = elem.tryGetElement("title")
    if (titleElem !== undefined && titleElem.jsonType === jsonx.JsonType.JsonString) spec.title = titleElem.asString()
    const iconElem = elem.tryGetElement("icon")
    if (iconElem !== undefined && iconElem.jsonType === jsonx.JsonType.JsonString) spec.icon = iconElem.asString()
    const childElem = elem.tryGetElement("child")
    if (childElem !== undefined && childElem.jsonType === jsonx.JsonType.JsonString) spec.child = childElem.asString()
    return spec
}

export class BillboardGridOptions extends ComponentCommonOptions {
    cells: DenseGridCellSpec[] = []
    /** Column count, 1..12; preso falls back to 3 outside that range. */
    columns: int = 3
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardGridOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardGridOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const cellsElem = jsonElement.tryGetElement("cells")
        if (cellsElem !== undefined && cellsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = cellsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseDenseGridCellSpec(arr[i])
                if (spec !== undefined) options.cells.push(spec)
            }
        }
        options.columns = parseIntField(jsonElement, "columns", 3)
        return options
    }
}

/**
 * A fixed N-column grid of hairline-bordered cells, each a title plus a child
 * subtree — preso [Grid], the dense counterpart of BillboardPanelRow. Theme:
 * dense — cell surface, border and radius.
 */
@memo
export function BillboardGrid(options: BillboardGridOptions): void {
    if (options.cells.length === 0) return
    const cells: GridCell[] = []
    for (let i = 0; i < options.cells.length; i++) {
        const spec: DenseGridCellSpec = options.cells[i]
        // An empty child id resolves to no component, i.e. an empty cell body.
        cells.push({ title: spec.title, icon: spec.icon, content: memoBind(renderChild, spec.child) })
    }
    withDenseSlideTheme() {
        Grid(cells, options.columns)
    }
}

/** One text cell of a [BillboardTextGrid] in the wire schema. */
export class DenseTextCellSpec {
    title: string = ""
    /** Body lines at caption size; 【…】 runs render in the accent color. */
    items: string[] = []
    /** SVG path drawn before the title; empty renders no icon. */
    icon: string = ""
}

function parseDenseTextCellSpec(elem: jsonx.JsonElement): DenseTextCellSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new DenseTextCellSpec()
    const titleElem = elem.tryGetElement("title")
    if (titleElem !== undefined && titleElem.jsonType === jsonx.JsonType.JsonString) spec.title = titleElem.asString()
    const iconElem = elem.tryGetElement("icon")
    if (iconElem !== undefined && iconElem.jsonType === jsonx.JsonType.JsonString) spec.icon = iconElem.asString()
    parseStringListField(elem, "items", spec.items)
    return spec
}

export class BillboardTextGridOptions extends ComponentCommonOptions {
    cells: DenseTextCellSpec[] = []
    /** Column count, 1..12; preso falls back to 3 outside that range. */
    columns: int = 3
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardTextGridOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardTextGridOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const cellsElem = jsonElement.tryGetElement("cells")
        if (cellsElem !== undefined && cellsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = cellsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseDenseTextCellSpec(arr[i])
                if (spec !== undefined) options.cells.push(spec)
            }
        }
        options.columns = parseIntField(jsonElement, "columns", 3)
        return options
    }
}

/** The data-driven nine-grid (九宫格): title + 【…】 item lines per cell — preso [TextGrid]. Theme: dense — cell chrome and item colors. */
@memo
export function BillboardTextGrid(options: BillboardTextGridOptions): void {
    if (options.cells.length === 0) return
    const cells: TextGridCell[] = []
    for (let i = 0; i < options.cells.length; i++) {
        const spec: DenseTextCellSpec = options.cells[i]
        cells.push({ title: spec.title, items: spec.items, icon: spec.icon })
    }
    withDenseSlideTheme() {
        TextGrid(cells, options.columns)
    }
}

/** One quadrant of a [BillboardMatrixSlide] in the wire schema. */
export class DenseQuadrantSpec {
    /** Corner label, e.g. "优势 S" / "机会 O". */
    label: string = ""
    title: string = ""
    body: string = ""
    /** SVG path drawn before the corner label; empty renders no icon. */
    icon: string = ""
}

function parseDenseQuadrantSpec(elem: jsonx.JsonElement): DenseQuadrantSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new DenseQuadrantSpec()
    const labelElem = elem.tryGetElement("label")
    if (labelElem !== undefined && labelElem.jsonType === jsonx.JsonType.JsonString) spec.label = labelElem.asString()
    const titleElem = elem.tryGetElement("title")
    if (titleElem !== undefined && titleElem.jsonType === jsonx.JsonType.JsonString) spec.title = titleElem.asString()
    const bodyElem = elem.tryGetElement("body")
    if (bodyElem !== undefined && bodyElem.jsonType === jsonx.JsonType.JsonString) spec.body = bodyElem.asString()
    const iconElem = elem.tryGetElement("icon")
    if (iconElem !== undefined && iconElem.jsonType === jsonx.JsonType.JsonString) spec.icon = iconElem.asString()
    return spec
}

export class BillboardMatrixSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    subtitle?: DynamicString
    section?: DynamicString
    /** Up to four quadrants; missing ones render as empty cells. */
    quadrants: DenseQuadrantSpec[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardMatrixSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardMatrixSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.section = parseDynamicStringField(jsonElement, "section")
        const quadrantsElem = jsonElement.tryGetElement("quadrants")
        if (quadrantsElem !== undefined && quadrantsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = quadrantsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseDenseQuadrantSpec(arr[i])
                if (spec !== undefined) options.quadrants.push(spec)
            }
        }
        return options
    }
}

/**
 * A 2x2 quadrant matrix (四象限) on a full dense slide: title bar over four
 * hairline cells — preso [MatrixSlide]. Theme: dense, and full-bleed — the
 * scaffold paints the dense background, so the wrapper fills its parent.
 */
@memo
export function BillboardMatrixSlide(options: BillboardMatrixSlideOptions): void {
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const section = resolveStringField(options.section)
    const order: Quadrant[] = []
    for (let i = 0; i < options.quadrants.length; i++) {
        const spec: DenseQuadrantSpec = options.quadrants[i]
        order.push({ label: spec.label, title: spec.title, body: spec.body, icon: spec.icon })
    }
    withDenseSlideTheme() {
        MatrixSlide(title, order, subtitle, section)
    }
}

export class BillboardStatChipOptions extends ComponentCommonOptions {
    label?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardStatChipOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardStatChipOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.label = parseDynamicStringField(jsonElement, "label")
        return options
    }
}

/** A small solid-accent chip for short callouts ("~10x efficiency") — preso [StatChip]. Theme: dense — accent fill and on-accent text. */
@memo
export function BillboardStatChip(options: BillboardStatChipOptions): void {
    const label = resolveStringField(options.label)
    withDenseSlideTheme() {
        StatChip(label)
    }
}

export class BillboardReportSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    subtitle?: DynamicString
    section?: DynamicString
    slideNumber?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardReportSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardReportSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.section = parseDynamicStringField(jsonElement, "section")
        options.slideNumber = parseDynamicStringField(jsonElement, "number")
        return options
    }
}

/**
 * The dense slide on report-page chrome: a bordered content card carrying the
 * title bar, with `content` as the body — preso [ReportSlide], the frame the
 * dense band blocks (DenseBody/Grid/DenseTable) nest into. Theme: dense — a
 * full-bleed page: card surface, border and page ground (`canvas` stays
 * undefined, i.e. the theme background).
 */
@memo
export function BillboardReportSlide(options: BillboardReportSlideOptions, @memo content?: () => void): void {
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const section = resolveStringField(options.section)
    const slideNumber = resolveStringField(options.slideNumber)
    withDenseSlideTheme() {
        ReportSlide(title, content ?? @memo () => {}, subtitle, section, slideNumber)
    }
}

export class BillboardCodeColumnsOptions extends ComponentCommonOptions {
    left?: DynamicString
    leftLang: string = ""
    right?: DynamicString
    rightLang: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCodeColumnsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCodeColumnsOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.left = parseDynamicStringField(jsonElement, "left")
        options.right = parseDynamicStringField(jsonElement, "right")
        const leftLangElem = jsonElement.tryGetElement("leftLang")
        if (leftLangElem !== undefined && leftLangElem.jsonType === jsonx.JsonType.JsonString) options.leftLang = leftLangElem.asString()
        const rightLangElem = jsonElement.tryGetElement("rightLang")
        if (rightLangElem !== undefined && rightLangElem.jsonType === jsonx.JsonType.JsonString) options.rightLang = rightLangElem.asString()
        return options
    }
}

/** Two code blocks side by side, each with its language tag — preso [CodeColumns]. Theme: dense — block surface, border and mono face. */
@memo
export function BillboardCodeColumns(options: BillboardCodeColumnsOptions): void {
    const left = resolveStringField(options.left)
    const right = resolveStringField(options.right)
    withDenseSlideTheme() {
        CodeColumns(left, options.leftLang, right, options.rightLang)
    }
}

export class BillboardCodeWithNotesOptions extends ComponentCommonOptions {
    code?: DynamicString
    language: string = ""
    notesTitle?: DynamicString
    notes: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCodeWithNotesOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCodeWithNotesOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.code = parseDynamicStringField(jsonElement, "code")
        options.notesTitle = parseDynamicStringField(jsonElement, "notesTitle")
        const languageElem = jsonElement.tryGetElement("language")
        if (languageElem !== undefined && languageElem.jsonType === jsonx.JsonType.JsonString) options.language = languageElem.asString()
        parseStringListField(jsonElement, "notes", options.notes)
        return options
    }
}

/** A code block annotated by a prose card beside it — preso [CodeWithNotes], the "what am I looking at" band. Theme: dense — both halves read it. */
@memo
export function BillboardCodeWithNotes(options: BillboardCodeWithNotesOptions): void {
    const code = resolveStringField(options.code)
    const notesTitle = resolveStringField(options.notesTitle)
    withDenseSlideTheme() {
        CodeWithNotes(code, options.language, notesTitle, options.notes)
    }
}
