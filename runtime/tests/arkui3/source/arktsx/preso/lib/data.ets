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

import { memo } from "arkui.incremental.runtime.annotations"
import { RepeatByArray } from "arkui.incremental.runtime"
import {
    Alignment,
    Color,
    Column,
    Container,
    HorizontalAlignment,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    Theme,
    VerticalAlignment,
} from "arktsx.ui"
import { runPresentationCli } from "./cli"
import { deckOf, PresoDeck, PresoFooter, PresoSlide, SLIDE_WIDE, slideOf } from "./deck"
import { Diagram, DiagramSlide } from "./diagram"
import { DenseOrgSlide, OrgChartOptions, OrgChartSlide, OrgNode } from "./orgChart"
import { ChartSlide, ChartSeries, parseChartType } from "./chart"
import { RichText } from "./richText"
import { requirePresoSlideIndex } from "./fragment"
import { parseBackgroundKind, PresoBackgroundKind } from "./background"
import { SlideFigure, SlideImage } from "./media"
import { PresentationOptions } from "./run"
import {
    AgendaSlide,
    BulletSlide,
    Callout,
    Code,
    CodeSlide,
    CoverSlide,
    QuoteSlide,
    SectionDivider,
    SlideHeader,
    Stat,
    StatSlide,
    Step,
    StepsSlide,
} from "./slides"
import { DenseSlide, MatrixSlide, Quadrant, DenseTable, TextGrid, TextGridCell } from "./dense"
import { MilestoneData, milestonesFromData, TimelineSlide } from "./timeline"
import {
    AURORA_THEME,
    currentSlideTheme,
    DENSE_HUAWEI_THEME,
    DENSE_MIDNIGHT_THEME,
    HUAWEI_DARK_THEME,
    HUAWEI_THEME,
    LIGHT_THEME,
    MIDNIGHT_THEME,
    ProvideSlideTheme,
    registerHuaweiFonts,
    SlideTheme,
    usesHuaweiFont,
} from "./theme"
import { SlideTransitionKind } from "./transition"

/**
 * Data-driven deck authoring.
 *
 * `deckFromData` maps a plain, JSON-like description onto the existing slide
 * scaffolds, so an agent can author a deck by emitting structured data instead
 * of hand-writing `@memo` functions. Two layers:
 *
 *  - **Semantic kinds** (`cover`, `bullets`, `diagram`, …) — the common beats,
 *    where the scaffold encodes the layout and reveal expertise.
 *  - **A `custom` kind** — a recursive tree of generic primitives
 *    (`column`/`row`/`text`/`image`/`code`/`diagram`/`card`/`callout`), the
 *    escape hatch for a bespoke slide without dropping back to code.
 */

/** A slide in the data-driven schema. `kind` selects a scaffold; the rest are per-kind, all optional. */
export interface SlideData {
    kind: string
    // @SuppressWarnings("optional-interface-property")
    title?: string
    // @SuppressWarnings("optional-interface-property")
    subtitle?: string
    // @SuppressWarnings("optional-interface-property")
    kicker?: string
    /** `section` — the big number. */
    // @SuppressWarnings("optional-interface-property")
    num?: string
    /** `section` — optional SVG path rendered above the number. */
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    /** `bullets` / `agenda` — the list items. */
    // @SuppressWarnings("optional-interface-property")
    items?: Array<string>
    /** `stats` — value/label pairs. */
    // @SuppressWarnings("optional-interface-property")
    stats?: Array<Stat>
    /** `steps` — label/detail pairs. */
    // @SuppressWarnings("optional-interface-property")
    steps?: Array<Step>
    /** `code` — the source text. */
    // @SuppressWarnings("optional-interface-property")
    code?: string
    /** `code` — the language label. */
    // @SuppressWarnings("optional-interface-property")
    language?: string
    /** `diagram` — the mermaid source. */
    // @SuppressWarnings("optional-interface-property")
    source?: string
    /** `quote` — the quote text. */
    // @SuppressWarnings("optional-interface-property")
    quote?: string
    /** `quote` — the attribution. */
    // @SuppressWarnings("optional-interface-property")
    attribution?: string
    /** `image` — the image URL. */
    // @SuppressWarnings("optional-interface-property")
    src?: string
    /** `image` — the image width in design space. */
    // @SuppressWarnings("optional-interface-property")
    width?: int
    /** `image` — the image height in design space. */
    // @SuppressWarnings("optional-interface-property")
    height?: int
    /** `image` — the muted caption under the image. */
    // @SuppressWarnings("optional-interface-property")
    caption?: string
    /** `matrix` — the four quadrants (label/title/body). */
    // @SuppressWarnings("optional-interface-property")
    quadrants?: Array<Quadrant>
    /** `table` — the header cells. */
    // @SuppressWarnings("optional-interface-property")
    headers?: Array<string>
    /** `table` — the body rows, each the same length as `headers`. */
    // @SuppressWarnings("optional-interface-property")
    rows?: Array<Array<string>>
    /** `grid` — the text cells (title + body lines). */
    // @SuppressWarnings("optional-interface-property")
    cells?: Array<TextGridCell>
    /** `grid` — column count (default 3, clamped to 1–12). */
    // @SuppressWarnings("optional-interface-property")
    columns?: int
    /** `orgchart` — the root of the team tree. */
    // @SuppressWarnings("optional-interface-property")
    org?: OrgNode
    /** `orgchart` — fixed card width in dp; unset fits the tree to the slide body. */
    // @SuppressWarnings("optional-interface-property")
    orgCardWidth?: int
    /** `orgchart` — `true` uses the plain slide frame instead of the dense corporate banner. */
    // @SuppressWarnings("optional-interface-property")
    orgPlain?: boolean
    /** `timeline` — the milestones (date, label, status name). */
    // @SuppressWarnings("optional-interface-property")
    milestones?: Array<MilestoneData>
    /** Per-slide theme override, by name (`"midnight"` | `"light"` | `"aurora"` | `"dense-huawei"` | …). */
    // @SuppressWarnings("optional-interface-property")
    theme?: string
    /** Per-slide backdrop, by name (`"none"` | `"gradient"` | `"aurora"` | `"fluid"` | `"image"`); applies to cover/section slides. */
    // @SuppressWarnings("optional-interface-property")
    background?: string
    /** `background: "image"` — the backdrop asset URL (cover/section slides). */
    // @SuppressWarnings("optional-interface-property")
    backgroundImage?: string
    /** `custom` — the generic primitive tree. */
    // @SuppressWarnings("optional-interface-property")
    nodes?: Array<LayoutNode>
    /** Speaker notes. */
    // @SuppressWarnings("optional-interface-property")
    notes?: string
    /** Reveal-step override; otherwise derived from the item count. */
    // @SuppressWarnings("optional-interface-property")
    fragments?: int
    /** `chart` — the series. */
    // @SuppressWarnings("optional-interface-property")
    series?: Array<ChartSeries>
    /** `chart` — `"line"` (default) or `"bar"`. */
    // @SuppressWarnings("optional-interface-property")
    chartType?: string
    /** `chart` — category names for the x axis, one per point index. */
    // @SuppressWarnings("optional-interface-property")
    labels?: Array<string>
    /** `chart` — draw a value pill above each bar (bar charts). */
    // @SuppressWarnings("optional-interface-property")
    showValues?: boolean
    /** `chart` — x axis title, e.g. "Changed lines per PR". */
    // @SuppressWarnings("optional-interface-property")
    xAxisName?: string
    /** `chart` — y axis title, e.g. "PRs merged". */
    // @SuppressWarnings("optional-interface-property")
    yAxisName?: string
    /** Billboard dwell override in ms — how long the slide lingers in kiosk mode. */
    // @SuppressWarnings("optional-interface-property")
    dwellMs?: int
}

/** A node in the `custom` generic tree. `type` selects a primitive; the rest are per-type, all optional. */
export interface LayoutNode {
    type: string
    /** `text` — the string. */
    // @SuppressWarnings("optional-interface-property")
    value?: string
    /** `text` — size role: `"display" | "title" | "subtitle" | "body" | "caption"`. */
    // @SuppressWarnings("optional-interface-property")
    size?: string
    /** `text` — color role: `"primary" | "secondary" | "muted" | "accent"`. */
    // @SuppressWarnings("optional-interface-property")
    color?: string
    /** `image` — the image URL. */
    // @SuppressWarnings("optional-interface-property")
    src?: string
    /** `image` — width in design space. */
    // @SuppressWarnings("optional-interface-property")
    width?: int
    /** `image` / `space` / `diagram` — height in design space. */
    // @SuppressWarnings("optional-interface-property")
    height?: int
    /** `image` — the caption under the image. */
    // @SuppressWarnings("optional-interface-property")
    caption?: string
    /** `code` — the source text. */
    // @SuppressWarnings("optional-interface-property")
    code?: string
    /** `code` — the language label. */
    // @SuppressWarnings("optional-interface-property")
    language?: string
    /** `diagram` — the mermaid source. */
    // @SuppressWarnings("optional-interface-property")
    source?: string
    /** `card` / `callout` — the lead-in title. */
    // @SuppressWarnings("optional-interface-property")
    title?: string
    /** `callout` — the note text. */
    // @SuppressWarnings("optional-interface-property")
    text?: string
    /** `column` / `row` — the sibling spacing. */
    // @SuppressWarnings("optional-interface-property")
    gap?: int
    /** `column` / `row` / `card` — nested nodes. */
    // @SuppressWarnings("optional-interface-property")
    children?: Array<LayoutNode>
}

/** Deck-level config for [deckFromData] and [runDataDeck]. */
export interface DeckConfig {
    title: string
    slides: Array<SlideData>
    /** Corporate footer repeated on every slide (brand + optional label + page number). */
    // @SuppressWarnings("optional-interface-property")
    footer?: PresoFooter
    /** Deck theme by name: `"midnight"` (default) | `"light"` | `"aurora"`. */
    // @SuppressWarnings("optional-interface-property")
    theme?: string
    /** Transition by name: `"fade"` (default) | `"slide"` | `"slideUp"` | `"zoom"` | `"none"`. */
    // @SuppressWarnings("optional-interface-property")
    transition?: string
    // @SuppressWarnings("optional-interface-property")
    transitionDurationMs?: int
}

// ── Active-data slot ────────────────────────────────────────────────────────
//
// `slideOf` content must be a named `@memo` function (the memo plugin tracks
// callsites), so a data slide's content cannot be a closure over its own data.
// `deckFromData` parks the slide rows in this registry and every data slide
// shares one named dispatcher (`renderDataSlide`) that looks its row up by the
// slide index `ProvidePresoSlideIndex` already injects. The player renders one
// deck at a time, so a single slot suffices — it lives on a class rather than
// a module-level `let` per the module-state rule.
class DataDeck {
    private static rows: Array<SlideData> = []

    static set(rows: Array<SlideData>): void {
        DataDeck.rows = rows
    }

    static rowAt(index: int): SlideData {
        return DataDeck.rows[index]
    }
}

const NO_STRINGS: Array<string> = []
const NO_STATS: Array<Stat> = []
const NO_STEPS: Array<Step> = []
const NO_NODES: Array<LayoutNode> = []
const NO_QUADRANTS: Array<Quadrant> = []
const NO_ROWS: Array<Array<string>> = []
const NO_CELLS: Array<TextGridCell> = []
const NO_SERIES: Array<ChartSeries> = []
const NO_MILESTONES: Array<MilestoneData> = []
// A chart needs a root; an empty tree renders nothing rather than throwing, so
// a slide missing `org` degrades to its header instead of failing the render.
const EMPTY_ORG: OrgNode = { name: "" }

const KNOWN_KINDS: Array<string> = [
    "cover", "section", "bullets", "quote", "stats", "steps",
    "agenda", "code", "diagram", "image", "custom", "matrix", "table", "grid", "chart", "timeline",
    "orgchart",
]

/** Maps a theme name to its [Theme]; throws on unknown names. */
export function themeByName(name: string): Theme {
    switch (name) {
        case "midnight": return MIDNIGHT_THEME
        case "light": return LIGHT_THEME
        case "aurora": return AURORA_THEME
        case "huawei": return HUAWEI_THEME
        case "huawei-dark": return HUAWEI_DARK_THEME
        case "dense-midnight": return DENSE_MIDNIGHT_THEME
        case "dense-huawei": return DENSE_HUAWEI_THEME
        default: throw new Error(`unknown theme "${name}" (expected midnight, light, aurora, huawei, huawei-dark, dense-midnight, or dense-huawei)`)
    }
}

/** Maps a transition name to its [SlideTransitionKind]; throws on unknown names. */
export function transitionByName(name: string): SlideTransitionKind {
    switch (name) {
        case "fade": return SlideTransitionKind.Fade
        case "none": return SlideTransitionKind.None
        case "slide": return SlideTransitionKind.Slide
        case "slideUp": return SlideTransitionKind.SlideUp
        case "zoom": return SlideTransitionKind.Zoom
        default: throw new Error(`unknown transition "${name}" (expected fade, slide, slideUp, zoom, or none)`)
    }
}

/** Resolves a slide's backdrop name; blank/absent means [PresoBackgroundKind.None]. */
function backgroundKindFor(data: SlideData): PresoBackgroundKind {
    const name = data.background
    if (name === undefined || name === "") return PresoBackgroundKind.None
    return parseBackgroundKind(name)
}

/** Reveal-step count for a slide, from an explicit override or the item count. */
function fragmentCountFor(data: SlideData): int {
    const explicit: int | undefined = data.fragments
    if (explicit !== undefined) {
        return explicit
    }
    switch (data.kind) {
        case "bullets":
        case "agenda":
            return (data.items ?? NO_STRINGS).length
        case "stats":
            return (data.stats ?? NO_STATS).length
        case "steps":
            return (data.steps ?? NO_STEPS).length
        case "table":
            return (data.rows ?? NO_ROWS).length
        default:
            return 0
    }
}

/**
 * Builds a [PresoDeck] from a plain data description. The result is a normal
 * deck — present it with [runPresentationCli] or [runDataDeck].
 */
export function deckFromData(config: DeckConfig): PresoDeck {
    DataDeck.set(config.slides)
    const slides: Array<PresoSlide> = []
    for (let i = 0; i < config.slides.length; i++) {
        const data = config.slides[i]
        validateSlideData(data, i)
        slides.push(slideOf(
            `${data.kind}-${i}`,
            data.title ?? data.kind,
            renderDataSlide,
            fragmentCountFor(data),
            data.notes ?? "",
            undefined,
            data.dwellMs,
        ))
    }
    // The HarmonyOS Sans gate reads the deck-level theme, but a slide may carry
    // its own override, applied at render time (see renderDataSlide) — so a deck
    // whose only Huawei-typed content is a `theme: "huawei"` slide would never
    // register the faces and would lose the bold weight silently. This is the
    // one point where the slide names are still visible; the deck-level gate in
    // [RunPresentation] stays for programmatic decks and for `--font`.
    if (slidesUseHuaweiFont(config.slides)) {
        registerHuaweiFonts()
    }
    return deckOf(config.title, slides, SLIDE_WIDE, config.footer)
}

/** Whether any slide's theme override sets its type in the Huawei family. */
function slidesUseHuaweiFont(slides: Array<SlideData>): boolean {
    for (let i: int = 0; i < slides.length; i++) {
        const name = slides[i].theme
        // [validateSlideData] has already resolved every name in the loop above.
        if (name !== undefined && name !== "" && usesHuaweiFont(themeByName(name))) {
            return true
        }
    }
    return false
}

/**
 * Fails loudly at deck-build time on values the render path would otherwise
 * swallow (unknown kind → error slide, unknown theme/background name → throw
 * mid-render). The schema is agent-facing; a typo should abort the build with
 * a named error, not render a fallback.
 */
function validateSlideData(data: SlideData, index: int): void {
    let known = false
    for (let i = 0; i < KNOWN_KINDS.length; i++) {
        if (KNOWN_KINDS[i] == data.kind) {
            known = true
            break
        }
    }
    if (!known) {
        throw new Error(`unknown slide kind "${data.kind}" (slide ${index + 1}; expected one of ${KNOWN_KINDS.join(", ")})`)
    }
    const themeName = data.theme
    if (themeName !== undefined && themeName !== "") {
        themeByName(themeName) // validates; the result is resolved again at render time
    }
    const background = data.background
    if (background !== undefined && background !== "") {
        parseBackgroundKind(background)
    }
    const chartType = data.chartType
    if (chartType !== undefined && chartType !== "") {
        parseChartType(chartType)
    }
}

/** Turnkey entry: builds the deck and runs it with the configured theme and transition. */
export function runDataDeck(config: DeckConfig): void {
    const options: PresentationOptions = {
        theme: themeByName(config.theme ?? "midnight"),
        transition: transitionByName(config.transition ?? "fade"),
        transitionDurationMs: config.transitionDurationMs ?? 300,
    }
    runPresentationCli(deckFromData(config), options)
}

// ── Render dispatch ─────────────────────────────────────────────────────────

@memo
function renderDataSlide(): void {
    const data = DataDeck.rowAt(requirePresoSlideIndex())
    const themeName = data.theme
    if (themeName !== undefined && themeName !== "") {
        ProvideSlideTheme(themeByName(themeName)) {
            renderSlide(data)
        }
    } else {
        renderSlide(data)
    }
}

@memo
function renderSlide(data: SlideData): void {
    switch (data.kind) {
        case "cover":
            CoverSlide(data.title ?? "", data.subtitle ?? "", data.kicker ?? "", backgroundKindFor(data), data.backgroundImage ?? "")
            break
        case "section":
            SectionDivider(data.num ?? "", data.title ?? "", data.subtitle ?? "", backgroundKindFor(data), data.backgroundImage ?? "", data.icon ?? "")
            break
        case "bullets":
            BulletSlide(data.title ?? "", data.items ?? NO_STRINGS, data.kicker ?? "", data.subtitle ?? "")
            break
        case "quote":
            QuoteSlide(data.quote ?? "", data.attribution ?? "")
            break
        case "stats":
            StatSlide(data.stats ?? NO_STATS, data.title ?? "", data.kicker ?? "")
            break
        case "steps":
            StepsSlide(data.steps ?? NO_STEPS, data.title ?? "", data.kicker ?? "")
            break
        case "agenda":
            AgendaSlide(data.title ?? "", data.items ?? NO_STRINGS, data.kicker ?? "")
            break
        case "code":
            CodeSlide(data.title ?? "", data.code ?? "", data.language ?? "", data.kicker ?? "")
            break
        case "diagram":
            DiagramSlide(data.title ?? "", data.source ?? "", data.kicker ?? "", data.subtitle ?? "")
            break
        case "image":
            renderImageSlide(data)
            break
        case "matrix":
            MatrixSlide(data.title ?? "", data.quadrants ?? NO_QUADRANTS, data.subtitle ?? "", data.kicker ?? "")
            break
        case "table":
            DenseTable(data.title ?? "", data.headers ?? NO_STRINGS, data.rows ?? NO_ROWS, data.subtitle ?? "", data.kicker ?? "")
            break
        case "grid":
            renderGridSlide(data)
            break
        case "timeline":
            TimelineSlide(data.title ?? "", milestonesFromData(data.milestones ?? NO_MILESTONES), data.subtitle ?? "", data.kicker ?? "")
            break
        case "chart":
            ChartSlide(data.title ?? "", data.series ?? NO_SERIES, parseChartType(data.chartType ?? "line"), data.kicker ?? "", data.subtitle ?? "", data.labels, data.showValues, data.xAxisName, data.yAxisName)
            break
        case "orgchart":
            renderOrgChartSlide(data)
            break
        case "custom":
            renderCustomSlide(data)
            break
        default:
            Callout(`Unknown slide kind "${data.kind}"`, "deckFromData")
            break
    }
}

@memo
function renderOrgChartSlide(data: SlideData): void {
    const options: OrgChartOptions = { cardWidth: data.orgCardWidth }
    if (data.orgPlain == true) {
        OrgChartSlide(data.title ?? "", data.org ?? EMPTY_ORG, data.kicker ?? "", data.subtitle ?? "", options)
    } else {
        DenseOrgSlide(data.title ?? "", data.org ?? EMPTY_ORG, data.subtitle ?? "", data.kicker ?? "", data.num ?? "", options)
    }
}

@memo
function renderImageSlide(data: SlideData): void {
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
            alignment: Alignment.Center,
            contentHorizontalAlignment: HorizontalAlignment.Center,
        }) {
            if ((data.title ?? "") != "") {
                SlideHeader(data.title ?? "", data.kicker ?? "", data.subtitle ?? "")
            }
            if ((data.caption ?? "") != "") {
                SlideFigure(data.src ?? "", data.caption ?? "", data.width ?? 720, data.height ?? 405)
            } else {
                SlideImage(data.src ?? "", data.width ?? 720, data.height ?? 405)
            }
        }
    }
}

@memo
function renderGridSlide(data: SlideData): void {
    DenseSlide(data.title ?? "", (): void => {
        TextGrid(data.cells ?? NO_CELLS, data.columns ?? 3)
    }, data.subtitle ?? "", data.kicker ?? "", "")
}

@memo
function renderCustomSlide(data: SlideData): void {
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
            SlideHeader(data.title ?? "", data.kicker ?? "", data.subtitle ?? "")
            Column({
                contentGap: theme.gap,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                renderNodes(data.nodes ?? NO_NODES)
            }
        }
    }
}

// ── Generic primitive renderer (the `custom` escape hatch) ─────────────────

@memo
function renderNodes(nodes: Array<LayoutNode>): void {
    RepeatByArray(nodes, (n: LayoutNode, index: int): int => index,
        (n: LayoutNode, index: int): void => {
            renderNode(n)
        })
}

@memo
function renderNode(node: LayoutNode): void {
    switch (node.type) {
        case "text":
            renderTextNode(node)
            break
        case "rich":
            renderRichNode(node)
            break
        case "space":
            renderSpaceNode(node)
            break
        case "image":
            renderImageNode(node)
            break
        case "code":
            Code(node.code ?? "", node.language ?? "")
            break
        case "diagram":
            renderDiagramNode(node)
            break
        case "column":
            renderColumnNode(node)
            break
        case "row":
            renderRowNode(node)
            break
        case "card":
            renderCardNode(node)
            break
        case "callout":
            renderCalloutNode(node)
            break
        default:
            renderTextNode(node)
            break
    }
}

function textSizeFor(role: string, theme: SlideTheme): int {
    switch (role) {
        case "display": return theme.displaySize
        case "title": return theme.titleSize
        case "subtitle": return theme.subtitleSize
        case "caption": return theme.captionSize
        default: return theme.bodySize
    }
}

function textColorFor(role: string, theme: SlideTheme): Color {
    switch (role) {
        case "secondary": return theme.textSecondary
        case "muted": return theme.textMuted
        case "accent": return theme.accent
        default: return theme.textPrimary
    }
}

@memo
function renderTextNode(node: LayoutNode): void {
    const theme = currentSlideTheme()
    Text(node.value ?? "", {
        fontSize: textSizeFor(node.size ?? "body", theme),
        color: textColorFor(node.color ?? "primary", theme),
        widthPolicy: SizePolicy.Stretched,
    })
}

@memo
function renderRichNode(node: LayoutNode): void {
    const theme = currentSlideTheme()
    RichText(node.value ?? "", textSizeFor(node.size ?? "body", theme), textColorFor(node.color ?? "primary", theme))
}

@memo
function renderSpaceNode(node: LayoutNode): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: node.height ?? 24,
    })
}

@memo
function renderImageNode(node: LayoutNode): void {
    if ((node.caption ?? "") != "") {
        SlideFigure(node.src ?? "", node.caption ?? "", node.width ?? 720, node.height ?? 405)
    } else {
        SlideImage(node.src ?? "", node.width ?? 720, node.height ?? 405)
    }
}

@memo
function renderDiagramNode(node: LayoutNode): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: node.height ?? 360,
    }) {
        Diagram(node.source ?? "")
    }
}

@memo
function renderColumnNode(node: LayoutNode): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: node.gap ?? theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        renderNodes(node.children ?? NO_NODES)
    }
}

@memo
function renderRowNode(node: LayoutNode): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: node.gap ?? theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        renderNodes(node.children ?? NO_NODES)
    }
}

@memo
function renderCardNode(node: LayoutNode): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            if ((node.title ?? "") != "") {
                Text(node.title ?? "", { fontSize: theme.subtitleSize, color: theme.textPrimary })
            }
            renderNodes(node.children ?? NO_NODES)
        }
    }
}

@memo
function renderCalloutNode(node: LayoutNode): void {
    // Deliberately not the shared Callout scaffold: its full-height accent bar
    // (heightPolicy Stretched inside a Wrapped Row) over-stretches when nested
    // in a slide, so a bespoke callout renders its own height-wrapped panel.
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Column({
            contentGap: 8,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            if ((node.title ?? "") != "") {
                Text(node.title ?? "", { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1 })
            }
            Text(node.text ?? "", { fontSize: theme.bodySize, color: theme.textPrimary })
        }
    }
}
