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
import { Color, Markdown, TileCard, TileCardArea } from "arktsx.ui"
import { readFileSync } from "arktsx.io"
import {
    Column,
    Container,
    CoverSlide,
    currentSlideTheme,
    deckOf,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    DenseTable,
    Diagram,
    diagramTheme,
    FontStyle,
    getGraspProxyEnv,
    PresoDeck,
    RoundedCorners,
    Row,
    runPresentationCli,
    slideOf,
    SizePolicy,
    SLIDE_WIDE,
    SlideTransitionKind,
    stroke,
    Text,
    TextGrid,
    VerticalAlignment,
} from "../lib/index"

// A dense deck presenting the TileCard framework component: card chrome over an
// AdaptiveGrid, tiles that span adjacent cells, and responsive reflow across
// phone / tablet form factors. One slide hosts the component live; the
// screenshots (the standalone demo app, captured today) show the same card
// reflowing across the two form-factor windows.

// ── Source snippets ─────────────────────────────────────────────────────────

// The deck reads the real sources so the code slides never drift from the
// framework. Both files resolve relative to the preso package (cwd = arktsx/preso).
const TILE_CARD_SOURCE: string = readFileSync("../framework/lib/components/tileCard.ets")
const TILE_CARD_DEMO_SOURCE: string = readFileSync("../demo/lib/tilecard-main.ets")

/** 1-indexed, inclusive line range of [source]. */
function sliceLines(source: string, from: int, to: int): string {
    return source.split("\n").slice(from - 1, to).join("\n")
}

// The demo app's mosaic — the canonical usage example.
const TILE_CARD_USAGE_SOURCE: string = sliceLines(TILE_CARD_DEMO_SOURCE, 73, 94)

// The key mechanism: the AdaptiveGrid + context-local write, the area's read
// back, and the minHeight formula that keeps rows regular.
const TILE_CARD_MECHANISM_SOURCE: string =
    sliceLines(TILE_CARD_SOURCE, 83, 87) + "\n" +
    sliceLines(TILE_CARD_SOURCE, 89, 92) + "\n        // ...\n" +
    sliceLines(TILE_CARD_SOURCE, 112, 114) + "\n    // ...\n" +
    sliceLines(TILE_CARD_SOURCE, 153, 153)

const MECHANISM_DIAGRAM: string = `flowchart LR
    TC["TileCard"] -->|wraps| AG["AdaptiveGrid"]
    TC -->|"provides cellLayout"| Area["TileCardArea"]
    AG -->|"minCellWidth drives columns"| Reflow["responsive reflow"]
    Area -->|"minHeight = span x cell + gaps"| GI["GridItem"]`

// ── Shared pieces ───────────────────────────────────────────────────────────

/** A fenced ```ts block through the framework Markdown renderer (syntax-highlighted). */
@memo
function TsCode(source: string, codeFontSize: int, background: Color): void {
    Markdown("```ts\n" + source + "\n```", { codeFontSize: codeFontSize, codeBackgroundColor: background })
}

/** A caption over a stretched art region — gives [Diagram] the bounded height it needs. */
@memo
function Figure(caption: string, art: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Text(caption, { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            art()
        }
    }
}

// ── Slides ──────────────────────────────────────────────────────────────────

@memo
function Cover(): void {
    CoverSlide("TileCard", "A regular, reflowing mosaic card for ArkTS", "framework component · @arktsx/ui")
}

@memo
function Overview(): void {
    const theme = currentSlideTheme()
    DenseSlide("What it is", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Row({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                contentVerticalAlignment: VerticalAlignment.Top,
            }) {
                LiveTileCard(220, "220 px · 2 columns")
                LiveTileCard(330, "330 px · 3 columns")
                LiveTileCard(400, "400 px · 4 columns")
            }
            TextGrid([
                { title: "Card chrome", items: ["White card wrapping an 【AdaptiveGrid】", "Rounded corners, stroke, padding", "Defaults mirror the existing Card"] },
                { title: "TileCardArea", items: ["A GridItem spanning 【columnSpan × rowSpan】", "Adjacent cells, placed 【first-fit】", "Tiles never overlap"] },
                { title: "Responsive", items: ["【minCellWidth】 drives the column count", "Columns adapt to window width", "Reflow comes free from AdaptiveGrid"] },
            ], 3)
        }
    }, "card chrome over an AdaptiveGrid, tiles that span cells — live at three widths", "01")
}

@memo
function Api(): void {
    const theme = currentSlideTheme()
    DenseSlide("The API", (): void => {
        DenseSection("tilecard-main.ets · the demo mosaic", (): void => {
            TsCode(TILE_CARD_USAGE_SOURCE, 16, theme.surface)
        })
    }, "one call wraps the card; each area occupies a span of cells", "02")
}

@memo
function Properties(): void {
    DenseTable("TileCardStyle & TileCardAreaOptions",
        ["Type", "Property", "Default", "Meaning"],
        [
            ["TileCardStyle", "minCellWidth", "100", "Base cell width — drives column count"],
            ["TileCardStyle", "cellHeight", "minCellWidth", "Base row height (square cells)"],
            ["TileCardStyle", "columnsGap", "8", "Horizontal gap between columns"],
            ["TileCardStyle", "rowsGap", "8", "Vertical gap between rows"],
            ["TileCardAreaOptions", "columnSpan", "1", "Columns the tile occupies"],
            ["TileCardAreaOptions", "rowSpan", "1", "Rows the tile occupies"],
        ], "TileCardStyle extends Style, so the full card-chrome surface is available too", "03")
}

@memo
function Mechanism(): void {
    // The slide is mostly diagram and the fit-scale amplifies everything, so
    // the arrow annotations drop further below node text than the preso default.
    const diagramStyle = diagramTheme(currentSlideTheme())
    diagramStyle.edgeLabelScale = 0.3f
    DenseSlide("How it works", (): void => {
        Figure("Context-local cellLayout", (): void => {
            Diagram(MECHANISM_DIAGRAM, diagramStyle)
        })
    }, "a context-local carries cell geometry down to every area", "04")
}

@memo
function Source(): void {
    const theme = currentSlideTheme()
    DenseSlide("The source", (): void => {
        DenseSection("tileCard.ets · the regular-grid mechanism", (): void => {
            TsCode(TILE_CARD_MECHANISM_SOURCE, 17, theme.surface)
        })
    }, "minHeight = rowSpan × cellHeight + (rowSpan − 1) × rowsGap — in the source", "05")
}

/** The demo mosaic at a fixed width — comparing widths makes the reflow visible. */
@memo
function LiveTileCard(cardWidth: int, label: string): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(label, { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        Container({
            width: cardWidth.toDouble(),
            heightPolicy: SizePolicy.Wrapped,
            stroke: stroke(1, theme.surfaceBorder),
            corners: RoundedCorners.dp(theme.radius),
        }) {
            TileCard({
                minCellWidth: 72,
                cellHeight: 72,
                columnsGap: 6,
                rowsGap: 6,
            }) {
                TileCardArea({ columnSpan: 2, rowSpan: 2 }, { backgroundColor: Color.rgb(70, 130, 180) }) {
                    Text("Hero", { fontSize: 18, fontStyle: FontStyle.BOLD, color: Color.White })
                }
                TileCardArea({}, { backgroundColor: Color.rgb(200, 210, 225) }) {
                    Text("A", { fontSize: 14, color: Color.DarkSlateGray })
                }
                TileCardArea({}, { backgroundColor: Color.rgb(150, 200, 170) }) {
                    Text("B", { fontSize: 14, color: Color.DarkSlateGray })
                }
                TileCardArea({ columnSpan: 2 }, { backgroundColor: Color.rgb(240, 200, 130) }) {
                    Text("Footer", { fontSize: 14, color: Color.DarkSlateGray })
                }
            }
        }
    }
}

@memo
function Files(): void {
    DenseTable("Where it lives",
        ["Piece", "Location"],
        [
            ["Component", "arktsx/framework/lib/components/tileCard.ets"],
            ["Re-export", "arktsx/framework/lib/components/index.ets"],
            ["Demo app", "arktsx/demo/lib/tilecard-main.ets · run:tilecard"],
            ["Docs", "docs/second-brain/20_UI_Framework/TileCard.md"],
        ], "the component, its re-export, a standalone demo, and the second-brain note", "06")
}

@memo
function Close(): void {
    CoverSlide("One card, every form factor", "Regular cells, first-fit placement, free reflow", "TileCard · arktsx.ui")
}

const tileCardDeck: PresoDeck = deckOf("TileCard", [
    slideOf("cover", "TileCard", Cover, 0,
        "TileCard — a card container that lays its child tiles on a regular grid, and reflows across form factors."),
    slideOf("overview", "What it is", Overview, 0,
        "The component live at three widths, then the three ideas: card chrome, tiled areas, and reflow that comes free from the AdaptiveGrid primitive."),
    slideOf("api", "The API", Api, 0,
        "One call wraps the card; each TileCardArea occupies a span of adjacent cells. This exact code drives the demo app."),
    slideOf("properties", "Properties", Properties, 0,
        "TileCardStyle extends Style, so the full card-chrome surface — background, corners, stroke, padding — is available too."),
    slideOf("mechanism", "How it works", Mechanism, 0,
        "TileCard wraps an AdaptiveGrid, and pushes cellHeight and rowsGap down through a context-local that each area reads."),
    slideOf("source", "The source", Source, 0,
        "The key line from tileCard.ets: minHeight equals rowSpan times cellHeight plus the gaps, so rows stay regular on both axes."),
    slideOf("files", "Where it lives", Files, 0,
        "The component, its re-export, a standalone demo app, and the second-brain note."),
    slideOf("close", "One card, every form factor", Close, 0,
        "TileCard — a regular, reflowing mosaic card, shipped as a first-class framework component."),
], SLIDE_WIDE, { brand: "arktsx.ui", label: "TileCard" })

export function main(): void {
    runPresentationCli(tileCardDeck, {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Zoom,
        transitionDurationMs: 450,
        graspUrl: getGraspProxyEnv() ?? "arkts-tilecard@localhost:4001",
    })
}
