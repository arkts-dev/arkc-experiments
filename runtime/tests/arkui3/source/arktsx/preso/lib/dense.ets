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
import { memoize, RepeatByArray, RepeatWithKey } from "arkui.incremental.runtime"
import {
    Alignment,
    Color,
    Column,
    Container,
    HorizontalAlignment,
    IconByPathSVG,
    IconColorLayer,
    indents,
    MultiColorIcon,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    TextFragment,
    VerticalAlignment,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { currentSlideTheme } from "./theme"
import { Code } from "./slides"
import { RevealDirection, RevealFrom } from "./fragment"

const NO_WIDTHS: Array<int> = []

// Dense (Chinese corporate) scaffolds. These pack many text blocks, grids and
// tables onto one slide — the opposite of the one-idea-per-slide scaffolds in
// slides.ets. They read the same theme tokens, so a deck pairs them with a
// dense theme (DENSE_HUAWEI_THEME / DENSE_MIDNIGHT_THEME); density lives in the
// content, not in a runtime toggle.

/** A numbered step's mark, on the title line beside the heading. */
const NUMBERED_MARK_SIZE: int = 28

/** A run of text with an optional accent (red-keyword) emphasis. */
export interface TextRun {
    text: string
    /** True renders the run in the theme accent color. */
    accent: boolean
}

/**
 * Splits a string into runs, marking 【…】 spans as accent. Chinese decks
 * emphasize keywords by color rather than size — `"营收 【1,432 亿】 元"`
 * renders the bracketed span in the accent color. Brackets are scanned by
 * code point and runs are cut per span, so no per-character strings are
 * allocated; a stray bracket that toggles nothing stays literal.
 */
export function parseEmphasis(text: string): Array<TextRun> {
    const runs: Array<TextRun> = []
    let inside = false
    let start: int = 0
    let i: int = 0
    while (i < text.length) {
        const code: int = text.charCodeAt(i).toInt()
        const toggles = (code == 0x3010 && !inside) || (code == 0x3011 && inside) // 【 / 】
        if (toggles) {
            if (i > start) {
                runs.push({ text: text.substring(start, i), accent: inside })
            }
            inside = !inside
            start = i + 1
        }
        i++
    }
    if (text.length > start) {
        runs.push({ text: text.substring(start), accent: inside })
    }
    return runs
}

/**
 * A single-line run of mixed emphasis. Runs do not wrap as a paragraph — use
 * one [DenseText] per line and break long copy across multiple lines.
 */
@memo
export function DenseText(runs: Array<TextRun>, size: int, baseColor: Color): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 0,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
        // Anchor the line box itself at the start edge too: a row that ends up
        // narrower than its parent's content box is otherwise placed by the
        // parent using Style.horizontalAlignment, whose default is Center —
        // every bullet would center individually instead of sharing a left
        // edge (visible in Article/NoteBox lists).
        horizontalAlignment: HorizontalAlignment.Start,
    }) {
        RepeatByArray(runs, (run: TextRun, index: int): int => index,
            (run: TextRun, index: int): void => {
                Text(run.text, {
                    fontSize: size,
                    color: run.accent ? theme.accent : baseColor,
                    fontFamily: theme.fontFamily,
                    fontStyle: run.accent ? FontStyle.BOLD : FontStyle.NORMAL,
                })
            })
    }
}

/** How [HighlightedText] renders its content. */
export enum HighlightedTextMode {
    /** Single non-wrapping line of side-by-side runs. */
    Line = 0,
    /** Wrapping paragraph using TextFragment spans. */
    Paragraph = 1,
    /** Non-wrapping line with intrinsic-width runs (for narrow grid cells). */
    Cell = 2,
}

/**
 * Unified 【…】-emphasis text. Picks its render strategy by [mode]:
 *
 * - `Line` — one non-wrapping row of colored runs (was `EmphasizedText`)
 * - `Paragraph` — wrapping Text with TextFragment spans (was `EmphasizedParagraph`)
 * - `Cell` — non-wrapping row, intrinsic-width runs for narrow cells (was `EmphasizedCellText`)
 */
@memo
export function HighlightedText(text: string, size: int, baseColor: Color, mode: HighlightedTextMode = HighlightedTextMode.Line): void {
    const theme = currentSlideTheme()
    const runs = memoize((): Array<TextRun> => parseEmphasis(text))
    if (mode == HighlightedTextMode.Paragraph) {
        Text("", {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(runs, (run: TextRun, index: int): int => index,
                (run: TextRun, index: int): void => {
                    TextFragment(run.text, {
                        fontSize: size,
                        color: run.accent ? theme.accent : baseColor,
                        fontStyle: run.accent ? FontStyle.BOLD : FontStyle.NORMAL,
                        fontFamily: theme.fontFamily,
                    })
                })
        }
    } else {
        const cell = mode == HighlightedTextMode.Cell
        Row({
            contentGap: 0,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
            horizontalAlignment: HorizontalAlignment.Start,
        }) {
            RepeatByArray(runs, (run: TextRun, index: int): int => index,
                (run: TextRun, index: int): void => {
                    Text(run.text, {
                        fontSize: size,
                        color: run.accent ? theme.accent : baseColor,
                        fontFamily: theme.fontFamily,
                        fontStyle: run.accent ? FontStyle.BOLD : FontStyle.NORMAL,
                        widthPolicy: cell ? SizePolicy.Wrapped : undefined,
                    })
                })
        }
    }
}

/** @deprecated Use [HighlightedText] with `HighlightedTextMode.Line`. */
@memo
export function EmphasizedText(text: string, size: int, baseColor: Color): void {
    HighlightedText(text, size, baseColor, HighlightedTextMode.Line)
}

/** @deprecated Use [HighlightedText] with `HighlightedTextMode.Paragraph`. */
@memo
export function EmphasizedParagraph(text: string, size: int, baseColor: Color): void {
    HighlightedText(text, size, baseColor, HighlightedTextMode.Paragraph)
}

/** @deprecated Use [HighlightedText] with `HighlightedTextMode.Cell`. */
@memo
export function EmphasizedCellText(text: string, size: int, baseColor: Color): void {
    HighlightedText(text, size, baseColor, HighlightedTextMode.Cell)
}

/**
 * Dense slide header — the Chinese corporate banner: an accent bar + title
 * (+ English subtitle) on the left, a section label / number on the right, and
 * a hairline rule underneath.
 */
/** The accent bar matches the whole title block (title + subtitle line boxes;
 * a line box is ~1.4 × its font size, measured against the default face).
 * Cross-axis stretch in a Wrapped row is the unbounded-height bug, so this is
 * metric-based instead. */
function TitleBarHeight(title: string, titleSize: int, subtitle: string, captionSize: int): int {
    const approxLineWidth = title.length.toFloat() * (titleSize.toFloat() * 0.58)
    const lines = Math.max(1.0, Math.ceil(approxLineWidth / 1100.0))
    const titleBlock = lines * titleSize.toFloat() * 1.4f
    const subtitleBlock = subtitle != "" ? 2.0f + captionSize.toFloat() * 1.4f : 0.0f
    return (titleBlock + subtitleBlock).toInt()
}

@memo
export function DenseTitleBar(title: string, subtitle: string = "", section: string = "", slideNumber: string = ""): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Row({
            contentGap: theme.gap,
            verticalAlignment: VerticalAlignment.Center,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({ width: 6, height: TitleBarHeight(title, theme.titleSize, subtitle, theme.captionSize), backgroundColor: theme.accent })
            Column({
                contentGap: 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                Text(title, { fontSize: theme.titleSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD, widthPolicy: SizePolicy.Stretched })
                if (subtitle != "") {
                    Text(subtitle, { fontSize: theme.captionSize, color: theme.textMuted, letterSpacing: 1, fontFamily: theme.fontFamily })
                }
            }
            if (section != "" || slideNumber != "") {
                // No spacer needed: the Stretched title column already pushes
                // the section label to the right edge — and a second Stretched
                // child would halve the title's width (5-line title wraps).
                Text(`${section} ${slideNumber}`.trim(), { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily, widthPolicy: SizePolicy.Wrapped })
            }
        }
        Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
    }
}

/** A dense body: [DenseTitleBar] over a body content lambda. */
@memo
export function DenseSlide(title: string, content: @memo()() => void, subtitle: string = "", section: string = "", slideNumber: string = ""): void {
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
            DenseTitleBar(title, subtitle, section, slideNumber)
            content()
        }
    }
}

/**
 * A dense slide on report-page chrome: a page canvas with an inset bordered
 * content card — the systemic look of printed Chinese corporate reports, where
 * every content slide is a white sheet floating on a tinted page (pass the
 * tint via `canvas`, e.g. `Color.rgb(0xDC, 0xE0, 0xD4)`; absent uses the theme
 * background). The card carries the [DenseTitleBar] and body.
 */
@memo
export function ReportSlide(
    title: string,
    content: @memo()() => void,
    subtitle: string = "",
    section: string = "",
    slideNumber: string = "",
    canvas: Color | undefined = undefined,
): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: canvas ?? theme.background,
        padding: indents(28),
    }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: theme.surface,
            stroke: stroke(1, theme.surfaceBorder),
            corners: RoundedCorners.dp(theme.radius),
            padding: indents(theme.gutter),
        }) {
            Column({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                DenseTitleBar(title, subtitle, section, slideNumber)
                content()
            }
        }
    }
}

/**
 * A labeled section within a dense slide — the "Business Context / Technical
 * Goals / Key Technologies & Plans" grammar of Chinese corporate decks: an
 * accent tag over a hairline rule, then the section body. Stack several in a
 * [DenseSlide] to pack multiple blocks onto one slide.
 */
@memo
export function DenseSection(label: string, content: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Row({
            contentGap: theme.gap / 2,
            verticalAlignment: VerticalAlignment.Center,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Text(label, { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
        }
        content()
    }
}

/**
 * One step's label with 【…】 emphasis, sized for a flow chip.
 *
 * [EmphasizedText] cannot be used here: it goes through [DenseText], whose line
 * is a stretched row, and a stretched child inside a hugging chip claims the
 * whole section width instead of the label's. This is the same run-splitting
 * over a wrapped row, so the chip stays as wide as its own text.
 */
@memo
function FlowStepText(step: string, size: int): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 0,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        RepeatByArray(memoize((): Array<TextRun> => parseEmphasis(step)), (run: TextRun, index: int): int => index,
            (run: TextRun, index: int): void => {
                Text(run.text, {
                    fontSize: size,
                    color: run.accent ? theme.accent : theme.textPrimary,
                    fontFamily: theme.fontFamily,
                    fontStyle: run.accent ? FontStyle.BOLD : FontStyle.NORMAL,
                })
            })
    }
}

/**
 * A horizontal pipeline of rounded boxes joined by arrows — the closed-loop
 * process diagram of Chinese corporate decks (e.g. "generate → compile → run").
 *
 * A step's label takes 【…】 emphasis, so the figure that carries the step
 * (`"flight 【8s】"`) reads in the accent color and bold instead of sitting
 * mid-string in body text — on a row of four chips that figure is the only
 * thing the reader is comparing between one row and the next.
 */
@memo
export function DenseFlow(steps: Array<string>, icons?: Array<string>, iconColor?: Color, compact: boolean = false): void {
    const theme = currentSlideTheme()
    // Wrapped: a flow is intrinsically sized — Stretched makes it claim half
    // of a shared row and crush its trailing chips to zero width.
    Row({
        contentGap: compact ? 6 : theme.gap,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        RepeatByArray(steps, (step: string, index: int): int => index,
            (step: string, index: int): void => {
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    backgroundColor: theme.surface,
                    stroke: stroke(1, theme.surfaceBorder),
                    corners: RoundedCorners.dp(theme.radius),
                    padding: compact ? indents(6, 3) : indents(theme.gap),
                }) {
                    // Optional leading glyph per step (an SvgIcons path). A flow
                    // icon color rides with the flow, not the theme accent, so
                    // e.g. a data plane can read blue against a red control
                    // plane on the same slide.
                    // @SuppressWarnings("redundant-non-null-assertion")
                    if (icons !== undefined && index < icons!.length && icons![index] != "") {
                        Row({ contentGap: 8, verticalAlignment: VerticalAlignment.Center, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
                            // @SuppressWarnings("redundant-non-null-assertion")
                            IconByPathSVG(16, icons![index]!, { foreground: iconColor ?? theme.accent })
                            FlowStepText(step, theme.bodySize)
                        }
                    } else {
                        FlowStepText(step, theme.bodySize)
                    }
                }
                if (index < steps.length - 1) {
                    Text("→", { fontSize: theme.bodySize, color: theme.accent, fontFamily: theme.fontFamily })
                }
            })
    }
}


/**
 * A small solid-accent stat chip — the "~10x efficiency" callouts Chinese
 * corporate decks pin over timelines and screenshots. White bold text on the
 * accent fill; pass 【…】-free short copy, it does not wrap.
 */
@memo
export function StatChip(label: string): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.accent,
        corners: RoundedCorners.dp(theme.radius == 0 ? 2 : theme.radius),
        padding: indents(10, 4),
    }) {
        Text(label, { fontSize: theme.captionSize, color: theme.onAccent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
    }
}

/** One cell in a [Grid]. */
export interface GridCell {
    title: string
    content: @memo()() => void
    /** Optional SVG path rendered before the title. */
    // @SuppressWarnings("optional-interface-property")
    icon?: string
}

/**
 * Shared dense cell chrome — surface fill, hairline border, the theme radius,
 * and inner padding — the frame the cell panel bodies render in.
 */
@memo
function DenseCellFrame(content: @memo()() => void): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Column({
            contentGap: theme.gap / 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            content()
        }
    }
}

/** A cell's leading icon on an accent-tinted chip; an empty path renders nothing. */
@memo
function CellIcon(icon: string | undefined, iconLayers?: Array<IconColorLayer>): void {
    const theme = currentSlideTheme()
    const layers = iconLayers
    const hasLayers = (layers?.length ?? 0) > 0
    const hasIcon = (icon ?? "") != ""
    if (hasIcon || hasLayers) {
        Container({
            width: 44,
            height: 44,
            // A tonal chip behind an icon: the accent's container, not a 11% wash.
            backgroundColor: theme.primaryContainer,
            corners: RoundedCorners.dp(12),
            alignment: Alignment.Center,
        }) {
            if (hasLayers) {
                MultiColorIcon(26, layers!)
            } else {
                // @SuppressWarnings("redundant-non-null-assertion")
                IconByPathSVG(26, icon!, { foreground: theme.accent })
            }
        }
    }
}

/** Icon + accent title row shared by [Grid] and [TextGrid] cells. */
@memo
function CellTitleRow(icon: string | undefined, title: string, iconLayers?: Array<IconColorLayer>): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 8,
        verticalAlignment: VerticalAlignment.Center,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        CellIcon(icon, iconLayers)
        Text(title, { fontSize: theme.subtitleSize, color: theme.accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
    }
}

// Grid geometry comes from data decks, so one JSON field must not divide by
// zero or allocate a giant grid — clamp columns to a sane range.
function clampedColumns(columns: int): int {
    if (columns < 1 || columns > 12) {
        return 3
    }
    return columns
}

@memo
function GridCellPanel(cell: GridCell): void {
    DenseCellFrame((): void => {
        if (cell.title != "") {
            CellTitleRow(cell.icon, cell.title)
        }
        cell.content()
    })
}

/**
 * A fixed N-column grid of [GridCell]s laid out row-major, each cell filling
 * its share of the slide. The dense counterpart of [Panels]: hairline-bordered
 * cells instead of rounded surface cards, reading the dense theme's radius.
 */
@memo
export function Grid(cells: Array<GridCell>, columns: int): void {
    const theme = currentSlideTheme()
    const cols = clampedColumns(columns)
    const rowCount = Math.ceil(cells.length.toFloat() / cols.toFloat()).toInt()
    Column({
        // Tight seam, not `theme.gap`: each cell draws its own 1px hairline
        // border, so a wide gap leaves two parallel rules with a gutter between
        // them — a "double border" that reads as a misaligned crosshair at the
        // centre of a 2×2. A 2px row gap collapses the two strokes into one rule
        // (the same treatment `DenseTable` already uses).
        contentGap: 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        RepeatWithKey(rowCount, (row: int): int => row,
            (row: int): void => {
                Row({
                    contentGap: 4,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                }) {
                    RepeatWithKey(cols, (col: int): int => row * cols + col,
                        (col: int): void => {
                            const index = row * cols + col
                            if (index < cells.length) {
                                GridCellPanel(cells[index])
                            } else {
                                // Invisible filler keeps a partial final row
                                // aligned with the columns above.
                                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
                            }
                        })
                }
            })
    }
}

/** One text cell in a [TextGrid] — the data-driven dense grid. */
export interface TextGridCell {
    title: string
    /** Body lines rendered at caption size. */
    items: Array<string>
    /** Optional SVG path rendered before the title (e.g. `SvgIcons.Clock`). */
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    /** Optional multi-color icon layers rendered before the title. */
    // @SuppressWarnings("optional-interface-property")
    iconLayers?: Array<IconColorLayer>
}

@memo
function TextGridCellPanel(cell: TextGridCell): void {
    const theme = currentSlideTheme()
    DenseCellFrame((): void => {
        if (cell.title != "") {
            CellTitleRow(cell.icon, cell.title, cell.iconLayers)
        }
        RepeatByArray(cell.items, (item: string, index: int): int => index,
            (item: string, index: int): void => {
                HighlightedText(item, theme.captionSize, theme.textSecondary, HighlightedTextMode.Cell)
            })
    })
}

/**
 * A fixed N-column grid of text cells laid out row-major — the nine-grid
 * (九宫格) of Chinese decks. The data-driven counterpart of [Grid] (which
 * takes `@memo` cell content). Items carry 【…】 accent emphasis.
 */
@memo
export function TextGrid(cells: Array<TextGridCell>, columns: int): void {
    const theme = currentSlideTheme()
    const cols = clampedColumns(columns)
    const rowCount = Math.ceil(cells.length.toFloat() / cols.toFloat()).toInt()
    Column({
        // Tight seam, not `theme.gap`: each cell draws its own 1px hairline
        // border, so a wide gap leaves two parallel rules with a gutter between
        // them — a "double border" that reads as a misaligned crosshair at the
        // centre of a 2×2. A 2px row gap collapses the two strokes into one rule
        // (the same treatment `DenseTable` already uses).
        contentGap: 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        RepeatWithKey(rowCount, (row: int): int => row,
            (row: int): void => {
                Row({
                    contentGap: 4,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                }) {
                    RepeatWithKey(cols, (col: int): int => row * cols + col,
                        (col: int): void => {
                            const index = row * cols + col
                            if (index < cells.length) {
                                TextGridCellPanel(cells[index])
                            } else {
                                // Invisible filler keeps a partial final row
                                // aligned with the columns above.
                                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
                            }
                        })
                }
            })
    }
}

/** One quadrant of a [MatrixSlide] — a four-quadrant (四象限) matrix. */
export interface Quadrant {
    /** Corner label, e.g. "优势 S" / "机会 O". */
    label: string
    title: string
    body: string
    /** Optional SVG path rendered before the corner label. */
    // @SuppressWarnings("optional-interface-property")
    icon?: string
}

const EMPTY_QUADRANT: Quadrant = { label: "", title: "", body: "" }

@memo
function QuadrantPanel(quadrant: Quadrant): void {
    const theme = currentSlideTheme()
    DenseCellFrame((): void => {
        Row({
            contentGap: 8,
            verticalAlignment: VerticalAlignment.Center,
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            CellIcon(quadrant.icon)
            Text(quadrant.label, { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1, fontFamily: theme.fontFamily })
        }
        Text(quadrant.title, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        Text(quadrant.body, { fontSize: theme.captionSize, color: theme.textSecondary, fontFamily: theme.fontFamily })
    })
}

/** Quadrants padded to exactly four so the 2×2 loop never indexes air; a full set is reused as-is. */
function paddedQuadrants(quadrants: Array<Quadrant>): Array<Quadrant> {
    if (quadrants.length == 4) {
        return quadrants
    }
    const order: Array<Quadrant> = []
    for (let i: int = 0; i < 4; i++) {
        order.push(i < quadrants.length ? quadrants[i] : EMPTY_QUADRANT)
    }
    return order
}

/**
 * A 2×2 quadrant matrix (SWOT-style four-quadrant, 四象限). The cross axis is
 * the hairline seam between the four cells; each quadrant carries a corner
 * label, a title, and a dense body.
 */
@memo
export function MatrixSlide(title: string, quadrants: Array<Quadrant>, subtitle: string = "", section: string = ""): void {
    const theme = currentSlideTheme()
    const order = paddedQuadrants(quadrants)
    DenseSlide(title, (): void => {
        Column({
            // Tight seam — see the note in `Grid`; a wide gap here leaves a
            // double border at the centre crosshair of the 2×2.
            contentGap: 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            RepeatWithKey(2, (row: int): int => row,
                (row: int): void => {
                    Row({
                        contentGap: 4,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                    }) {
                        RepeatWithKey(2, (col: int): int => row * 2 + col,
                            (col: int): void => {
                                QuadrantPanel(order[row * 2 + col])
                            })
                    }
                })
        }
    }, subtitle, section)
}

/**
 * A dense data table: contrast header row (textPrimary fill), hairline
 * gridlines, alternating row tint. `rows` is a list of string rows, each with
 * the same length as `headers`. `cellSize` (0 → captionSize) shrinks the type
 * for wide tables; a `footnote` renders under the table and switches the rows
 * to intrinsic height (compact table + note, instead of filling the slide).
 */
@memo
export function DenseTable(
    title: string,
    headers: Array<string>,
    rows: Array<Array<string>>,
    subtitle: string = "",
    section: string = "",
    cellSize: int = 0,
    headerFill: Color | undefined = undefined,
    cellFill: Color | undefined = undefined,
    /** Per-column widths in dp (0 = equal share); the last column stretches. */
    columnWidths: Array<int> = NO_WIDTHS,
): void {
    const theme = currentSlideTheme()
    const size = cellSize > 0 ? cellSize : theme.captionSize
    DenseSlide(title, (): void => {
        Column({
            contentGap: 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            // Body rows are Stretched so every cell fills an equal-height row —
            // a Wrapped row would leave short cells ragged, and a Stretched
            // cell inside a Wrapped row resolves against unbounded height and
            // floods the slide.
            TableRow(headers, headerFill != undefined ? theme.textPrimary : theme.background, headerFill ?? theme.textPrimary, true, size, cellFill != undefined, columnWidths)
            RepeatByArray(rows, (row: Array<string>, index: int): int => index,
                (row: Array<string>, index: int): void => {
                    const fill = cellFill ?? (index % 2 == 1 ? theme.surfaceAlt : theme.background)
                    RevealFrom(index + 1, RevealDirection.Up) {
                        TableRow(row, theme.textPrimary, fill, false, size, cellFill != undefined, columnWidths)
                    }
                })
        }
    }, subtitle, section)
}

@memo
function TableRow(cells: Array<string>, textColor: Color, fill: Color, header: boolean, size: int, solidCells: boolean, columnWidths: Array<int>): void {
    const theme = currentSlideTheme()
    if (solidCells) {
        // PowerPoint color-block tables paint one solid band per row: the fill
        // lives on the row (so it stays uniform no matter how the texts wrap)
        // and columns are equal-width wrapping texts, like the source deck.
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: fill,
            // A rule on a filled cell takes the page colour: the fill is
            // `textPrimary`, so the page is the one surface guaranteed to read
            // against it in both brightnesses.
            stroke: stroke(1, theme.background),
            alignment: Alignment.LeftCenter,
            padding: indents(4, 3),
        }) {
            Row({
                contentGap: 12,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                RepeatByArray(cells, (cell: string, index: int): int => index,
                    (cell: string, index: int): void => {
                        // A Text with a bare `width:` does not wrap (it measures
                        // unwrapped and crops); the fixed column lives on a
                        // Container and the Text stretches inside it.
                        if (index < columnWidths.length && index < cells.length - 1) {
                            Container({
                                width: columnWidths[index],
                                heightPolicy: SizePolicy.Wrapped,
                            }) {
                                Text(cell, { fontSize: size, color: textColor, fontFamily: theme.fontFamily, fontStyle: header ? FontStyle.BOLD : FontStyle.NORMAL, widthPolicy: SizePolicy.Stretched })
                            }
                        } else {
                            Text(cell, { fontSize: size, color: textColor, fontFamily: theme.fontFamily, fontStyle: header ? FontStyle.BOLD : FontStyle.NORMAL, widthPolicy: SizePolicy.Stretched })
                        }
                    })
            }
        }
    } else {
        // The default dense table: hairline cells, all rows stretching to
        // divide the slide height equally.
        Row({
            contentGap: 1,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            RepeatByArray(cells, (cell: string, index: int): int => index,
                (cell: string, index: int): void => {
                    Container({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        backgroundColor: fill,
                        stroke: stroke(1, theme.surfaceBorder),
                        alignment: Alignment.LeftCenter,
                        padding: indents(4, 2),
                    }) {
                        Text(cell, { fontSize: size, color: textColor, fontFamily: theme.fontFamily, horizontalAlignment: HorizontalAlignment.Start })
                    }
                })
        }
    }
}

/** One numbered item — an accent circle numeral over a title and body lines. */
export interface NumberedPoint {
    title: string
    /** Body line(s) at caption size; `\n` splits lines, 【…】 runs render in the accent color. */
    body: string
    /**
     * Colourful mark for the step, drawn by [MultiColorIcon] on the title line.
     * Layers paint in array order, so a tile and its glyph stack in one box.
     */
    // @SuppressWarnings("optional-interface-property")
    iconLayers?: Array<IconColorLayer>
}

@memo
function NumberedPointPanel(index: int, point: NumberedPoint, titleSize: int, bodySize: int): void {
    const theme = currentSlideTheme()
    const bodyLines = point.body.split("\n")
    // Borderless like the source grammar: the numeral circle + text stand
    // alone (PowerPoint's issue boxes draw no outline).
    Column({
        contentGap: 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        // The numeral rides in the title's row rather than beside the whole
        // block. A Row centres it on the title's line, and that line is the same
        // height in every item — whereas a numeral placed beside a block which
        // grows with the body is centred against that block, so a three-line
        // item's numeral sits lower than a two-line neighbour's.
        Row({
            contentGap: 10,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({
                width: 24,
                height: 24,
                backgroundColor: theme.accent,
                corners: RoundedCorners.dp(12),
                alignment: Alignment.Center,
            }) {
                Text(`${index + 1}`, { fontSize: theme.captionSize, color: theme.onAccent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            }
            // Stretched, so the heading fills the text column and lays out from
            // its start edge. Left to hug, it is placed by an alignment of its
            // own and centres over a body that wraps left — the same trap
            // [DenseText] documents for bullets.
            Text(point.title, {
                fontSize: titleSize > 0 ? titleSize : theme.subtitleSize,
                color: theme.textPrimary,
                fontFamily: theme.fontFamily,
                fontStyle: FontStyle.BOLD,
                widthPolicy: SizePolicy.Stretched,
            })
        }
        // The body hangs under the title, clearing the numeral (24) and its gap
        // (10) so it keeps the same left edge as the heading.
        Column({
            contentGap: 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
            padding: indents(34, 0, 0, 0),
        }) {
            RepeatByArray(bodyLines, (line: string, lineIndex: int): int => lineIndex,
                (line: string, lineIndex: int): void => {
                    HighlightedText(line, bodySize > 0 ? bodySize : theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            // The mark sits under the copy rather than ahead of it: a leading
            // icon pushes the heading off the step's own left edge, and the
            // numeral already carries the position in the list. The spacer takes
            // the panel's slack, which is what puts every step's mark in a row
            // on one line when their bodies run to different depths.
            if ((point.iconLayers?.length ?? 0) > 0) {
                MultiColorIcon(NUMBERED_MARK_SIZE, point.iconLayers!)
            }
        }
    }
}

/**
 * A vertical stack of numbered points — the red-circle-numeral issue and step
 * lists of Chinese corporate decks. Each item is an accent numeral circle over
 * a bold title and a wrapping caption body with 【…】 emphasis; no card chrome.
 */
@memo
export function NumberedPoints(points: Array<NumberedPoint>, titleSize: int = 0, bodySize: int = 0, columns: int = 1): void {
    if (columns <= 1) {
        Column({
            contentGap: 4,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(points, (point: NumberedPoint, index: int): int => index,
                (point: NumberedPoint, index: int): void => {
                    NumberedPointPanel(index, point, titleSize, bodySize)
                })
        }
    } else {
        const cols = columns
        const rowCount = Math.ceil(points.length.toFloat() / cols.toFloat()).toInt()
        Column({
            contentGap: 4,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatWithKey(rowCount, (row: int): int => row,
                (row: int): void => {
                    Row({
                        contentGap: 8,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        // Panels in a row differ in height by their body line
                        // count; centring them sinks the short ones and with
                        // them their headings. Align the tops.
                        verticalAlignment: VerticalAlignment.Top,
                    }) {
                        RepeatWithKey(cols, (col: int): int => row * cols + col,
                            (col: int): void => {
                                const index = row * cols + col
                                if (index < points.length) {
                                    // Top-pinned like DenseColumns: self-alignment defaults
                                    // to Center, so a short cell would float to the middle of
                                    // its taller row-mate instead of sharing a top line.
                                    Container({
                                        widthPolicy: SizePolicy.Stretched,
                                        heightPolicy: SizePolicy.Wrapped,
                                        // The Row stretches this wrapper to the row's
                                        // height; without an explicit Top the panel
                                        // inside is centred in a box taller than
                                        // itself, so a 2-line item's heading sits
                                        // ~11px below a 3-line neighbour's.
                                        verticalAlignment: VerticalAlignment.Top,
                                    }) {
                                        NumberedPointPanel(index, points[index], titleSize, bodySize)
                                    }
                                }
                            })
                    }
                })
        }
    }
}

// ── Newspaper band primitives ────────────────────────────────────────────────
// The body-level widgets of a dense "newspaper" deck: a body column of bands,
// articles, figures, note cards, and side-by-side columns. Promoted verbatim
// from demo/miniapps.ets so a dense deck starts at slide content instead of
// re-deriving layout rules (footer clearance, top-pinned columns).

/**
 * A stacked dense body: a column of bands (articles, figures, grids) filling
 * the slide under a [DenseSlide] masthead. Reserves one gap of bottom
 * clearance — the deck footer overlays the bottom gutter, so a body that
 * fills its box would otherwise land its last line hard against the footer
 * hairline. The structural fix for the most common dense-deck overflow.
 */
@memo
export function DenseBody(content: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap * 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        padding: indents(0, 0, 0, theme.gap),
    }) {
        content()
    }
}

/** One 【…】 body line at caption size in the secondary color. */
@memo
export function DenseLine(text: string): void {
    const theme = currentSlideTheme()
    HighlightedText(text, theme.captionSize, theme.textSecondary, HighlightedTextMode.Line)
}

/** A dense "article": a bold headline over several 【…】 body lines. */
@memo
export function DenseArticle(label: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    DenseSection(label, (): void => {
        Column({ contentGap: theme.gap / 2, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            RepeatByArray(lines, (line: string, index: int): int => index,
                (line: string, index: int): void => { DenseLine(line) })
        }
    })
}

/**
 * A two-column band: two cells side by side at their intrinsic height. Both
 * cells are pinned to the top — the Row hands a cell the full row height as
 * its slot and vertical self-alignment defaults to Center, so a shorter cell
 * would otherwise float to the middle of its taller neighbour instead of
 * sharing a top line (labels, rules and first lines must align).
 */
@memo
export function DenseColumns(left: @memo()() => void, right: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) { left() }
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) { right() }
        }
    }
}

/**
 * A dense "figure": a caption over a hairline and an art region that fills
 * the remaining height — the standard frame for a [Diagram], [DiagramFigure],
 * chart or image.
 */
@memo
export function DenseFigure(caption: string, art: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Text(caption, { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
        // The art region carries its own ground. A diagram draws onto a canvas
        // that may be transparent or opaque depending on its theme, and a
        // transparent one lets whatever is behind the slide (the player's
        // ground) read as the figure's background — a black panel around a
        // white drawing, with the canvas edge as a hard line across it.
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: theme.background,
        }) {
            art()
        }
    }
}

/**
 * A prose card with the same chrome as [Code] (surface + hairline + radius),
 * for annotating a code block that sits beside it. Content is top-anchored so
 * it reads as a caption next to the code it explains.
 */
@memo
export function DenseNote(headline: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Column({ contentGap: theme.gap / 2, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            Text(headline, { fontSize: theme.subtitleSize, color: theme.accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            RepeatByArray(lines, (line: string, index: int): int => index,
                (line: string, index: int): void => { DenseLine(line) })
        }
    }
}

/**
 * Two code blocks side by side, each with its own language tag — the
 * comparison idiom (ts + md, model + behavior). Top-aligned so a shorter
 * block never floats to the vertical centre of its taller neighbour.
 */
@memo
export function CodeColumns(left: string, leftLang: string, right: string, rightLang: string): void {
    const theme = currentSlideTheme()
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
        Row({ contentGap: theme.gap, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) { Code(left, leftLang) }
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) { Code(right, rightLang) }
        }
    }
}

/**
 * A code block annotated by a [DenseNote]: code on the left, the note card
 * on the right — the "what am I looking at" band of a technical deck.
 */
@memo
export function CodeWithNotes(code: string, language: string, notesTitle: string, notes: Array<string>): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: theme.gap * 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) { Code(code, language) }
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) {
            DenseNote(notesTitle, notes)
        }
    }
}
