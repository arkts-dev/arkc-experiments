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
import { MutableState, rememberMutableState, RunEffect } from "arkui.incremental.runtime"
import { FontStyle, ParagraphBuilder, ParagraphStyle, Platform, PointerEvent, TextStyle } from "arktsx.graphics"
import { makeFontCollection } from "arktsx.diagram"
import { registerGav1Backend } from "arktsx.video-codec-gav1"
import {
    bareSlideOf,
    Chart,
    ChartType,
    Color,
    Column,
    Container,
    CoverSlide,
    currentSlideTheme,
    deckOf,
    AnimatedGraph,
    DenseFigure,
    DenseFlow,
    DenseOrgSlide,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    Diagram,
    diagramTheme,
    Direction as GraphDirection,
    GraphLink,
    GraphNode,
    HighlightedText, HighlightedTextMode,
    IconColorLayer,
    Image,
    ImageFit,
    getGraspProxyEnv,
    HorizontalAlignment,
    indents,
    OrgNode,
    PresoDeck,
    Alignment,
    PresentationOptions,
    requirePresoCursor,
    requirePresoSlideIndex,
    requirePresoVideoAutoplay,
    RenderedPageSlide,
    RoundedCorners,
    Row,
    runPresentationCli,
    SizePolicy,
    MultiColorIcon,
    NumberedPoints,
    OrgChart,
    StatChip,
    TextGrid,
    Table,
    SlideFigure,
    SlideImage,
    slideOf,
    SLIDE_WIDE,
    SlideTheme,
    SlideTransitionKind,
    rememberSharedVideoState,
    rememberSlideExitState,
    stroke,
    Text,
    TextAlignment,
    VerticalAlignment,
    VideoPlayer,
    VideoViewState,
    ZStack,
} from "../lib/index"

/**
 * What is already moving in 2026, as four lines rather than four promises —
 * each one has a working surface behind it, described in full later in the deck.
 */
@memo
function ProgressSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Progress in 2026", (): void => {
        // Same shape as Delivered in 2025: one heading over one table, so the
        // two slides read as the same register — what shipped, then what is
        // shipping. Rows run in the order the deck covers them later: the
        // playground and SkyFlow, then the generative-UI pair.
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Key technologies in flight for 2026", (): void => {
                Table(["In flight", "Measured result"], [
                    ["ArkUI Web playground", "user code to a rendered screenshot in under 3 s, with no SDK and no device"],
                    ["SkyFlow effect for ArkUI", "6 avoidance strategies chosen per component; a patent application is filed"],
                    ["Streamed generative UI", "Tersel against raw A2UI JSON: 23k tokens against 105k, 3.18 s against 28.74 s"],
                    ["Automated UI beauty assessor and improver", "12 axes over 4 layers and 3 dialects, one directive per finding"],
                ])
            })
        }
    }, "Four lines already in flight, each with a working surface", "成果", "02")
}

/**
 * The UI report's team slide, rebuilt on the org-chart scaffold.
 *
 * The source deck carries the team as a "Key People / Key Expertise" table with
 * no reporting lines drawn; "semantically" it is the team tree below — Nikolay
 * leads, the three Alexanders report to him, and Ma Xuchu (LR) sits beside him
 * as a peer who coordinates with headquarters rather than under him. Personnel
 * ids in the source are dropped: they are not structure.
 */

/** The deck's design space, for sizing a full-screen clip to its own aspect. */
const DESIGN_W: int = 1280
const DESIGN_H: int = 720
const MARK_TILE: string = "M9 1h30a8 8 0 0 1 8 8v30a8 8 0 0 1-8 8H9a8 8 0 0 1-8-8V9a8 8 0 0 1 8-8z"

/**
 * The team's mark for the org chart's root card: a tile over three bars, each
 * shorter than the one above it — the layer stack the team builds. Drawn as
 * static SVG path layers rather than the framework's animated-SVG renderer:
 * an animated mark is a canvas, the org chart draws its cards into the slide's
 * own composition, and a canvas inside one keeps its first frame and no more —
 * so the mark would read as an empty box the size of the tile. Path layers go
 * through the image pipeline instead and actually show up.
 */
@memo
function frameworkMark(theme: SlideTheme): Array<IconColorLayer> {
    return [
        { path: MARK_TILE, color: theme.onAccent.withAlpha(46) },
        { path: "M12 13h24v4.5H12z", color: theme.onAccent },
        { path: "M12 21.5h17v4.5H12z", color: theme.onAccent },
        { path: "M12 30h11v4.5H12z", color: theme.onAccent },
    ]
}

/** The team tree. Built per render because the root's mark carries the theme's ink. */
@memo
function teamOf(theme: SlideTheme): OrgNode {
    return {
    name: "UI Framework Team",
    role: "Technical direction",
    kind: "lead",
    metric: "26 people",
    mark: frameworkMark(theme),
    children: [
        {
            name: "Nikolay Igotti",
            role: "Team Lead",
            abbr: "E20",
            photo: "demo/team/nikolay-igotti.png",
            children: [
                { name: "Gorshenev Alexander", role: "Tech Lead", abbr: "E19", photo: "demo/team/gorshenev-alexander.jpeg" },
                { name: "Zakalyukin Alexander", role: "Principal Engineer", abbr: "PE18", photo: "demo/team/zakalyukin-alexander.jpeg" },
                { name: "Semenov Aleksandr", role: "Principal Engineer", abbr: "PE18", photo: "demo/team/semenov-aleksandr.jpg" },
            ],
        },
        // A peer of the team lead, not one of his reports: HQ coordination sits
        // beside the delivery line rather than under it.
        { name: "Ma Xuchu", role: "HQ coordination", abbr: "LR", photo: "demo/team/ma-xuchu.jpeg" },
    ],
    }
}

// ── Slides ──────────────────────────────────────────────────────────────────

@memo
function GqCover(): void {
    // The reporting unit rides the kicker, above the title, where a corporate
    // cover puts it. The presenters stay on the title block rather than moving
    // to `attribution`: that slot is a brand-cover composition which drops the
    // accent bar and pins the block to the top edge, leaving the middle empty.
    CoverSlide(
        "UI Framework team report",
        "Business report · Igotti Nikolay · Ma Xuchu · 2026.09.23",
        "OS Labs, LRI")
}

/**
 * One of the team's core directions: an index, the area, the evidence for it,
 * the figure that carries it, and the icon that stands for it.
 *
 * The icons are drawn as stacked SVG layers rather than a single path, so each
 * direction gets a figure in the deck's own palette (brand red, ink blue,
 * green, amber) instead of one flat glyph — `MultiColorIcon` fits every layer
 * through one shared transform, so the layers keep their relative positions.
 */
class Direction {
    readonly index: string
    readonly title: string
    readonly lines: Array<string>
    readonly metric: string
    readonly icon: Array<IconColorLayer>

    constructor(index: string, title: string, lines: Array<string>, metric: string, icon: Array<IconColorLayer>) {
        this.index = index
        this.title = title
        this.lines = lines
        this.metric = metric
        this.icon = icon
    }
}

/** The icon backdrop every direction shares, so the four glyphs come out one size. */
function iconBackdrop(tint: Color): IconColorLayer {
    return { path: "M1 1h22v22H1z", color: tint }
}

/** A panel of prompt lines with a spark over it — generated UI. */
function generativeIcon(tint: Color, ink: Color, muted: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M5 7.5h9v1.7H5z", color: muted },
        { path: "M5 12h6v1.7H5z", color: muted },
        { path: "M5 16.5h11v1.7H5z", color: muted },
        { path: "M16.6 2.4l1.5 3.9 3.9 1.5-3.9 1.5-1.5 3.9-1.5-3.9L11.2 7.8l3.9-1.5z", color: tint },
    ]
}

/** A root node over two children — orchestration. */
function orchestrationIcon(tint: Color, green: Color, amber: Color, muted: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M11.2 4h1.6v7h-1.6z", color: muted },
        { path: "M6 10.4h12v1.6H6z", color: muted },
        { path: "M5.2 11.2h1.6v3.6H5.2z", color: muted },
        { path: "M17.2 11.2h1.6v3.6h-1.6z", color: muted },
        { path: "M12 1.4a2.7 2.7 0 1 0 0 5.4 2.7 2.7 0 1 0 0-5.4z", color: tint },
        { path: "M6 14.8a2.7 2.7 0 1 0 0 5.4 2.7 2.7 0 1 0 0-5.4z", color: green },
        { path: "M18 14.8a2.7 2.7 0 1 0 0 5.4 2.7 2.7 0 1 0 0-5.4z", color: amber },
    ]
}

/** Rising bars — engine performance. */
function performanceIcon(tint: Color, green: Color, amber: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M4.6 14.4h3.4v5.6H4.6z", color: green },
        { path: "M10.3 10.2h3.4v9.8h-3.4z", color: amber },
        { path: "M16 5.6h3.4v14.4H16z", color: tint },
    ]
}

/** A chip with its pins — the agentic framework. */
function agenticIcon(tint: Color, ink: Color, surface: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M5.4 5.4h13.2v13.2H5.4z", color: ink },
        { path: "M8.4 8.4h7.2v7.2H8.4z", color: surface },
        { path: "M9.6 10.6h4.8v1.5H9.6z", color: tint },
        { path: "M9.6 13.4h2.8v1.5H9.6z", color: tint },
        { path: "M2.4 9.2h2.6v1.7H2.4z", color: ink },
        { path: "M2.4 13.1h2.6v1.7H2.4z", color: ink },
        { path: "M19 9.2h2.6v1.7H19z", color: ink },
        { path: "M19 13.1h2.6v1.7H19z", color: ink },
    ]
}

/**
 * The four directions with the evidence each rests on, taken from the report's
 * own research slides: the kernel-scheduler frame audit (ACE engine
 * performance), Tersel and the prompt tree (Generative UI), Haus parallel
 * execution (UI orchestration), and the N+2 agent-loop metrics (Workflow for
 * agentic OS). Built per render because the icons carry the deck's palette.
 */
@memo
function directionsOf(theme: SlideTheme): Array<Direction> {
    // seriesColors: 0 brand accent, 1 success green, 3 info blue, 4 warning amber.
    const green = theme.seriesColors[1]
    const ink = theme.accentAlt
    const amber = theme.seriesColors[4]
    return [
        new Direction("01", "Generative UI", [
            "Tersel DSL: 【↓4.5×】 tokens vs direct JSON",
            "Stream-native, 【skeleton first】, no batch",
            "【Tree of prompts】: parent-first, streamed sub-agents",
            "Renderer is ours: 【parser → surfaces】",
            "One catalog per host — 63 components on the billboard",
            "【Interactive A2UI cards】 — games on the launcher, zero runtime tokens",
        ], "plan in Strengthen Foundation 3.0", generativeIcon(theme.accent, ink, theme.textMuted)),
        new Direction("02", "ArkUI optimizations", [
            "UI prediction for the 【kernel scheduler】",
            "Mate 80 Pro audit: 【repairable】 frame share",
            "Junk-1: 【951】 frames, 【17.26%】 repairable",
            "Prediction lands 【before the frame starts】",
            "Repairing it recovers 【~1 frame in 6】",
        ], "plan in Strengthen Foundation 3.0", performanceIcon(green, green, amber)),
        new Direction("03", "UI orchestration", [
            "Haus parallel: 【3.2×】 faster completion",
            "Sub-agent 【DAG】: weather → hotel → flight",
            "First result in 【1s】, UI complete in 【5s】",
            "The agent 【authors a build script】, not tool calls",
            "A daemon 【evaluates it】 concurrently",
        ], "parallel, not serial", orchestrationIcon(ink, green, amber, theme.textMuted)),
        new Direction("04", "Workflow for agentic OS", [
            "Ultimate metrics: 【time to market】 and 【cost】",
            "N+2: the 【agent loop】 measured end to end",
            "【Incremental】 build, 【tokens per task】 paid",
            "Target: first frame 【2–5s → 300–500ms】",
            "Interactive 【5–15s → 3–8s】; calls 【1–3 → 3–10】",
        ], "research", agenticIcon(amber, ink, theme.surface)),
    ]
}

/** Icon box, and the title block's height — the block is fixed so the rules under it line up across the four pillars. */
const DIRECTION_ICON_SIZE: int = 40
/** Pillar row height: tall enough for four lines of evidence plus the footer, short enough not to leave the body empty. */
/**
 * Row height for the four pillars. Sized to the tallest pillar's content (the
 * six-line Generative UI card) plus its padding — the inner column hugs it, so
 * a row shorter than the copy overflows the card and presses its footer figure
 * past the bottom padding, and one much taller pushes the row past the slide body.
 */
const DIRECTION_ROW_HEIGHT: int = 532
/**
 * Extra right inset on a pillar's content. The emphasis runs lay out as one
 * TextFragment paragraph, which can end a line a few pixels past the box; the
 * inset keeps the evidence lines inside it.
 */
const DIRECTION_TEXT_INSET: int = 12
const DIRECTION_TITLE_LINES: int = 2

/**
 * Width of `text` as one non-wrapping bold line at `size`, measured with the
 * same paragraph engine that paints it (the CardMeasure trick from
 * lib/orgChart.ets) — the only honest way to know before layout whether a
 * footer figure fits its pillar.
 */
function metricLineWidth(text: string, size: int): int {
    const fontCollection = makeFontCollection()
    const style = TextStyle.make()
    style.setFontFamilies(Platform.defaultFontFamilies)
    style.setFontSize(size.toFloat())
    style.setFontStyle(FontStyle.BOLD)
    const builder = ParagraphBuilder.make(ParagraphStyle.make(), fontCollection)
    const paragraph = builder.pushStyle(style).addText(text).popStyle().build()
    builder.close()
    paragraph.layout(SLIDE_WIDE.width.toFloat())
    const width = Math.ceil(paragraph.getMaxIntrinsicWidth()).toInt()
    paragraph.close()
    style.close()
    // The font collection is left open, as CardMeasure does: closing it
    // invalidates the shared native font state and nulls later renders.
    return width
}

/**
 * Largest size at or below `base` that keeps `text` on one line in `width` —
 * the plan figures ("plan in Strengthen Foundation 3.0") outrun the pillar at
 * captionSize, and a wrapped footer breaks the row's shared baseline.
 */
function fittedMetricSize(text: string, base: int, width: int): int {
    let size = base
    while (size > base * 3 / 4 && metricLineWidth(text, size) > width) {
        size -= 1
    }
    return size
}

/**
 * One pillar of the directions diagram — a dense cell's chrome with a colourful
 * icon head, the area's evidence, and the figure pinned to its foot so all four
 * read across.
 */
@memo
function DirectionPillar(direction: Direction): void {
    const theme = currentSlideTheme()
    const titleBlock = Math.ceil(theme.subtitleSize.toFloat() * 1.5f * DIRECTION_TITLE_LINES.toFloat()).toInt()
    // The footer figure shares the pillar's text width, derived as the row
    // layout derives it: body less three gaps over four pillars, less the
    // pillar's own padding (left gap, right gap + text inset).
    const metricWidth = (SLIDE_WIDE.width - 2 * theme.gutter - 3 * (theme.gap / 2)) / 4
        - theme.gap - (theme.gap + DIRECTION_TEXT_INSET)
    const metricSize = fittedMetricSize(direction.metric, theme.captionSize, metricWidth)
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap, theme.gap, theme.gap + DIRECTION_TEXT_INSET, theme.gap),
    }) {
        Column({
            contentGap: theme.gap / 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            Row({
                contentGap: theme.gap / 2,
                verticalAlignment: VerticalAlignment.Center,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                MultiColorIcon(DIRECTION_ICON_SIZE, direction.icon)
                Text(direction.index, {
                    fontSize: theme.titleSize,
                    color: theme.textMuted,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                })
            }
            // A fixed block, not a wrapped line: pillars whose titles take one
            // line and pillars whose titles take two would otherwise put their
            // rules at different heights.
            Container({
                widthPolicy: SizePolicy.Stretched,
                height: titleBlock,
            }) {
                Text(direction.title, {
                    fontSize: theme.subtitleSize,
                    color: theme.textPrimary,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    widthPolicy: SizePolicy.Stretched,
                })
            }
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.accent })
            RepeatByArray(direction.lines, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    HighlightedText(line, theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            // Slack collects above the figure, so all four footers line up.
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
            Text(direction.metric, {
                fontSize: metricSize,
                color: theme.accent,
                fontFamily: theme.fontFamily,
                fontStyle: FontStyle.BOLD,
                widthPolicy: SizePolicy.Stretched,
                textAlign: TextAlignment.End,
            })
        }
    }
}

/** The team's core directions as four equal pillars — what the team is aiming at, next to the evidence each aim rests on. */
@memo
function DirectionsSlide(): void {
    const theme = currentSlideTheme()
    const directions = directionsOf(theme)
    DenseSlide("Core directions", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            Row({
                contentGap: theme.gap / 2,
                widthPolicy: SizePolicy.Stretched,
                height: DIRECTION_ROW_HEIGHT,
            }) {
                RepeatByArray(directions, (direction: Direction, index: int): int => index,
                    (direction: Direction, index: int): void => {
                        DirectionPillar(direction)
                    })
            }
        }
    }, "UI Framework Team · research and plans for 2026", "方向", "02")
}

// ── Direction slides (03–06): the meat behind each pillar ───────────────────

/** Generative UI: the three-way trade-off Tersel resolves, and the principles it is built on. */
@memo
function GenerativeUiSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Three core principles", (): void => {
                NumberedPoints([
                    { title: "Parent-first", body: "Parent first, child attaches later" },
                    { title: "Placeholder-first", body: "Placeholder first, async behind it" },
                    { title: "Offloading", body: "Load delegated to a 【sub-agent】" },
                ], 0, 0, 3)
            })
            Table(["Feature", "Tersel DSL", "Direct A2UI JSON"], [
                ["Token consumption", "23k", "105k"],
                ["Streaming", "Native", "Batch needed"],
                ["Parent-child", "Top-down", "Define child first"],
                ["Type safety", "TS enum", "String"],
                ["Time needed", "3.18s", "28.74s"],
            ])
            DenseSection("What that buys, on the same screen", (): void => {
                HighlightedText(
                    "Read off the two columns above: 【4.6×】 fewer tokens (105k → 23k) and 【9×】 less time (28.74s → 3.18s) — which is the whole argument for a DSL over raw JSON.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Research 2026 · Tersel holds tokens, aesthetics and speed together", "方向", "03")
}

/**
 * The tree of prompts, drawn: one prompt per subtree, each generated on its own
 * and streamed into the slot the skeleton reserved for it.
 */
const TREE_OF_PROMPTS_DIAGRAM: string = `flowchart TD
    P["user prompt: build the Q3 dashboard"] --> S["skeleton pass: header + 3 marked slots"]
    subgraph S1["LLM session 1"]
        A1["sub-prompt: revenue chart"] --> A2["streams into its slot"]
    end
    subgraph S2["LLM session 2"]
        B1["sub-prompt: cost figures"] --> B2["streams into its slot"]
    end
    subgraph S3["LLM session 3"]
        C1["sub-prompt: detail table"] --> C2["streams into its slot"]
    end
    S --> A1
    S --> B1
    S --> C1
    classDef session1 fill:#FBECEC,stroke:#C4161D,strokeWidth:2
    classDef session2 fill:#EAF1FB,stroke:#0066CC,strokeWidth:2
    classDef session3 fill:#ECF6EC,stroke:#3F8F45,strokeWidth:2
    class A1,A2 session1
    class B1,B2 session2
    class C1,C2 session3`

/**
 * Generative UI, second half: how a large screen is actually generated, and how
 * its aesthetics are held (from the second brain — [[ToP-Genui]],
 * [[Streamed_Generation]], [[A2UI_Aesthetics_Scorecard]]).
 *
 * The tree is drawn rather than described: the point of the design is the
 * *shape* — one prompt per subtree, siblings independent of each other — and
 * that reads off a diagram at a glance where it takes a paragraph of prose.
 */
@memo
function TreeOfPromptsSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI · tree of prompts", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
            // Wider than the text column: the tree is wide and shallow, so the
            // fit-to-region scale is set by width — every pixel given here comes
            // back as a proportionally larger diagram.
            Container({
                width: 700,
                heightPolicy: SizePolicy.Stretched,
            }) {
                DenseFigure("Every subtree is its own prompt, generated in parallel", (): void => {
                    // Staggered build-up: the skeleton lands first and each
                    // subtree resolves after it, top-down — the diagram is
                    // animating the very thing the slide is about.
                    // Looping: the tree builds itself, holds, and builds again,
                    // so the slide shows the shape of the idea rather than a
                    // single frame of it.
                    Diagram(TREE_OF_PROMPTS_DIAGRAM, diagramTheme(theme),
                        { duration: 320, stagger: 110, edgeStagger: 70, loop: true, holdMs: 1800 })
                })
            }
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                DenseSection("One monolithic pass does not scale", (): void => {
                    HighlightedText(
                        "A single streaming pass emits one Tersel program statement by statement at 【~50 tok/s】: the last region cannot start until the first is done, and past 【~200 lines】 the error rate climbs steeply.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("What the tree changes", (): void => {
                    HighlightedText(
                        "Time to first structure falls to the skeleton's cost, and time to full paint to the 【deepest single subtree】 rather than the sum of all of them — the siblings above run at the same time, not in turn.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("The cost nobody budgets for", (): void => {
                    HighlightedText(
                        "N independent draws diverge — colour, spacing, density, terminology — and a naive fan-out produces a 【patchwork】. Structural inheritance removes the visual axis for free: the skeleton emits 【one theme】 at the root and subtrees may not emit their own, so palette, type and spacing are 【inherited data】 rather than N regenerated guesses. No agreement between the models is required.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            }
        }
        DenseSection("Sizing the fan-out", (): void => {
            HighlightedText(
                "The skeleton stays shallow on purpose: each subtree is 【one prompt with no dependency on its siblings】, writing into a slot reserved before it starts. That is what lets them run at once.",
                theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
        })
        }
    }, "Skeleton first, subtrees in parallel · the L0 layer is deterministic and under 5 ms", "方向", "04")
}

// ── Generative UI in production (the direction, landed) ─────────────────────
//
// The two 方向 slides above argue the mechanism; these show it already shipping.
// Every count below is read off the code, not the prose: the docs state a 90 s
// billboard poll default where the source says 60 s, and count the catalog as
// "21 signage components" when the registration adds 22 (21 + Scene) on top of
// preso's 41 — 63 nameable components in all. Nothing here carries a latency or
// token figure, because nothing in the repo has measured one.

/**
 * A demo recording, sized to its own aspect and captioned.
 *
 * `av1` is what the deck plays and `h264` what a PPTX embeds: preso decodes
 * only AV1, and PowerPoint embeds only H.264 reliably, so a recording handed to
 * both has to exist twice. `VideoPlayer` rather than `SlideVideo` because these
 * are demo recordings a presenter stops and restarts — it loads without
 * autoplaying and carries the play/pause bar.
 *
 * A phone recording is portrait, which caps how large it can be on a 16:9
 * slide: at the body's full height it is still only about a fifth of the slide
 * wide, so the copy beside it carries what the pixels cannot — the player's own
 * fill button is there for when the recording is the point.
 */
@memo
function DemoClip(av1: string, h264: string, width: int, height: int, caption: string,
    fill: MutableState<boolean>, state: VideoViewState): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        VideoPlayer(av1, width, height, { controls: true, loop: true, fill: fill, state: state }, h264)
        Text(caption, { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
    }
}

/**
 * The full-screen presentation of a clip, sized to the clip's own aspect.
 *
 * A recording is not necessarily 16:9 — the phone captures here are portrait —
 * and the player covers its box, so handing it the slide's 1280x720 crops a
 * portrait clip down to a wide strip of its middle. This letterboxes instead:
 * a panel taking the design height and whatever width the clip's aspect needs,
 * centred on black. The player still stretches (`fill` is what puts the exit
 * button on screen), but it now stretches inside a box that matches the clip.
 */
@memo
function FullscreenClip(av1: string, h264: string, width: int, height: int,
    fill: MutableState<boolean>, state: VideoViewState): void {
    // The size goes to the player, not to a wrapper: the player sets its own
    // explicit width and height alongside its stretched policies, so it keeps
    // the clip's declared size no matter what box it is put in — sizing a
    // container around it letterboxes nothing.
    const fit = Math.min(DESIGN_W.toFloat() / width.toFloat(), DESIGN_H.toFloat() / height.toFloat())
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: Color.Black,
        alignment: Alignment.Center,
    }) {
        VideoPlayer(av1, Math.round(width.toFloat() * fit).toInt(), Math.round(height.toFloat() * fit).toInt(),
            { fill: fill, loop: true, state: state }, h264)
    }
}

/**
 * A figure that opens to the whole slide when clicked — the still counterpart of
 * [FullscreenClip], so a reviewer can read a phone screenshot's detail without
 * leaving the deck or squinting at a 210px-wide thumbnail.
 */
@memo
function ClickableFigure(url: string, caption: string, width: int, height: int, fill: MutableState<boolean>): void {
    Container({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        // The player's root handler advances the slide on any click. Without
        // this the same click that opens the figure also moves to the next
        // slide, so the opened image is never seen.
        consumeEvents: true,
        onClick: (event: PointerEvent): void => {
            fill.value = true
        },
    }) {
        SlideFigure(url, caption, width, height)
    }
}

/**
 * That figure filling the slide, sized to its own aspect and centred on black —
 * the same fit arithmetic [FullscreenClip] uses, because a portrait screenshot
 * handed the 1280x720 box would be cropped to a strip of its middle. Click
 * anywhere to go back.
 */
@memo
function FullscreenFigure(url: string, width: int, height: int, fill: MutableState<boolean>): void {
    const fit = Math.min(DESIGN_W.toFloat() / width.toFloat(), DESIGN_H.toFloat() / height.toFloat())
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: Color.Black,
        alignment: Alignment.Center,
        // Same reason as [ClickableFigure]: closing must not also advance.
        consumeEvents: true,
        onClick: (event: PointerEvent): void => {
            fill.value = false
        },
    }) {
        SlideImage(url, Math.round(width.toFloat() * fit).toInt(), Math.round(height.toFloat() * fit).toInt())
    }
}

/**
 * Generative content: a screen whose entire payload — layout, figures, imagery —
 * is generated rather than authored. It happens to be a digital-signage client,
 * which is what makes it a fair test: nobody writes these slides by hand.
 */
/**
 * The clip's own button swaps the whole slide for the clip at full size.
 *
 * The swap is the mechanism, not a stretched panel: a `Stretched` child still
 * resolves against the box the slide laid out for it, so a clip can only fill
 * the screen if the slide stops rendering itself. Both players share one
 * `VideoViewState`, so the switch does not reload the codec.
 */
@memo
function BillboardDemoSlide(): void {
    const fill = rememberSlideExitState()
    const video = rememberSharedVideoState()
    if (fill.value) {
        FullscreenClip("demo/media/billboard-av1.mp4", "demo/media/billboard.mp4", 400, 225, fill, video)
    } else {
        BillboardDemoBody(fill, video)
    }
}

@memo
function BillboardDemoBody(fill: MutableState<boolean>, video: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative content", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("A 1920×1080 screen that writes its own content", (): void => {
                HighlightedText(
                    "The client connects to smarty and renders the streamed surface full-bleed — layout, figures and imagery all generated. Nine channels plus a deterministic feed: pressing a digit switches channel, and the channel 【is a prompt】, so the screen rewrites itself from that one sentence with nothing authored in advance.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            Row({
                contentGap: theme.gap,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Top,
            }) {
                DemoClip("demo/media/billboard-av1.mp4", "demo/media/billboard.mp4", 400, 225,
                    "Channel 2 · generated on the signage client", fill, video)
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: theme.gap / 2,
                    contentHorizontalAlignment: HorizontalAlignment.Start,
                }) {
                    DenseSection("What the generator is allowed to emit", (): void => {
                        Table(["Layer", "Components"], [
                            ["Signage", "22 — SlideCanvas, StatRow, Chart, Rotator, Scene"],
                            ["Preso vocabulary", "41 — slides, report blocks, tables, diagrams"],
                            ["· slide scaffolds", "16 — CoverSlide · BulletSlide · ReportSlide"],
                            ["Catalog", "63 — ohos.a2ui.billboard.catalog"],
                        ])
                    })
                }
            }
            DenseSection("Every slide is judged before it is shown", (): void => {
                NumberedPoints([
                    { title: "Up to 3 judge iterations", body: "per channel switch, on the server side" },
                    { title: "12 layout errors", body: "reported back per slide, with the offending box" },
                    { title: "Kiosk density", body: "display 120 · title 64 · body 28 · gutter 96" },
                ], 0, 0, 3)
            })
        }
    }, "Smarty signage · the JSON path, one generated slide per surface", "落地", "01")
}

/** Chat: the same generated UI, inline in a conversation, on a phone. */
@memo
function ChatDemoSlide(): void {
    const fill1 = rememberSlideExitState()
    const fill2 = rememberSlideExitState()
    const video1 = rememberSharedVideoState()
    const video2 = rememberSharedVideoState()
    if (fill1.value) {
        FullscreenClip("demo/media/racoons-av1.mp4", "demo/media/racoons.mp4", 227, 496, fill1, video1)
    } else if (fill2.value) {
        FullscreenClip("demo/media/tale-av1.mp4", "demo/media/tale.mp4", 227, 496, fill2, video2)
    } else {
        ChatDemoBody(fill1, video1, fill2, video2)
    }
}

@memo
function ChatDemoBody(fill1: MutableState<boolean>, video1: VideoViewState,
    fill2: MutableState<boolean>, video2: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI · chat", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
            DemoClip("demo/media/racoons-av1.mp4", "demo/media/racoons.mp4", 227, 496, "First turn · generated live", fill1, video1)
            DemoClip("demo/media/tale-av1.mp4", "demo/media/tale.mp4", 227, 496, "Follow-up turn · same session", fill2, video2)
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                DenseSection("The answer is a surface, not a paragraph", (): void => {
                    HighlightedText(
                        "A reply arrives as a 【UISurface】 message and renders inline in the transcript through the same surface manager the rest of the system uses — so one turn can carry a status surface and a generated screen, in order.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("Multimodal in, generated UI out", (): void => {
                    Table(["Input", "Spec"], [
                        ["Voice", "16 kHz mono · 30 s · silence-terminated"],
                        ["Camera", "640×480 · QR scan · on-device CV"],
                        ["Context", "a deixis person model rides every request"],
                    ])
                })
                DenseSection("Where it runs", (): void => {
                    HighlightedText(
                        "Five model providers; Android, iOS, Linux, macOS and OpenHarmony; phone, foldable and tablet form factors. The chat app registers the 【billboard signage set】 too, so a Tersel deck renders inside a message.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            }
        }
    }, "Harmony Assist · screens generated mid-conversation", "落地", "03")
}

/**
 * The measurable half of aesthetics, split off the tree-of-prompts slide: the
 * axes the L0 layer actually checks and the band each one has to land in. The
 * engine slide says how the judgement is organised; this one says what it will
 * accept.
 */
@memo
function AestheticsTargetsSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI · aesthetics targets", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("What the measured layer will accept", (): void => {
                Table(["Axis", "Check", "Target"], [
                    ["Balance (Ngo)", "weighted bounding-box equilibrium", "≥ 0.80"],
                    ["Density", "painted area ÷ viewport", "0.15 – 0.45"],
                    ["Alignment", "shared edges across siblings", "≥ 0.85"],
                    ["Spacing", "distance to the 4·8·12·16·24·32 scale", "≤ 1px off"],
                    ["Contrast", "WCAG ratio from exact token pairs", "gate at 3.0, pass at 4.5"],
                    ["Overlap", "unrelated boxes intersecting", "gate if text"],
                    ["Mirror symmetry", "key elements balanced about the centreline", "warn"],
                    ["Edge alignment", "box edges sharing a common grid", "warn"],
                ], [1])
            })
            DenseSection("A gate is not a score", (): void => {
                HighlightedText(
                    "Two of these rules 【gate】 rather than score: unreadable contrast and overlapping text fail the screen outright. The rest are bands. The panel beside this shows a 【directive】 — the offending pair, and the ratio to reach.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
            // The judge's own output, rather than a description of it: the
            // composite, the per-axis bars, and the findings each phrased as a
            // change someone can make.
            Container({
                width: 300,
                heightPolicy: SizePolicy.Wrapped,
                // The box is the row's child, so placing it high is this box's
                // own alignment — the row's is not consulted for a child that
                // hugs its content.
                verticalAlignment: VerticalAlignment.Top,
            }) {
                Column({
                    contentGap: theme.gap / 2,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentHorizontalAlignment: HorizontalAlignment.Start,
                    // Lifted to the row's top: a hugging child is placed by its
                    // OWN alignment, so without this the panel floats down to
                    // the middle of the column it sits in.
                    verticalAlignment: VerticalAlignment.Top,
                }) {
                    SlideImage("demo/media/aesth.png", 300, 364, theme.radius, ImageFit.Contain)
                    Text("The aesthetics judge · composite, per-axis bars, and one directive per finding",
                        { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily, widthPolicy: SizePolicy.Stretched })
                }
            }
        }
    }, "The axes the L0 layer checks, and the band each has to land in", "落地", "07")
}

/**
 * Interactive A2UI launcher cards: the GenUI engine renders a live card whose
 * whole state lives in the A2UI v0.9 data model, so a card can host a game —
 * and nothing is spent on tokens while it runs. Just generate, then play.
 *
 * The clip is the real card live on the launcher, and one pair of files serves
 * both the deck and the PPTX export — both encodings live on Nexus under
 * koala-raw:resources/preso/gq-report/ (gitignored demo/media here):
 * card1-av1.ivf (AV1 in IVF — the player's MP4 pump presents only frame 0 for
 * MP4-muxed AV1, IVF sustains; probed in video-codec-gav1 player tests) and
 * card1.avi (H.264 for the PPTX embed), both 720x1280 and 77.3 s — encodings
 * of the block_ohos_bigboard recording (master .avi on the same Nexus path).
 */
@memo
function A2UICardsSlide(): void {
    const fill = rememberSlideExitState()
    const video = rememberSharedVideoState()
    if (fill.value) {
        FullscreenClip("demo/media/card1-av1.ivf", "demo/media/card1.avi", 720, 1280, fill, video)
    } else {
        A2UICardsBody(fill, video)
    }
}

@memo
function A2UICardsBody(fill: MutableState<boolean>, video: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI: Interactive A2UI cards", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
            DemoClip("demo/media/card1-av1.ivf", "demo/media/card1.avi", 191, 340,
                "Launcher card · generate once, play forever", fill, video)
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                DenseSection("Interactive cards on the Harmony launcher", (): void => {
                    HighlightedText(
                        "Launcher cards rendered by the 【GenUI engine】 on A2UI v0.9: the whole card — layout, state, game rules — lives in the 【A2UI data model】, so a card can host games and other interactive apps, not just static widgets.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("What the card runs", (): void => {
                    Table(["Capability", "Measured"], [
                        ["Hot-push design swap", "~16 s vs ~60 s recompile"],
                        ["blocks game", "6×6 board · 7 shapes · collision, rotation, scoring in A2UI chains"],
                        ["Interaction relay", "host-side evaluator → updateDataModel"],
                        ["Card DSL budget", "one message ≤ 100 KB · turn-based"],
                    ], [0])
                })
                DenseSection("Just generate and play", (): void => {
                    HighlightedText(
                        "Generation happens 【once, offline】 — the card consumes 【zero LLM tokens】 at runtime. The signed HAP runs live on the rk3568 launcher.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            }
        }
    }, "A2UI cards: interactive launcher cards with no runtime token cost", "落地", "08")
}

/**
 * The same loop, running on a phone. Everything on this slide is read off the
 * recording itself — the source pane, the Generate / Improve / Render buttons,
 * the composite 0.62 and the directive texts.
 */
@memo
function OnDeviceDemoSlide(): void {
    const fill = rememberSlideExitState()
    const video = rememberSharedVideoState()
    if (fill.value) {
        FullscreenClip("demo/media/ondevice-av1.mp4", "demo/media/ondevice.mp4", 227, 496, fill, video)
    } else {
        OnDeviceDemoBody(fill, video)
    }
}

@memo
function OnDeviceDemoBody(fill: MutableState<boolean>, video: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI · on device", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
            DemoClip("demo/media/ondevice-av1.mp4", "demo/media/ondevice.mp4", 227, 496,
                "On-device tooling · generate, improve, render", fill, video)
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                DenseSection("Generation and judgement on the same device", (): void => {
                    HighlightedText(
                        "The tool shows the generated program 【as source】, not as a black box: a prompt field, the code it produced, and Generate · Improve · Render. The app it describes runs beside it, so the loop from sentence to running application never leaves the device.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("What the panel says", (): void => {
                    Table(["Rule", "The directive it emitted"], [
                        ["wcag-contrast", "names the pair (6b7280 on #f4f4f4) and the ratio to reach"],
                        ["ngo-balance", "names the heavy quadrant, asks for a counterpoint"],
                        ["density-band", "says which way the screen is off — here, too sparse"],
                    ])
                })
                DenseSection("Composite 0.62 — and a Re-measure button", (): void => {
                    HighlightedText(
                        "The score is a 【selection aid, not the goal】: what the loop consumes is the axis vector and the directives, so improving the number cannot drift away from improving the screen.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            }
        }
    }, "Generate → measure → repair, with the cascade in the loop", "落地", "04")
}

/**
 * The team slide, dense: the org chart beside a rail of the numbers and awards
 * the source deck lists next to it (slide 3). The chart is fitted narrower to
 * make room — its cards pick the width up as wrapping instead of losing copy.
 */
@memo
function TeamOverviewSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Team overview", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                // 4 columns wide: this is the width they get to share.
                OrgChart(teamOf(theme), { fitWidth: 860 })
            }
            Column({
                width: 320,
                heightPolicy: SizePolicy.Stretched,
                // Twice the in-block gap: the three blocks are separate
                // subsections, and at one gap they read as nine lines of one.
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                TeamFact("Human resources", [
                    "【16】 employees · two 【19+】 experts",
                    "【9】 contractors · 【1】 competition talent",
                ])
                TeamAwards("Achievements · 2025", [
                    new Award("Top Value Contribution Team", "RRI President"),
                    new Award("Golden Team Medal", "CRC award"),
                ])
                TeamFact("Key expertise", [
                    "UI framework",
                    "Multiplatform development",
                    "Generative UI",
                    "Compilers & Languages",
                    "UI orchestration",
                ])
            }
        }
    }, "Technical direction · UI Framework Team", "团队", "01")
}

/**
 * One award in the team rail: what was won, and the body that granted it.
 *
 * The two are separate fields rather than one string because they are read
 * differently — the award is the claim, the granter its evidence — and they
 * sit in different columns with different weights because of it.
 */
class Award {
    readonly name: string
    readonly source: string

    constructor(name: string, source: string) {
        this.name = name
        this.source = source
    }
}

/** The rail's block heading: the label, and the rule that runs out to the slide edge. */
@memo
function TeamFactHeader(label: string): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: theme.gap / 2,
        verticalAlignment: VerticalAlignment.Center,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(label, {
            fontSize: theme.subtitleSize,
            color: theme.accent,
            letterSpacing: 1,
            fontFamily: theme.fontFamily,
            fontStyle: FontStyle.BOLD,
        })
        Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
    }
}

/** One titled block in the team rail: a heading over plain lines. */
@memo
function TeamFact(label: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: theme.gap / 2,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        TeamFactHeader(label)
        RepeatByArray(lines, (line: string, index: int): int => index,
            (line: string, index: int): void => {
                HighlightedText(line, theme.bodySize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
    }
}

/**
 * The rail's awards block: one award per line, the award emphasised and the
 * body that granted it in the muted base — so two awards read as two lines of
 * one list rather than as one sentence of prose.
 *
 * Set inline rather than as a name column beside a granter column: the rail is
 * 320 wide, and a bold award name that needs two lines there leaves the
 * right-aligned granter stranded on the first one. Emphasis also costs nothing
 * here — 【…】 is the deck's own grammar for "this is the claim", used by the
 * block above it for the headcount.
 */
@memo
function TeamAwards(label: string, awards: Array<Award>): void {
    const theme = currentSlideTheme()
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: theme.gap / 2,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        TeamFactHeader(label)
        RepeatByArray(awards, (award: Award, index: int): int => index,
            (award: Award, index: int): void => {
                // Two lines per award, not one: "Top Value Contribution Team ·
                // RRI President" is 44 characters and the rail is 320 wide, so
                // set on one line it breaks inside the granter's own name. The
                // award takes the body size, the granter drops to a caption
                // under it — the claim, then who made it.
                Column({
                    contentGap: 0,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentHorizontalAlignment: HorizontalAlignment.Start,
                }) {
                    HighlightedText(`【${award.name}】`, theme.bodySize, theme.textSecondary, HighlightedTextMode.Paragraph)
                    Text(award.source, {
                        fontSize: theme.captionSize,
                        color: theme.textSecondary,
                        fontFamily: theme.fontFamily,
                        widthPolicy: SizePolicy.Stretched,
                        textAlign: TextAlignment.Start,
                    })
                }
            })
    }
}

/**
 * One row of the orchestration diagram: a titled rule over a pipeline and the
 * figure the row lands on.
 *
 * The label carries the *mechanism* and the chip the *result*, so the two rows
 * are read as one comparison — the same four tools, serial then parallel — with
 * the finishing time where the eye ends rather than buried mid-label. The
 * label's tone separates the baseline (muted) from the result (brand), which a
 * pair of solid chips cannot: the series palette's green and amber are both too
 * light to carry white text, so tinting the chips would cost more contrast than
 * the colour is worth.
 */
@memo
function FlowRow(label: string, steps: Array<string>, total: string, tone: Color): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        Row({
            contentGap: theme.gap / 2,
            verticalAlignment: VerticalAlignment.Center,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Text(label, {
                fontSize: theme.captionSize,
                color: tone,
                letterSpacing: 1,
                fontFamily: theme.fontFamily,
                fontStyle: FontStyle.BOLD,
            })
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
        }
        Row({
            contentGap: theme.gap,
            verticalAlignment: VerticalAlignment.Center,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            DenseFlow(steps)
            StatChip(total)
        }
    }
}

/**
 * The orchestrator, drawn from [[Smarty_Orchestrator]]: one prompt enters, three
 * routes answer it, and only the prompt route reaches an LLM. Colour carries the
 * tier — client, server, the three routes, the agent, and the build daemon with
 * the session that streams back — so the round trip reads at a glance without
 * following a line.
 */
const SMARTY_ORCHESTRATOR_DIAGRAM: string = `flowchart LR
    User["User prompt"] --> Chat["Chat app"]
    Chat --> Server["smarty server<br/>WebSocket"]
    Server --> Svc["SmartyServiceImpl"]
    Svc --> Route["routeMessage()"]
    Route -->|event| Event["handleUserEvent()<br/>no LLM"]
    Route -->|command| Cmd["executeExplicitCommand()<br/>no LLM"]
    Route -->|prompt| Haus["runHausAgent()"]
    Haus --> Agent["SmartyAgent<br/>authors a build script"]
    Agent --> LLM["LLM provider<br/>tool calls"]
    Agent --> Daemon["HausBuildManager<br/>per-session daemon<br/>compiles kh.build.ts"]
    Daemon --> Ops["Plugin build-ops"]
    Ops --> Daemon
    Daemon --> Session["SmartySessionManager<br/>streams A2UI"]
    Session --> Chat
    classDef client fill:#EAF1FB,stroke:#0066CC,strokeWidth:2
    classDef server fill:#FBECEC,stroke:#C4161D,strokeWidth:2
    classDef route fill:#F4F4F4,stroke:#9F9D9E,strokeWidth:2
    classDef agent fill:#FFF6E5,stroke:#E8A33D,strokeWidth:2
    classDef build fill:#ECF6EC,stroke:#3F8F45,strokeWidth:2
    class User,Chat client
    class Server,Svc server
    class Route,Event,Cmd,Haus route
    class Agent,LLM agent
    class Daemon,Ops,Session build`

/**
 * The build graph the daemon evaluates, drawn from [[Smarty_Orchestrator]]: the
 * artifacts a session produces and what each one is built from. An arrow runs
 * from an artifact to what depends on it, and the wave starts at `images/` — so
 * the figure shows the claim rather than illustrating it: the affected path
 * colours in, and `prompt.md` and `data.json`, which the change never reaches,
 * are left exactly as drawn.
 */
/** The artifacts a session produces, coloured by where they sit in the flow. */
const DAG_INPUT_FILL: int = 0xFFF4F4F4.toInt()
const DAG_INPUT_STROKE: int = 0xFF9F9D9E.toInt()
const DAG_DERIVED_FILL: int = 0xFFEAF1FB.toInt()
const DAG_DERIVED_STROKE: int = 0xFF0066CC.toInt()
const DAG_OUTPUT_FILL: int = 0xFFECF6EC.toInt()
const DAG_OUTPUT_STROKE: int = 0xFF3F8F45.toInt()

/**
 * A mark for one process step: a tinted tile with a glyph on it, the hue and
 * the shape both stepping down the list so consecutive steps read as distinct
 * without a legend.
 */
const STEP_TILE: string = "M6 1h12a5 5 0 0 1 5 5v12a5 5 0 0 1-5 5H6a5 5 0 0 1-5-5V6a5 5 0 0 1 5-5z"
const STEP_GLYPHS: Array<string> = [
    "M12 5.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 1 0 0-13z",
    "M7 7h10v10H7z",
    "M12 6l6.5 12h-13z",
    "M12 5l7 7-7 7-7-7z",
    "M6 10.6h12v2.8H6z",
    "M12 5a7 7 0 1 0 0 14 7 7 0 1 0 0-14zm0 3.2a3.8 3.8 0 1 1 0 7.6 3.8 3.8 0 1 1 0-7.6z",
]

@memo
function stepMark(index: int, theme: SlideTheme): Array<IconColorLayer> {
    const hues: Array<Color> = [
        theme.accent,
        theme.seriesColors[1],
        theme.accentAlt,
        theme.seriesColors[4],
    ]
    const hue = hues[index % hues.length]
    return [
        { path: STEP_TILE, color: hue.withAlpha(40) },
        { path: STEP_GLYPHS[index % STEP_GLYPHS.length], color: hue },
    ]
}

const TASK_DAG_NODES: Array<GraphNode> = [
    new GraphNode("prompt", "prompt.md", DAG_INPUT_FILL, DAG_INPUT_STROKE),
    // The report branch: the bulk of the graph, and none of it moves when an
    // image feed changes.
    new GraphNode("data", "data.json", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("metrics", "metrics.json", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("tables", "tables.json", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("charts", "charts/", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("scores", "scores.csv", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("figures", "figures.json", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("judged", "judged.json", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("surface", "surface.a2ui", DAG_OUTPUT_FILL, DAG_OUTPUT_STROKE),
    // The image branch: a dead end, which is what keeps a change to it local.
    new GraphNode("images", "images/", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("thumbs", "thumbnails/", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
    new GraphNode("gallery", "gallery.json", DAG_DERIVED_FILL, DAG_DERIVED_STROKE),
]

const TASK_DAG_LINKS: Array<GraphLink> = [
    new GraphLink("prompt", "data"),
    new GraphLink("prompt", "metrics"),
    new GraphLink("prompt", "images"),
    new GraphLink("data", "tables"),
    new GraphLink("data", "charts"),
    new GraphLink("metrics", "scores"),
    new GraphLink("charts", "figures"),
    new GraphLink("tables", "judged"),
    new GraphLink("figures", "judged"),
    new GraphLink("scores", "judged"),
    new GraphLink("judged", "surface"),
    new GraphLink("images", "thumbs"),
    new GraphLink("thumbs", "gallery"),
]

/** The build DAG, and what a change to it costs. */
@memo
function TaskDagSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Incremental update propagation", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                DenseFigure("Arrows run from an artifact to what it feeds · images/ changes", (): void => {
                    // Draw the graph only while this slide is the current one.
                    //
                    // The canvas is a lived-in surface: it repaints itself, and
                    // the opaque ground it paints to clear its own frames only
                    // covers the rect it is given. Once the deck navigates away
                    // nothing repaints it at all, so the last frame stays on the
                    // shared surface and the next slide paints over whatever it
                    // happens to cover — the leftovers are the lines and boxes
                    // that show through other slides. Dropping the canvas when it
                    // is not current takes its pixels off the surface entirely.
                    const slideIndex = requirePresoSlideIndex()
                    const cursor = requirePresoCursor()
                    if (cursor.value.slideIndex != slideIndex) {
                        return
                    }
                    // Artifact names are filenames, not prose: a step below the
                    // figure's default type keeps them inside their boxes and
                    // stops the graph reading as a wall of text. The layout
                    // measures at the same size, so the boxes grow to match.
                    const dagTheme = diagramTheme(theme)
                    dagTheme.fontSize = 15.0f
                    // An opaque ground for the canvas, which is what makes the
                    // draw clear its rect before painting. The figure theme
                    // ships `background: 0` (transparent) so a diagram
                    // composites over whatever it sits on — correct for a still,
                    // wrong for one that repaints: with nothing cleared, a node
                    // recoloured on one frame leaves its earlier colour behind
                    // wherever the next frame does not cover it, and the debris
                    // is permanent. Filling with the slide's own background is
                    // visually identical here and gives the draw something to
                    // clear with.
                    // Opaque, and the slide's own colour: the canvas is what
                    // clears its repaints, and while it is on screen the slide's
                    // page does not paint at all (96% white without the canvas,
                    // 38% with it) — so a transparent canvas would show the
                    // player's black ground behind the drawing rather than the
                    // page. This buys a white panel instead of a black one; the
                    // canvas's edge against it is the line that remains, and it
                    // goes away only when the canvas stops displacing the page.
                    dagTheme.background = theme.background.value
                    AnimatedGraph(TASK_DAG_NODES, TASK_DAG_LINKS, dagTheme, {
                        activateFrom: "images",
                        // Paced for a room, not for a screenshot. A still
                        // export photographs the slide a few hundred
                        // milliseconds in and will catch the wave mid-flight —
                        // pass `--settle` when exporting a deck that animates.
                        stagger: 420,
                        // Longer than the whole spread (four levels × 420ms), so
                        // there is a phase where every reached artifact is lit at
                        // once. Shorter, and each node is already fading by the
                        // time the wave arrives at the next — the picture never
                        // shows the full extent of what a change touches.
                        litHoldMs: 2600,
                        fadeMs: 1600,
                        holdMs: 1200,
                        // Laid out as a shape, not a row: the figure is making
                        // a point about two branches, and a single line of
                        // eight boxes hides the branch it is about.
                        targetAspect: 2.6f,
                        direction: GraphDirection.TopDown,
                        // The figure is scaled to fit, so a tall graph renders at
                        // whatever size its height allows. Spreading the ranks
                        // and siblings widens the layout, and the drawing widens
                        // with it rather than huddling in the middle.
                        // Rank gap is what sets the rendered scale — the figure
                        // fits its height — so it stays modest and the boxes
                        // keep their size. Node gap is free width.
                        nodeGap: 150.0f,
                        rankGap: 52.0f,
                    })
                })
            }
            DenseSection("An update, not a build", (): void => {
                HighlightedText(
                    "Nothing here is rebuilt from scratch. Every artifact already exists with its state, and the graph knows what each one feeds — so changing 【images/】 refreshes 【thumbnails/ and gallery.json】 in place and stops there. The eight artifacts of the report branch 【keep their state untouched】. Three of twelve update; the wave in the figure is that propagation, one level at a time.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "kh.build.ts · live artifacts and their dependencies, refreshed in place", "架构", "02")
}

/**
 * The orchestrator on a slide of its own — the architecture the orchestration
 * slide then makes claims about. Looping, so the round trip keeps tracing
 * itself while the slide is up.
 */
@memo
function OrchestratorSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Smarty orchestrator", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                DenseFigure("One prompt in · three routes · one reactive build DAG", (): void => {
                    Diagram(SMARTY_ORCHESTRATOR_DIAGRAM, diagramTheme(theme),
                        { duration: 300, stagger: 90, edgeStagger: 60, loop: true, holdMs: 2600 })
                })
            }
            DenseSection("What the picture says", (): void => {
                HighlightedText(
                    "Only the 【prompt】 route reaches a model: events and commands are answered 【without an LLM】, which is why the cheap paths stay cheap. The agent's job is to author a 【build script】 rather than call tools, and the daemon that compiles and evaluates it is 【per session】 — the artifacts stream back to the same chat that asked.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "smarty · the UI orchestrator · routeMessage, runHausAgent, a per-session daemon", "架构", "01")
}

/** UI orchestration: Haus runs sub-agents in parallel instead of one serial turn. */
@memo
function OrchestrationSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("UI orchestration", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("What UI orchestration is", (): void => {
                Container({ widthPolicy: SizePolicy.Stretched, height: 106 }) {
                    TextGrid([
                        { title: "Many artifacts", items: ["an A2UI stream for components", "images · search · speech"] },
                        { title: "In parallel", items: ["independent artifacts at once", "5 s against 16 s serial"] },
                        { title: "Streamed", items: ["each lands when it is ready", "the graph orders them"] },
                        { title: "Interactive", items: ["media the user touches is", "an input to the next request"] },
                    ], 4)
                }
            })
            FlowRow("Serial execution · each tool waits for the one before it",
                ["flight 【8s】", "hotel 【9s】", "weather 【11s】", "transport 【16s】"],
                "UI at 16s", theme.textMuted)
            FlowRow("Haus parallel execution · sub-agents run concurrently",
                ["weather 【1s】", "transport 【2s】", "hotel 【3s】", "flight 【5s】"],
                "UI at 5s · 3.2× faster", theme.accent)
            Table(["Property", "One tool at a time", "Haus mode"], [
                ["Parallel", "each step waits for the one before", "independent build-ops run at once"],
                ["Reactive", "a re-run replays the whole chain", "only the changed logic recomputes"],
                ["Persistent", "context dies with the turn", "a workspace survives across turns"],
            ], [1])
        }
    }, "many coordinated artifacts — components, images, search, speech — produced in parallel, streamed, by dependency", "方向", "05")
}

/** ACE engine performance: predicting load before the frame starts, so the kernel can boost in time. */
@memo
function AcePerformanceSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("ACE engine performance", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            // Inset like the pillars' copy: the emphasis runs lay out as one
            // fragment paragraph that can end a line past its box.
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                padding: indents(0, 0, DIRECTION_TEXT_INSET, 0),
            }) {
                HighlightedText(
                    "Kernel frequency follows load, so the spike from opening a page boosts 【too late】 and the frame drops. The framework, at the front of the pipeline, predicts it from 【node count and component patterns】 read through the existing 【dirty-flag】 machinery. Expected return: 【≈2×】 fewer route-jump drops, and load moved to the 【mid-core】 to free the large one.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            }
            Row({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Top,
            }) {
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                    DenseSection("Frame drops on Mate 80 Pro · DPM 18.02.26", (): void => {
                        // The report's fourth column repeats "Capacity-repairable"
                        // value for value, so it is dropped to make room for the chart.
                        Table(["Frame drop type", "Capacity-repairable", "Repairable ratio"], [
                            ["Junk 1", "951", "17.26%"],
                            ["Junk 2", "76", "4.88%"],
                            ["Junk 3", "33", "5.13%"],
                            ["Junk 4", "26", "7.74%"],
                            ["Junk 5", "8", "3.76%"],
                            ["Junk 6", "3", "0.45%"],
                            ["All", "1097", "12.29%"],
                        ])
                    })
                }
                Container({ width: 430, height: 268 }) {
                    DenseSection("Share of each type that capacity repair can fix", (): void => {
                        Chart([
                            { name: "Repairable ratio", values: [17.26, 4.88, 5.13, 7.74, 3.76, 0.45] },
                        ], ChartType.Bar, 0.0, ["Junk 1", "Junk 2", "Junk 3", "Junk 4", "Junk 5", "Junk 6"], true, undefined, "% repairable", 20.0)
                    })
                }
            }
        }
    }, "Plan in 7.1 · UI prediction for the kernel scheduler", "方向", "01")
}

/** Workflow for agentic OS: what an agent loop is judged on, and the two numbers it ultimately answers to. */
@memo
function AgenticSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Workflow for agentic OS", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("What the team manages now", (): void => {
                HighlightedText(
                    "Agents remove the framework gate: teams manage 【iteration speed】, 【agent efficiency】 and 【probabilistic-error protection】.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            DenseSection("What N+2 measures", (): void => {
                NumberedPoints([
                    { title: "Incremental compilation", body: "Build time between agent edits" },
                    { title: "Time to feature", body: "One feature, end to end, with an agent" },
                    { title: "Tokens per task", body: "Tokens solving one task: the unit of cost" },
                ], 0, 0, 3)
            })
            DenseSection("The loop, measured", (): void => {
                Table(["Step", "Time", "Bottleneck"], [
                    ["Generate .ets", "1 – 5 s", "LLM inference"],
                    ["arkts build", "0.5 – 2 s", "static compile to bytecode"],
                    ["arkts run", "~0.2 s", "VM start + first frame"],
                    ["Headless verify", "~0.5 s", "GPU-less Skia raster"],
                    ["Total loop", "3 – 8 s", "2 – 10 min native mobile"],
                ], [4])
                Row({
                    contentGap: theme.gap,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    verticalAlignment: VerticalAlignment.Center,
                }) {
                    StatChip("40–75× faster per iteration")
                    HighlightedText(
                        "2 – 10 min becomes 3 – 8 s — same change, same developer.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                }
            })

        }
    }, "research · agentic UI framework", "方向", "06")
}

/**
 * The operating system that turns a generated surface into accepted engineering
 * work. This is deliberately adjacent to the Generative UI chapter: aesthetics
 * gates may reject a screen, but they cannot decide the product tradeoff.
 */
@memo
function AcceptanceSystemSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("From generated UI to accepted work", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("One delivery path; a finding returns directly to execution", (): void => {
                Container({ widthPolicy: SizePolicy.Stretched, height: 100 }) {
                    Column({
                        contentGap: 8,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        contentHorizontalAlignment: HorizontalAlignment.Center,
                    }) {
                        DenseFlow([
                            "Intent + accepted brief",
                            "Agent executes",
                            "Build · test · render · inspect",
                            "Human acceptance",
                            "Accepted change",
                        ], undefined, undefined, true)
                        Image("demo/media/acceptance-feedback.png", {
                            widthPolicy: SizePolicy.Stretched,
                            height: 48,
                            imageFit: ImageFit.Contain,
                        })
                    }
                }
            })
            Row({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                    DenseSection("Human-owned boundaries", (): void => {
                        NumberedPoints([
                            { title: "Outcome", body: "define the task limit and acceptance criteria" },
                            { title: "Tradeoff", body: "choose architecture and risk posture" },
                            { title: "Acceptance", body: "review evidence and decide the exception" },
                        ], 0, 0, 3)
                    })

                }
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                    DenseSection("Agent execution", (): void => {
                        NumberedPoints([
                            { title: "Ground", body: "read code, rules, and durable project context" },
                            { title: "Act", body: "implement, investigate, and repair within scope" },
                            { title: "Prove", body: "compile, test, render, inspect, and report" },
                        ], 0, 0, 3)
                    })

                }
            }
            DenseSection("Who owns what", (): void => {
                Container({ widthPolicy: SizePolicy.Stretched, height: 96 }) {
                    TextGrid([
                        { title: "The agent owns the work", items: ["how to implement within scope", "which tests prove it"] },
                        { title: "The person owns the decision", items: ["what the work is for", "whether this instance ships"] },
                        { title: "Evidence owns neither", items: ["a green check is evidence", "not intent, not accountability"] },
                    ], 3)
                }
            })
            DenseSection("Acceptance has a hard boundary", (): void => {
                HighlightedText(
                    "A green check can establish evidence, but not product intent or organisational accountability. Missing requirements, new architecture, security or native-interop risk, weak quality oracles, and merge decisions remain human handoffs.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Generated work becomes accepted work only where a person owns the decision", "AI 交付", "01")
}

/** One captured result lane in the recorded calculator experiment. */
@memo
function CalculatorBenchmarkLane(title: string, metric: string, capture: string, note: string): void {
    const theme = currentSlideTheme()
    // Tall enough for the capture to be read from the back of a room: the
    // screenshots are the evidence on this slide, and at the old height they
    // rendered around 120px wide, with button digits at 7–9px.
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: 300,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(8),
    }) {
        Column({
            contentGap: 3,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Center,
        }) {
            Row({
                contentGap: 4,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Center,
            }) {
                Text(title, {
                    widthPolicy: SizePolicy.Stretched,
                    fontSize: theme.captionSize,
                    color: theme.textPrimary,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    textAlign: TextAlignment.Center,
                })
                Text(metric, {
                    fontSize: theme.captionSize,
                    color: theme.accent,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    textAlign: TextAlignment.Center,
                })
            }
            Image(capture, {
                widthPolicy: SizePolicy.Stretched,
                height: 236,
                imageFit: ImageFit.Contain,
                corners: RoundedCorners.dp(theme.radius / 2),
            })
            Text(note, {
                widthPolicy: SizePolicy.Stretched,
                fontSize: theme.captionSize,
                color: theme.textSecondary,
                fontFamily: theme.fontFamily,
                textAlign: TextAlignment.Center,
            })
        }
    }
}

/** One evidence-backed outcome in the calculator comparison. */
@memo
function CalculatorBenchmarkAxis(axis: string, winner: string, evidence: string): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: 48,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(5),
    }) {
        Column({
            contentGap: 0,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Text(`${axis} · ${winner}`, {
                widthPolicy: SizePolicy.Stretched,
                fontSize: theme.captionSize - 2,
                color: theme.accent,
                fontFamily: theme.fontFamily,
                fontStyle: FontStyle.BOLD,
            })
            Text(evidence, {
                widthPolicy: SizePolicy.Stretched,
                fontSize: theme.captionSize - 2,
                color: theme.textSecondary,
                fontFamily: theme.fontFamily,
            })
        }
    }
}

/** One recorded case comparing a weak gate with visual self-verification. */
@memo
function GraspBenchmarkSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("A strong gate beats a fast blind pass", (): void => {
        Column({
            contentGap: 6,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Recorded calculator case · 8–9 September 2026 · one model configuration", (): void => {
                Row({
                    contentGap: theme.gap,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    verticalAlignment: VerticalAlignment.Top,
                }) {
                    // Captures extracted verbatim from the supplied BENCHMARK_REPORT.html.
                    CalculatorBenchmarkLane("Blind agent", "16.9 min", "demo/media/calculator-blind.png", "build + run only · 80px blank band")
                    CalculatorBenchmarkLane("Grasp agent", "29.7 min", "demo/media/calculator-grasp.png", "screen + tree + click · repair closed")
                    CalculatorBenchmarkLane("Human", "~60 min", "demo/media/calculator-human.jpg", "manual coding + visual check · reference")
                }
            })
            DenseSection("Who wins each axis", (): void => {
                Column({
                    contentGap: 6,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    Row({
                        contentGap: 6,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        CalculatorBenchmarkAxis("Speed + cost", "Blind agent", "16.9 min · 963K · 57 calls")
                        CalculatorBenchmarkAxis("Visual polish", "Grasp + human", "balanced fill; blind leaves 80px band")
                    }
                    Row({
                        contentGap: 6,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        CalculatorBenchmarkAxis("Self-verification", "Grasp agent", "screen + tree + click closed repair")
                        CalculatorBenchmarkAxis("Architecture", "Human", "Repeat, 163 lines; review found edges")
                    }
                }
            })
            DenseSection("What this changes in the operating model", (): void => {
                HighlightedText(
                    "After task initiation, the agent changes code, validates it, reads the evidence, and repairs. People return for intent, exceptions, weak quality oracles, security or native-interop risk, and merge.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Verification must be strong enough to catch the failure the agent would otherwise ship", "AI 交付", "04")
}

/** Current quality assets are evidence today; the headless framework remains a plan. */
@memo
function QualityEvidenceSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Quality turns generated output into accepted work", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, height: 130 }) {
                TextGrid([
                    { title: "368", items: ["test files", "current measured estate"] },
                    { title: "2,050", items: ["named test / it calls", "explicit scenarios"] },
                    { title: "330", items: ["suite / describe blocks", "structured coverage"] },
                ], 3)
            }
            DenseSection("Verification assets already in the delivery loop", (): void => {
                Table(["Asset", "Measured inventory", "Why it matters"], [
                    ["Headless cases", "28 case directories", "repeatable non-device execution"],
                    ["Visual evidence", "60 PNG golden frames", "rendered output has a baseline"],
                    ["Semantic evidence", "21 Smarty golden scenarios", "structured generated output can regress"],
                ], [0])
            })
            DenseSection("Traceable agent-assisted test work", (): void => {
                HighlightedText(
                    "Contribution records identify eight agent-assisted RefineLoop tests, eight billboard-refinement cases, and GEMS judge test files. They prove assisted work was recorded; they do not prove AI-only authorship of each assertion.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Current quality evidence · separate from the planned headless framework", "AI 交付", "05")
}

@memo
function SecondBrainSlide(): void {
    const fill = rememberSlideExitState()
    const video = rememberSharedVideoState()
    // Without this branch the player still flips `fill` on click, but nothing
    // renders the full-screen clip, so the click appears to do nothing.
    if (fill.value) {
        FullscreenClip("demo/media/secodbrain_graph-av1.mp4", "demo/media/secodbrain_graph.m4v", 270, 270, fill, video)
    } else {
        SecondBrainBody(fill, video)
    }
}

@memo
function SecondBrainBody(fill: MutableState<boolean>, video: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("The second brain is active project memory", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, height: 125 }) {
                TextGrid([
                    { title: "145", items: ["Markdown files", "versioned project knowledge"] },
                    { title: "225,730", items: ["approximate words", "architecture · UI · workflow"] },
                    { title: "1,347", items: ["WikiLinks", "navigable context graph"] },
                ], 3)
            }
            Row({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                verticalAlignment: VerticalAlignment.Top,
            }) {
                Container({ width: 270, height: 270 }) {
                    DemoClip("demo/media/secodbrain_graph-av1.mp4", "demo/media/secodbrain_graph.m4v", 244, 244,
                        "The graph: connected project context", fill, video)
                }
                Column({
                    contentGap: theme.gap,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    contentHorizontalAlignment: HorizontalAlignment.Start,
                }) {
                    DenseSection("Rules that make knowledge usable", (): void => {
                        NumberedPoints([
                            { title: "Targeted update", body: "change only the notes affected by the code or workflow change" },
                            { title: "Reason + evidence", body: "record rationale, safe patterns, known failures, and links" },
                            { title: "Reviewed input", body: "promote AI output only after code, tests, review, or an accepted decision" },
                            { title: "Connected + valid", body: "keep WikiLinks, names, placement, and CI structure checks healthy" },
                        ], 0, 0, 2)
                    })
                }
            }
            DenseSection("Why this is delivery infrastructure", (): void => {
                HighlightedText(
                    "The second brain turns reviewed architecture, constraints, recurring failures, and their reasons into reusable context for the next developer or agent. It is maintained with the change, not after the work is finished.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Versioned project memory · the graph is useful because its rules are maintained with the code", "AI 交付", "03")
}


/** The same rules, read through their evidence boundary rather than their size. */
@memo
function SecondBrainBoundariesSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Second brain · context with stated limits", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("What the second brain is", (): void => {
                HighlightedText(
                    "A collection of 【structured, cross-linked Markdown】 holding the project's high-level information — architecture, constraints, recurring failures and the reasons behind them. It is text in the repository, so it is reviewed and versioned like the code it describes rather than living beside it.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            DenseSection("One maintained change path", (): void => {
                Container({ widthPolicy: SizePolicy.Stretched, height: 100 }) {
                    Column({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        contentHorizontalAlignment: HorizontalAlignment.Center,
                    }) {
                        DenseFlow([
                            "Code change",
                            "/review-self",
                            "Update linked note if needed",
                            "Tests and CI",
                            "Accepted change",
                            "Reusable context · next task",
                        ], undefined, undefined, true)
                    }
                }
            })
            DenseSection("Controls behind the path", (): void => {
                NumberedPoints([
                    { title: "review-self", body: "loads the architecture, dependency, state and coding rules for the diff" },
                    { title: "Vault maintenance", body: "updates affected notes when behaviour or contracts change" },
                    { title: "Vault CI", body: "checks links, names, placement and structure" },
                ], 0, 0, 3)
            })
            DenseSection("What is actually in it", (): void => {
                // Fixed height: left to the stretched column, the cells absorb the
                // leftover space and the four boxes grow to fill the slide.
                Container({ widthPolicy: SizePolicy.Stretched, height: 132 }) {
                    // Three cells, not four: the vault's UI-framework notes are
                    // workflow notes — how the framework is built and kept
                    // correct — so they fold into Workflow rather than standing
                    // beside it as a category of their own. Counts are the
                    // folders': 50 + 19.
                    TextGrid([
                        { title: "Architecture · 29", items: ["System_Overview", "Dependency_Graph"] },
                        { title: "Workflow · 69", items: ["Coding_Standards · 1,548", "CI_CD_Pipeline", "Component_System", "State_Management"] },
                        { title: "Libraries · 46", items: ["Curl_Bindings", "SQLite_Module"] },
                    ], 3)
                }
            })
            DenseSection("Truth and evidence boundary", (): void => {
                HighlightedText(
                    "Code, tests, and runtime remain technical truth; notes guide review, and the rest needs human judgment.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "The agent runs the mechanical path; people direct, decide exceptions, review evidence, and merge", "AI 交付", "02")
}

/** The multi-host activity audit supplements, but never merges with, single-repository PR metrics. */
@memo
function RepositoryPortfolioSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Official portfolio: activity with a stated scope", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, height: 150 }) {
                TextGrid([
                    { title: "5,039", items: ["2026 team commits", "1 Jan – 8 Sep"] },
                    { title: "15", items: ["active repositories", "official rri_opensource"] },
                    { title: "32", items: ["active configured members", "56 identities in scope"] },
                    { title: "23", items: ["repository families", "27 synced host clones"] },
                ], 4)
            }
            DenseSection("What this view establishes", (): void => {
                HighlightedText(
                    "This is the combined official activity baseline: 【5,039 commits】 across 【15 active repositories】 from 1 January to 8 September 2026. The next slide retains the full repository-family distribution; the following slide explains how the audit was constructed and bounded.",
                    theme.bodySize, theme.textPrimary)
            })
        }
    }, "Combined official Gitee + GitCode audit · do not combine with the Gitee PR funnel", "AI 交付", "05")
}

/** The full distribution remains readable when it is not competing with the portfolio headline. */
@memo
function RepositoryActivityDistributionSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Portfolio audit · activity distribution", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Where current activity is visible", (): void => {
                Table(["Repository family", "Team commits", "Share"], [
                    ["Primary engineering repository", "2,573", "51.1%"],
                    ["apps", "1,159", "23.0%"],
                    ["koala_projects", "431", "8.6%"],
                    ["koala-ai", "428", "8.5%"],
                    ["playground", "269", "5.3%"],
                    ["Other 10 active families", "179", "3.5%"],
                ], [0])
            })
        }
    }, "Every repository family remains visible; the next slide supplies the method and scope", "AI 交付", "05a")
}

/** A management-facing claim register prevents plans and experiments becoming shipped facts. */
@memo
function EvidenceBoundarySlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Evidence boundaries keep the story credible", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Use each kind of evidence for the claim it can support", (): void => {
                Table(["Evidence type", "Examples in this report", "Safe statement"], [
                    ["Measured", "repository activity, tests, benchmark, PR timing", "a recorded result under stated scope"],
                    ["Implemented", "Grasp, review rules, vault CI, quality gates", "a maintained practice is in use"],
                    ["Recorded experiment", "genui-bench and aesthetics runs", "a compatible run improved under its conditions"],
                    ["Plan", "headless framework and roadmap work", "a defined direction, not delivered capability"],
                    ["Known gap", "onboarding, satisfaction, AI authorship split", "not claimed without new evidence"],
                ], [0])
            })
        }
    }, "Measured facts, recorded experiments, plans, and gaps stay visibly separate", "AI 交付", "06")
}

/** The repository audit method belongs beside its results, rather than in their footer. */
@memo
function RepositoryPortfolioMethodSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Portfolio audit · method, scope, and limits", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("How the combined audit is constructed", (): void => {
                NumberedPoints([
                    { title: "Official scope", body: "both Gitee and GitCode rri_opensource namespaces" },
                    { title: "Mirror rule", body: "deduplicate identical hashes only inside a same-name cross-host family" },
                    { title: "Team filter", body: "configured members counted across 23 repository families and 27 host clones" },
                ], 0, 0, 3)
            })
            DenseSection("What the numbers establish", (): void => {
                HighlightedText(
                    "The 5,039 commits, 15 active repositories, and activity split show where recorded team work was visible from 1 January to 8 September 2026. They are activity evidence, not a quality, value, productivity, or AI-authorship measure.",
                    theme.bodySize, theme.textPrimary, HighlightedTextMode.Paragraph)
            })
            DenseSection("Keep the other datasets separate", (): void => {
                Table(["Dataset", "Scope", "Safe use"], [
                    ["PR funnel", "Gitee, single repository, its own dates and method", "review throughput and timing only"],
                    ["3,731 changed paths", "Gitee-only classified subset", "path mix; never add to the combined audit"],
                    ["Official portfolio", "combined Gitee + GitCode team aggregate", "activity across audited repository families"],
                ], [0])
            })
        }
    }, "The method explains the result — and prevents incompatible measures becoming one number", "AI 交付", "05b")
}

/** The final interpretation layer carries the full management conclusion outside the evidence matrix. */
@memo
function EvidenceManagementReadingSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Management reading", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Two datasets, two scopes", (): void => {
                HighlightedText(
                    "The report's PR funnel is a Gitee single-repository measurement with its own dates and method. The official portfolio audit is a combined Gitee-and-GitCode team aggregate. They strengthen different parts of the story and must never be added, averaged, or used as one productivity ratio.",
                    theme.bodySize, theme.textPrimary, HighlightedTextMode.Paragraph)
            })
            DenseSection("What the evidence supports", (): void => {
                NumberedPoints([
                    { title: "Measured", body: "a result recorded under a stated scope" },
                    { title: "Implemented", body: "a maintained delivery practice in use" },
                    { title: "Experiment and plan", body: "a compatible result or defined direction, not delivered capability" },
                    { title: "Known gap", body: "onboarding, satisfaction, and AI authorship remain unclaimed without new evidence" },
                ], 0, 0, 4)
            })
            DenseSection("Management conclusion", (): void => {
                HighlightedText(
                    "The team is building a delivery system in which generated UI, automation, and human judgment meet at observable acceptance. The evidence supports the mechanism; it does not manufacture a blanket AI-efficiency claim.",
                    theme.bodySize, theme.textPrimary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Use the evidence for the claim it can support; preserve the gaps that it cannot close", "AI 交付", "06b")
}

// ── Results, engineering at scale, and the 7.1 plans (from the source deck) ──

/** What the team delivered in 2025, with the measured deltas the report claims. */
@memo
function DeliveredSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Delivered in 2025", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Key technologies delivered in ArkUI", (): void => {
                Table(["Delivered", "Measured result"], [
                    ["Layered architecture", "multi-level capability up through C APIs; one interface per language"],
                    ["Incremental engine", "state management property-level updates"],
                    ["IDLize glue code", "450+ KLocs generated, >50% less manual effort"],
                    ["ArkUI DSL + UI plugin", "21 language features, 36 ets-loader rules unified"],
                    ["Static compiler", "82s → 53s on 700k lines"],
                ])
            })
        }
    }, "Top results of 2025 · ArkUI framework evolution", "成果", "01")
}

/** Compiling statically typed projects at scale: pre-filter, then only transform what is UI. */
@memo
function CompilationSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("ArkTS compiler optimizations on large codebases", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("Pre-filtering AST nodes at compile time", (): void => {
                HighlightedText(
                    "File-level pre-judgment reads imported symbols and 【skips the UI plugin pipeline】 for non-UI files; node-level filtering decides at the C++ layer, so only nodes needing a UI transform reach the JS side — it removes the 【unneeded JS managed objects for large AST trees】.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            // Bounded height: a stretched TextGrid would take the whole body and
            // leave the numbers floating in empty cells.
            Container({
                widthPolicy: SizePolicy.Stretched,
                height: 150,
            }) {
                TextGrid([
                { title: "7.5%", items: ["UI compilation", "pre-filter gain", "of the 30% target"] },
                { title: "30%", items: ["full-build target", "5M-line project", "statically typed"] },
                { title: "2100+", items: ["static ArkUI API", "methods delivered"] },
                { title: "~1000 KLocs", items: ["changed in", "OHOS ACE repos"] },
                ], 4)
            }
            DenseSection("Delivered in 2026 H1", (): void => {
                NumberedPoints([
                    { title: "500 → 200", body: "lines per new attribute" },
                    { title: "177 man-months", body: "saved per release cycle" },
                    { title: "No glue edits", body: "regenerated at OS build" },
                    { title: "Reliability", body: "generated, no human error" },
                ], 0, 0, 4)
            })
            DenseSection("Two filters, at two levels", (): void => {
                HighlightedText(
                    "【File level】 reads the imported symbols and skips the entire UI plugin pipeline for non-UI files — pure business logic, utility classes. 【Node level】 decides at the C++ layer and rewrites 【fine-grained subtrees】: a node needing no transform is never rewritten, so only what actually changes is marshalled to the JS side. That is what removes the unneeded JS managed objects for large AST trees, and makes the plugin's cost track the nodes it changes rather than the size of the tree.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "libarkts native filter · idlize generate-on-fly", "工程", "01")
}

/** The 7.1 plan that moves verification off the device farm. */
@memo
function HeadlessPlanSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("Plan in 7.1 · Visual test framework", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            DenseSection("From a device farm to runtime simulation", (): void => {
                Table(["Dimension", "Device farm today", "Headless target"], [
                    ["Device", "strong dependency on the farm", "none — Linux is enough"],
                    ["Full run (36,000+ cases)", "~48 hours", "~3 hours"],
                    ["Parallelism", "limited by the device pool", "6 processes · ~30 min"],
                    ["PR gate", "hard to pre-integrate", "in CI, regress before merge"],
                    ["Cost", "equipment, O&M, waiting", "compute; low marginal cost"],
                ])
            })
            DenseSection("Progress", (): void => {
                HighlightedText(
                    "Execution engine POC done, OHOS productization 【80%】, planned for 【OH 7.1】. The harness runs as an ordinary ArkUI app driving the event loop, so state, layout and animation are verified under 【real semantics】 — not static screenshots. 【Proven ability】 of AutoUI tests 【migration to the Visual test framework】.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            DenseSection("Built for agents", (): void => {
                HighlightedText(
                    "EventEmulator injects clicks and input; RenderServiceNode exposes node ids for tree checks; RobotScript drives UI 【directly from app code】 which a model can generate; diffs come back 【machine-readable】 for agent analysis.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "48 hours to 3 hours — and the verification layer SDD needs", "规划", "02")
}

/**
 * The 7.1 developer-experience plan: zero-setup playground, and window-avoidance for PiP.
 *
 * Two vertical decks in hairline frames, side by side: the left carries the
 * playground story, the right the Skyflow story with its recording. The clip
 * pair mirrors the launcher-card wiring — the deck plays AV1 in IVF (the MP4
 * pump presents only frame 0 for MP4-muxed AV1, IVF sustains) and the PPTX
 * embeds H.264. Masters on Nexus under
 * koala-raw:resources/preso/gq-report/ (gitignored demo/media here):
 * skyflow-av1.ivf, skyflow.avi and the original skyflow.mp4, all 720x1280
 * and ~13.6 s.
 */
@memo
function PlaygroundPlanSlide(): void {
    const fill = rememberSlideExitState()
    const video = rememberSharedVideoState()
    if (fill.value) {
        FullscreenClip("demo/media/skyflow-av1.ivf", "demo/media/skyflow.avi", 720, 1280, fill, video)
    } else {
        PlaygroundPlanBody(fill, video)
    }
}

/** One hairline-framed vertical deck: a labeled frame around stacked content. */
@memo
function PlanDeckFrame(label: string, content: @memo()() => void): void {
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
            DenseSection(label, content)
        }
    }
}

@memo
function PlaygroundPlanBody(fill: MutableState<boolean>, video: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Plan in 7.1 · playground and skyflow", (): void => {
        Row({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            PlanDeckFrame("Playground · zero setup, instant results", (): void => {
                // Same treatment as the second-brain slide: the column is mostly
                // empty when the content is prose, so the four properties the
                // playground is sold on become the cells and the prose keeps only
                // the closing fact.
                Container({ widthPolicy: SizePolicy.Stretched, height: 300 }) {
                    TextGrid([
                        { title: "Zero setup", items: ["no SDK, no device", "compiles headlessly"] },
                        { title: "Instant results", items: ["incremental builds", "runs in the browser"] },
                        { title: "7 devices", items: ["phone · fold · tablet", "one surface for all"] },
                        { title: "Two landings", items: ["guide samples", "developer academy"] },
                    ], 2)
                }
                HighlightedText(
                    "Planned as the 【backend for Huawei codelabs】 — a sample previews 【directly in the web】, not a repository to clone.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            PlanDeckFrame("Skyflow · apps adapt with no code change", (): void => {
                Row({
                    contentGap: theme.gap,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    verticalAlignment: VerticalAlignment.Top,
                }) {
                    DemoClip("demo/media/skyflow-av1.ivf", "demo/media/skyflow.avi", 150, 267,
                        "PiP avoidance on a real device", fill, video)
                    Column({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        contentGap: 4,
                        contentHorizontalAlignment: HorizontalAlignment.Start,
                    }) {
                        NumberedPoints([
                            { title: "Event-driven awareness", body: "the PiP window is tracked in real time" },
                            { title: "Priority by component type", body: "configurable and extensible, per component" },
                            { title: "6 strategies", body: "【Reflow · Collapse · Stack · Scroll · Shrink · Skip】 — collision detection and layout constraints adjust" },
                        ], 0, 0, 1)
                    }
                }
                HighlightedText(
                    "The framework detects the window, analyzes context, picks the strategy by built-in rules, and caches — apps adapt 【with no code change】. A 【patent application has been filed】 for the mechanism.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Developer experience and window orchestration", "规划", "01")
}

/**
 * solveme: generated UI as an overlay on a live camera, over a photographed
 * problem. Kept at the end of the deck — it is the one demo here that is a
 * proof of concept rather than a shipped product.
 */
@memo
function SolvemeDemoSlide(): void {
    const fill = rememberSlideExitState()
    const video = rememberSharedVideoState()
    if (fill.value) {
        FullscreenClip("demo/media/solveme1-av1.mp4", "demo/media/solveme1.mp4", 489, 325, fill, video)
    } else {
        SolvemeDemoBody(fill, video)
    }
}

@memo
function SolvemeDemoBody(fill: MutableState<boolean>, video: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI · solveme", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
            DemoClip("demo/media/solveme1-av1.mp4", "demo/media/solveme1.mp4", 489, 325,
                "Tablet POC · photographed problem, reconstructed solution", fill, video)
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                DenseSection("A generated surface, not a generated message", (): void => {
                    HighlightedText(
                        "The tutor is a surface with a 【fixed id】, rendered as an overlay above the live camera stream rather than appended to a transcript — the generated UI shares the screen with what the camera sees.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("The loop", (): void => {
                    Table(["Step", "What happens"], [
                        ["Photograph", "the problem, through the tablet camera"],
                        ["Reconstruct", "vision recognition into a clean diagram"],
                        ["Explore", "linked solution steps, explained in place"],
                    ], [0])
                })
                DenseSection("Status, stated plainly", (): void => {
                    HighlightedText(
                        "A tablet proof of concept, not a shipped product — its own notes retract the demo shorthand (\"one click\", \"30 seconds\") as 【not research findings】. Built against the published SDK in CI, so it is also the framework's 【external-consumer】 test.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
            }
        }
    }, "Solveme · geometry tutoring on a live camera feed", "落地", "09")
}

// ── The end page ────────────────────────────────────────────────────────────

/** The corporate vision line the end page sets above its legal block. */
const END_VISION: string =
    "Bring digital to every person, home and organization for a fully connected, intelligent world."

/** The legal block's opening, set bold above the disclaimer. */
const END_COPYRIGHT: string = "Copyright © 2026 Huawei Technologies Co., Ltd."
const END_RIGHTS: string = "All Rights Reserved."

/**
 * The predictive-statements disclaimer the end page closes with. Carried
 * verbatim: it is contractual boilerplate rather than slide copy, and this deck
 * is customer-facing.
 */
const END_DISCLAIMER: string =
    "The information in this document may contain predictive statements including, without limitation, " +
    "statements regarding the future financial and operating results, future product portfolio, new " +
    "technology, etc. There are a number of factors that could cause actual results and developments to " +
    "differ materially from those expressed or implied in the predictive statements. Therefore, such " +
    "information is provided for reference purpose only and constitutes neither an offer nor an " +
    "acceptance. Huawei may change the information at any time without notice."

/** The wordmark the end page signs off with, under the legal block. */
const END_LOGO: string = "demo/assets/huawei-logo.png"

/**
 * The legal block's size. It runs a step below the deck's caption: the source
 * end page sets it at 8.5pt, and at caption size the disclaimer alone fills the
 * column.
 */
const END_FINE_PRINT: int = 12

// The end page's boxes, in the source deck's own pixel geometry.
const END_BRAND_WIDTH: int = 366
const END_BRAND_TOP: int = 134
const END_GREETING_TOP: int = 107
/**
 * The greeting's size. The source end page sets it at 48pt — a step above the
 * deck's display token, which is what makes the page read as a sign-off rather
 * than as one more title.
 */
const END_GREETING_SIZE: int = 64
const END_BLOCK_GAP: int = 10
const END_LOGO_TOP: int = 64
const END_LOGO_WIDTH: int = 197
const END_LOGO_HEIGHT: int = 43
/** The brand block is inset further from the right edge than the greeting is
 *  from the left — the source end page's page margins, not the deck gutter. */
const END_RIGHT_MARGIN: int = 76

/**
 * The closing page: a bare white sheet with "Thank you." set large against the
 * left edge, and the corporate block — vision, copyright, disclaimer — stacked
 * down the right with the wordmark beneath it.
 *
 * It is the report page's opposite number: no title bar, no section chip, no
 * card and no footer furniture, so the deck stops rather than turning another
 * page. The composition is the source end page's, rebuilt as a row of two
 * columns instead of absolutely placed boxes so the proportions survive being
 * rasterized at export scale.
 */
@memo
function ThankYouSlide(): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter, theme.gutter, END_RIGHT_MARGIN, theme.gutter),
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Column({
                contentGap: 0,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                // The greeting sits above the brand block's first line, and the
                // gaps below are placed by hand: the brand column stacks blocks
                // of three different rhythms, which one content gap cannot carry.
                Container({ widthPolicy: SizePolicy.Stretched, height: END_GREETING_TOP })
                Text("Thank you.", {
                    widthPolicy: SizePolicy.Stretched,
                    fontSize: END_GREETING_SIZE,
                    color: theme.textPrimary,
                    fontFamily: theme.fontFamily,
                })
            }
            Column({
                contentGap: 0,
                width: END_BRAND_WIDTH,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Container({ widthPolicy: SizePolicy.Stretched, height: END_BRAND_TOP })
                Text(END_VISION, {
                    widthPolicy: SizePolicy.Stretched,
                    fontSize: theme.captionSize,
                    color: theme.textSecondary,
                    fontFamily: theme.fontFamily,
                })
                Container({ widthPolicy: SizePolicy.Stretched, height: END_BLOCK_GAP })
                Column({
                    contentGap: 0,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    Text(END_COPYRIGHT, {
                        widthPolicy: SizePolicy.Stretched,
                        fontSize: END_FINE_PRINT,
                        color: theme.textPrimary,
                        fontFamily: theme.fontFamily,
                        fontStyle: FontStyle.BOLD,
                    })
                    Text(END_RIGHTS, {
                        widthPolicy: SizePolicy.Stretched,
                        fontSize: END_FINE_PRINT,
                        color: theme.textPrimary,
                        fontFamily: theme.fontFamily,
                        fontStyle: FontStyle.BOLD,
                    })
                }
                Container({ widthPolicy: SizePolicy.Stretched, height: END_BLOCK_GAP })
                Text(END_DISCLAIMER, {
                    widthPolicy: SizePolicy.Stretched,
                    fontSize: END_FINE_PRINT,
                    color: theme.textSecondary,
                    fontFamily: theme.fontFamily,
                })
                Container({ widthPolicy: SizePolicy.Stretched, height: END_LOGO_TOP })
                Image(END_LOGO, {
                    width: END_LOGO_WIDTH,
                    height: END_LOGO_HEIGHT,
                    imageFit: ImageFit.Contain,
                })
            }
        }
    }
}

/**
 * The same signage client as the previous slide, fed a streamed Tersel program
 * rather than a finished JSON payload: statements arrive parent-first, so a page
 * starts filling while the rest of the program is still on the wire.
 */
@memo
function StreamedContentSlide(): void {
    const fill1 = rememberSlideExitState()
    const fill2 = rememberSlideExitState()
    const video1 = rememberSharedVideoState()
    const video2 = rememberSharedVideoState()
    if (fill1.value) {
        FullscreenClip("demo/media/billboard-tersel-av1.ivf", "demo/media/billboard-tersel.mp4", 1874, 1126, fill1, video1)
    } else if (fill2.value) {
        FullscreenClip("demo/media/billboard-tersel-2-av1.ivf", "demo/media/billboard-tersel-2.mp4", 1874, 1126, fill2, video2)
    } else {
        StreamedContentBody(fill1, video1, fill2, video2)
    }
}

@memo
function StreamedContentBody(fill1: MutableState<boolean>, video1: VideoViewState,
    fill2: MutableState<boolean>, video2: VideoViewState): void {
    const theme = currentSlideTheme()
    DenseSlide("Streamed generative content", (): void => {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Row({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Top,
            }) {
                DemoClip("demo/media/billboard-tersel-av1.ivf", "demo/media/billboard-tersel.mp4", 500, 300,
                    "Wildlife & ocean · pages generated on the client", fill1, video1)
                DemoClip("demo/media/billboard-tersel-2-av1.ivf", "demo/media/billboard-tersel-2.mp4", 500, 300,
                    "Reef & deep field · a second channel, same client", fill2, video2)
            }
            DenseSection("Streamed, not delivered", (): void => {
                HighlightedText(
                    "Both screens are the signage client running a 【streamed Tersel program】: statements arrive parent-first, so a page starts filling while the rest of the program is still in flight — rather than waiting for one finished JSON document. Same client as the previous slide; what changed is the shape of the payload.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
            DenseSection("How the stream reaches the screen", (): void => {
                HighlightedText(
                    "The model emits a 【token stream】 inside the producer; what crosses the wire is 【whole updateComponents messages】, one per Tersel statement — raw tokens and partial JSON never leave the interpreter. A message may not name a component whose placeholder has not been sent, which is exactly what 【parent-first】 buys for free. And the first chunk of any subtree is 【its own skeleton】, so streaming recurses down the tree the way generation does.",
                    theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
            })
        }
    }, "Signage channels whose pages are streamed from the Tersel DSL", "落地", "02")
}

/**
 * The aesthetics pass on a real screen: one page, generated and then repaired,
 * with nothing hand-edited in between.
 *
 * The two are phone screenshots of the same state — same data, same layout, the
 * same components in the same order — so the only difference the eye can find
 * is the one the pass made. That is why they are worth putting side by side:
 * the improvement is measured adjustments, not a redesign.
 */
@memo
function AestheticsImprovementSlide(): void {
    // Two independent fills: either screenshot can be opened without disturbing
    // the other, and both start closed.
    const fillBefore = rememberSlideExitState()
    const fillAfter = rememberSlideExitState()
    if (fillBefore.value) {
        FullscreenFigure("demo/media/deal1.jpg", 210, 461, fillBefore)
    } else if (fillAfter.value) {
        FullscreenFigure("demo/media/deal1-improv.jpg", 210, 461, fillAfter)
    } else {
        AestheticsImprovementBody(fillBefore, fillAfter)
    }
}

@memo
function AestheticsImprovementBody(fillBefore: MutableState<boolean>, fillAfter: MutableState<boolean>): void {
    const theme = currentSlideTheme()
    DenseSlide("Generative UI · aesthetics in practice", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Top,
        }) {
            ClickableFigure("demo/media/deal1.jpg", "Before · as generated", 210, 461, fillBefore)
            ClickableFigure("demo/media/deal1-improv.jpg", "After · the automated pass", 210, 461, fillAfter)
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap * 2,
                contentHorizontalAlignment: HorizontalAlignment.Start,
            }) {
                DenseSection("One screen, one pass apart", (): void => {
                    HighlightedText(
                        "The same screen before and after the 【automated aesthetics】 pass: same data, same layout, nothing hand-edited in between. What the pass moved is surface treatment and copy — flat white cards to tinted panels, the primary action from saturated blue to a restrained indigo, and an empty state from a sentence to a clause.",
                        theme.captionSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                })
                DenseSection("What decided the pass", (): void => {
                    NumberedPoints([
                        { title: "L0 first, and it is free", body: "geometry and tokens: edge alignment, spacing against the 4/8/12/16/24/32 steps, type and colour discipline, WCAG contrast — no model invoked" },
                        { title: "Gates before scores", body: "a hard violation (saturation ceiling, body-contrast floor) short-circuits the expensive layers instead of being averaged away" },
                        { title: "The bands are regional", body: "us · eu · cn · jp each carry their own density range, saturation ceiling and contrast floor; eu reads the same screen stricter" },
                        { title: "Learned layers only refine", body: "L2 is a guideline ensemble (Apple · Google · Huawei · Microsoft) and L3 a vision judge — they decide what L0 cannot see, not what it already measured" },
                    ], 0, 0, 2)
                })
                DenseSection("What the pass is allowed to touch", (): void => {
                    NumberedPoints([
                        { title: "Surface and accent", body: "panel tint and one restrained primary colour" },
                        { title: "Empty-state copy", body: "shortened, without changing what it says" },
                        { title: "Not the structure", body: "same components, same order, same data" },
                    ], 0, 0, 3)
                })
            }
        }
    }, "A generated screen before and after the automated aesthetics pass", "落地", "05")
}

/**
 * A slide's demo recordings, played one after another at full screen.
 *
 * The presenter arrives and the recordings take the screen in turn — each
 * played through once, in order — and the slide's own layout comes back when
 * the last of them ends. At panel size a recording is unreadable from the back
 * of a room, and on these slides the recording is the point; the layout is what
 * the presenter talks over once the sequence has run.
 *
 * Turning a clip's fill off by hand ends the run where it stands: the guard in
 * each completion handler is what stops a looping clip from re-arming it. An
 * export never arms the run at all — it captures the layout.
 *
 * `fills` and `states` are parallel: fill i is the toggle that puts the i-th
 * clip's full-screen presentation on screen, and its state is what reports that
 * that clip reached its end.
 */
@memo
function demoSequence(fills: Array<MutableState<boolean>>, states: Array<VideoViewState>): void {
    if (!requirePresoVideoAutoplay()) {
        return
    }
    const cursor = requirePresoCursor()
    const index = requirePresoSlideIndex()
    // Arriving arms the first recording; leaving the slide puts the layout back.
    RunEffect(cursor.value.slideIndex, (current: int): void => {
        // Write only on a real change: a redundant write to a MutableState still
        // invalidates, and a slide that is merely a neighbour of the current one
        // would spin a frame on every navigation — enough to cycle the export
        // frame pool out from under a capture.
        const here = current == index
        if (fills[0].value != here) {
            fills[0].value = here
        }
        if (fills.length > 1 && fills[1].value) {
            fills[1].value = false
        }
    })
    const first = states[0]
    first.onCompleted = (): void => {
        if (!fills[0].value || cursor.value.slideIndex != index) {
            return
        }
        fills[0].value = false
        if (fills.length > 1) {
            fills[1].value = true
        }
    }
    if (states.length > 1) {
        const second = states[1]
        second.onCompleted = (): void => {
            if (!fills[1].value || cursor.value.slideIndex != index) {
                return
            }
            fills[1].value = false
        }
    }
}

/**
 * One slide's notes in English, for a narration that is spoken in English over
 * captions in Chinese. ArkTS needs the record typed, and `notesByLanguage` is a
 * `Record<string, string>`, so the literal goes through here rather than being
 * spelled inline at seventeen call sites.
 */
function notesEn(text: string): Record<string, string> {
    const notes: Record<string, string> = {}
    notes["en"] = text
    return notes
}

export const gqReportDeck: PresoDeck = deckOf("UI Framework · UI Report", [
    slideOf("cover", "UI Framework team report", GqCover, 0,
        "UI Framework 团队季度业务汇报：年度方向、已交付成果与后续规划。",
        notesEn("The UI Framework team's quarterly report: the year's direction, what shipped, and what is planned.")),
    slideOf("team", "Team overview", TeamOverviewSlide, 0,
        "团队组织架构：技术方向、人力配置与关键人员。",
        notesEn("Evidence register: docs/presentation/gq-report-team-ai-evidence.md. The team owns the technical direction and also the AI-delivery operating model: people set intent, keep context and guardrails current, review evidence, and decide exceptions. Onboarding and role-change outcomes are not measured.")),
    slideOf("delivered", "Delivered in 2025", DeliveredSlide, 0,
        "2025 年交付：分层架构、增量引擎、自动生成胶水代码，以及 DSL 与编译器工作。",
        notesEn("What 2025 delivered: a layered architecture, an incremental engine, generated glue code, and the DSL and compiler work.")),
    slideOf("progress", "Progress in 2026", ProgressSlide, 0,
        "2026 年进展：Web playground、SkyFlow 窗口编排、流式生成式 UI 架构、自动化多层级界面美学改进器。",
        notesEn("Already moving in 2026: the ArkUI Web playground, the SkyFlow window effect, the streamed generative UI architecture, and the automated multi-tier UI beauty improver. Each is covered in full later in the deck.")),
    bareSlideOf("preview-directions", "Core directions (rendered page)", (): void => {
        RenderedPageSlide("demo/media/overview-core-directions.png")
    }, 0,
        "嵌入的渲染页：四大方向概览。",
        notesEn("Rendered page: Core directions overview.")),
    bareSlideOf("preview-ace", "ACE engine performance (rendered page)", (): void => {
        RenderedPageSlide("demo/media/overview-ace-perf.png")
    }, 0,
        "嵌入的渲染页：ACE 引擎性能数据与图表。",
        notesEn("Rendered page: ACE engine performance data and chart.")),
    bareSlideOf("preview-compilation", "ArkTS compiler optimizations (rendered page)", (): void => {
        RenderedPageSlide("demo/media/overview-compilation.png")
    }, 0,
        "嵌入的渲染页：ArkTS 编译优化数据。",
        notesEn("Rendered page: ArkTS compiler optimizations.")),
    slideOf("directions", "Core directions", DirectionsSlide, 0,
        "全年四个核心方向，以及各自依据的证据。",
        notesEn("The four directions for the year, each with the evidence it rests on.")),
    slideOf("dir-ace", "ACE engine performance", AcePerformanceSlide, 0,
        "面向内核调度的 UI 负载预测：在渲染开始前给出算力提示，减少丢帧。",
        notesEn("ACE engine performance: predicting UI load before the frame begins, so the kernel scheduler can raise the clock in time and drop fewer frames.")),
    slideOf("compilation", "ArkTS compiler optimizations on large codebases", CompilationSlide, 0,
        "编译期预过滤与 idlize 自动生成胶水代码：5M 行项目全量构建目标 30%。",
        notesEn("ArkTS compiler optimizations on large codebases: compile-time pre-filtering and IDLize-generated glue code, targeting a thirty percent cut in full builds of a five-million-line project.")),
    slideOf("plan-playground", "Plan in 7.1 · playground and skyflow", PlaygroundPlanSlide, 0,
        "7.1 规划：零配置 playground 与画中画/浮窗避让能力 Skyflow（已提交专利申请）。",
        notesEn("Planned for 7.1: a zero-configuration playground, and Skyflow — picture-in-picture and floating-window avoidance for real applications. A patent application for the Skyflow mechanism has been filed. The clip is the real demo on a device.")),
    slideOf("plan-headless", "Plan in 7.1 · Visual test framework", HeadlessPlanSlide, 0,
        "Visual 测试框架：36,000+ 用例从 ~48 小时降到 ~3 小时，并把回归接入 CI。",
        notesEn("Planned for 7.1: a visual test framework that takes thirty-six thousand cases from about forty-eight hours to about three, and puts regression into CI. AutoUI test migration to the visual test framework is proven.")),
    slideOf("dir-generative", "Generative UI", GenerativeUiSlide, 0,
        "Tersel DSL 相对直接 JSON 的收益：token 更少、父子流式构建、类型安全。",
        notesEn("The Tersel DSL and what it buys over raw JSON: fewer tokens, parent-first streaming, and type safety.")),
    /*slideOf("genui-streamed", "Streamed generative content", StreamedContentSlide, 0,
        "落地：流式生成内容 —— Tersel 程序逐语句下发，页面边到达边渲染。",
        notesEn("The same signage client, fed a streamed Tersel program instead of a finished JSON payload: statements arrive parent-first, so a page fills in while the rest of the program is still in flight.")), */
    slideOf("genui-chat", "Generative UI · chat", ChatDemoSlide, 0,
        "同样的生成式界面进入对话，随流式返回内联渲染。",
        notesEn("The same generated UI inside a conversation, rendered inline as it streams.")),
    slideOf("genui-ondevice", "Generative UI · on device", OnDeviceDemoSlide, 0,
        "端侧生成与评估：工具本身、生成的源码，以及度量结果的美学面板。",
        notesEn("Generation and judgement on the device: the tool, the generated source, and the aesthetics panel measuring the result.")),
    slideOf("genui-aesthetics-inpractice", "Generative UI · aesthetics in practice", AestheticsImprovementSlide, 0,
        "落地：美学改进实例 —— 同一屏生成前后对比，改动仅限表面处理与文案。",
        notesEn("One screen before and after the automated aesthetics pass: same data, same layout, nothing hand-edited. The delta is surface treatment and copy.")),
    slideOf("genui-aesthetics-targets", "Generative UI · aesthetics targets", AestheticsTargetsSlide, 0,
        "落地：美学目标 —— L0 层可度量的轴线与阈值，门控与评分带。"),
    slideOf("orchestrator", "Smarty orchestrator", OrchestratorSlide, 0,
        "架构：一条提示词进入，三条路由分流，只有 prompt 路由经过 LLM；build DAG 由会话级 daemon 编译执行。",
        notesEn("The orchestrator architecture: one prompt in, three routes out, and only the prompt route reaches a model. The agent authors a build script, and a per-session daemon compiles and evaluates it.")),
    slideOf("task-dag", "Incremental update propagation", TaskDagSlide, 0,
        "架构：增量更新传播 —— 改变 images/ 只就地刷新其下游产物，其余保持既有状态。",
        notesEn("Incremental update propagation: the artifacts already exist with their state, and a change refreshes only the part of the graph that depends on it — nothing is rebuilt from scratch, and the wave in the figure is that propagation, one level at a time.")),
    slideOf("ai-acceptance", "From generated UI to accepted work", AcceptanceSystemSlide, 0,
        "AI 交付：任务意图、项目上下文、执行验证与人工验收形成闭环。",
        notesEn("Evidence register: docs/presentation/gq-report-team-ai-evidence.md. Humans own intent, tradeoffs, and acceptance; agents execute inside project context and return observable evidence.")),
    slideOf("dir-orchestration", "UI orchestration", OrchestrationSlide, 0,
        "Haus 并行执行：多个子代理并发，UI 完成时间从 16s 降到 5s。",
        notesEn("UI orchestration. Run the same four tools serially and the screen is done in sixteen seconds; run them as parallel sub-agents and it is complete in five.")),
    slideOf("dir-agentic", "Workflow for agentic OS", AgenticSlide, 0,
        "N+2 研究：以 time to market 与 cost 为终极指标的 agentic 框架度量。",
        notesEn("The agentic framework: measured end to end, with time to market and cost as the metrics that ultimately decide whether it is worth building.")),
    slideOf("ai-second-brain-boundaries", "Second brain · context with stated limits", SecondBrainBoundariesSlide, 0,
        "AI 交付：第二大脑的维护、结构验证和已知证据边界。",
        notesEn("Evidence register: docs/presentation/gq-report-team-ai-evidence.md. The maintained vault is an implemented context control. Its metrics and structural checks do not establish onboarding outcomes, user satisfaction, currentness of every note, or AI-only authorship.")),
    slideOf("ai-second-brain", "The second brain is active project memory", SecondBrainSlide, 0,
        "AI 交付：版本化项目知识进入评审和维护流程，CI 检查其结构。",
        notesEn("Evidence register: docs/presentation/gq-report-team-ai-evidence.md. The second brain supplies project context and review criteria; structural CI does not prove every note is current or correct.")),
    slideOf("ai-grasp-benchmark", "A strong gate beats a fast blind pass", GraspBenchmarkSlide, 0,
        "AI 交付：一次计算器任务对比盲跑、Grasp 自验证和人工实现；不是通用效率结论。",
        notesEn("Evidence register: docs/presentation/gq-report-team-ai-evidence.md. One recorded calculator case: the blind, Grasp, and human calculator captures come from BENCHMARK_REPORT.html. The axis winners are case-specific; Grasp verification repaired a visual defect that a build-and-run-only lane missed. This is not a universal productivity comparison.")),
    slideOf("ai-quality", "Quality turns generated output into accepted work", QualityEvidenceSlide, 0,
        "AI 交付：当前测试资产和可追溯的智能体辅助测试工作；与未来 headless 计划分开。",
        notesEn("Evidence register: docs/presentation/gq-report-team-ai-evidence.md. Current test evidence is separate from the planned headless framework; contribution trailers prove assisted work, not AI-only authorship.")),
    slideOf("genui-cards", "Generative UI: Interactive A2UI cards", A2UICardsSlide, 0,
        "落地：交互式 A2UI 桌面卡片 —— GenUI 引擎渲染，卡片可承载游戏等交互应用，运行期零 token 消耗。",
        notesEn("In production: interactive launcher cards on the GenUI engine. The whole card lives in the A2UI v0.9 data model — a blocks game with collision, rotation and scoring in A2UI chains — so a card can host games and other interactive apps, with zero LLM token consumption at card runtime: just generate and play.")),
    slideOf("thanks", "Thank you", ThankYouSlide, 0,
        "结束页：致谢，以及公司愿景、版权与预测性陈述声明。",
        notesEn("The closing page: thank you, and the corporate vision, copyright and predictive-statements boilerplate a customer-facing deck ends on.")),
    slideOf("dir-top", "Generative UI · tree of prompts", TreeOfPromptsSlide, 0,
        "提示词树：骨架先行，子树并行生成；美学是度量而非争论。",
        notesEn("The tree of prompts: a skeleton first, then subtrees generated in parallel, with aesthetics measured rather than argued.")),
    slideOf("genui-billboard", "Generative content", BillboardDemoSlide, 0,
        "落地中的生成式内容：整屏内容由生成式 UI 实时产生，覆盖 9 个频道。",
        notesEn("Generative content in production: a signage screen whose whole payload is generated live across nine channels.")),
    slideOf("genui-solveme", "Generative UI · solveme", SolvemeDemoSlide, 0,
        "落地：solveme 解题助手 —— 生成界面作为相机流上的浮层。",
        notesEn("In production: solveme, a tablet geometry tutor. The generated interface is an overlay on the live camera, not a message in a transcript.")),
], SLIDE_WIDE, { brand: "Huawei Proprietary", label: "UI report" })

/** The deck factory a `.preso` player invokes reflectively. */
export function getPresentation(): PresoDeck {
    return gqReportDeck
}

export function getPresentationOptions(): PresentationOptions {
    return {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Fade,
        transitionDurationMs: 300,
    }
}

export function main(): void {
    // Preso decodes AV1 only, and the codec is a demo-target dependency rather
    // than a library one, so a deck that embeds video registers the backend
    // itself. Without this every video panel logs NO_DECODER_BACKEND and shows
    // an empty box.
    registerGav1Backend()
    const options = getPresentationOptions()
    options.graspUrl = getGraspProxyEnv() ?? "arkts-gqreport@localhost:4001"
    runPresentationCli(getPresentation(), options)
}
