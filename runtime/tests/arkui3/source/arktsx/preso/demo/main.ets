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
import { rememberMutableState, RepeatByArray } from "arkui.incremental.runtime"
import { registerGav1Backend } from "arktsx.video-codec-gav1"
import {
    Alignment,
    AudioPlayer,
    Column,
    Container,
    currentSlideTheme,
    deckOf,
    DenseFlow,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    Diagram,
    HighlightedText,
    HighlightedTextMode,
    FontStyle,
    getGraspProxyEnv,
    Grid,
    HorizontalAlignment,
    IconByPathSVG,
    indents,
    Markdown,
    MatrixSlide,
    PresentationOptions,
    PresoDeck,
    Quadrant,
    RevealDirection,
    RevealFrom,
    RoundedCorners,
    Row,
    runPresentationCli,
    slideOf,
    SizePolicy,
    SlideImage,
    SLIDE_WIDE,
    SlideTransitionKind,
    DenseTable,
    stroke,
    SvgIcons,
    TableSlide,
    Text,
    TextAlignment,
    TextGrid,
    TextGridCell,
    VideoPlayer,
    rememberSharedVideoState,
} from "../lib/index"

// This deck is a dense self-portrait: arktsx.preso presenting itself the way a
// Chinese corporate PBC deck does — a newspaper layout. A masthead title bar
// heads each slide; under it, several "articles" (a bold headline over dense
// body lines) and "figures" (diagrams, flows, tables) fill the page. The
// headlines are derived from each slide's own content, not a fixed template:
// one slide leads with a full-width figure and two columns of prose, another
// splits three ways, another runs a flow across the fold. The content is
// English; the visual grammar is the dense one.

// ── Cover & close ──────────────────────────────────────────────────────────

@memo
function Cover(): void {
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
            IconByPathSVG(160, SvgIcons.LightningBolt, { foreground: theme.accent })
            Text("arktsx.preso", { fontSize: theme.displaySize, color: theme.textPrimary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Container({ width: 140, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.dp(4) })
            Text("A deck-as-code framework — author in ArkTS, ship one executable, present densely.", { fontSize: theme.subtitleSize, color: theme.textSecondary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("a dense self-portrait · 2026 · one binary, one talk", { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

@memo
function Close(): void {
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
            IconByPathSVG(160, SvgIcons.Check, { foreground: theme.accent })
            Text("Ship the deck", { fontSize: theme.displaySize, color: theme.textPrimary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Container({ width: 140, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.dp(4) })
            Text("One command. One binary. One dense, beautiful talk.", { fontSize: theme.subtitleSize, color: theme.textSecondary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("arktsx.preso", { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

// ── Newspaper primitives ───────────────────────────────────────────────────

/** A single dense body line under a headline. */
@memo
function Line(text: string): void {
    const theme = currentSlideTheme()
    HighlightedText(text, theme.captionSize, theme.textSecondary, HighlightedTextMode.Line)
}

/** A newspaper "article": a bold headline over several dense body lines. */
@memo
function Article(headline: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    DenseSection(headline, (): void => {
        Column({ contentGap: theme.gap / 2, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            RepeatByArray(lines, (line: string, index: int): int => index,
                (line: string, index: int): void => { Line(line) })
        }
    })
}

/** A newspaper "figure": a caption over an art region that fills the remaining height. */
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

/** A two-column band: two articles side by side at their intrinsic height. */
@memo
function Columns(left: @memo()() => void, right: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) { left() }
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) { right() }
        }
    }
}

/** A stacked newspaper body: a column of bands filling the slide. */
@memo
function Body(content: @memo()() => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        content()
    }
}

/** A code block as plain text lines — no tokenizer, so it lays out clean at any scale. */
@memo
function CodeBlock(language: string, source: string): void {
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
            contentGap: theme.gap / 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            Text(language.toUpperCase(), { fontSize: theme.captionSize, color: theme.textMuted, letterSpacing: 1, fontFamily: theme.fontFamily, textAlign: TextAlignment.Start })
            RepeatByArray(source.split("\n"), (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    Text(line.length == 0 ? " " : line, { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, textAlign: TextAlignment.Start, widthPolicy: SizePolicy.Stretched })
                })
        }
    }
}

// ── Act I — the premise ────────────────────────────────────────────────────

@memo
function Overview(): void {
    DenseSlide("Overview · four acts", (): void => {
        TextGrid([
            { title: "Act I · The premise", items: ["A 【deck is a program】", "One 【executable】 ships the talk", "Fonts, media, code — inside the 【binary】", "Presented by its 【own runtime】"], icon: SvgIcons.LightningBolt },
            { title: "Act II · The model", items: ["Code in, 【deck out】", "One fixed 【1280×720】 design space", "Author once — scales onto any 【screen】", "One source renders to screen, PDF, MP4"], icon: SvgIcons.Settings },
            { title: "Act III · The toolkit", items: ["【Grid · matrix · table】", "A 【scaffold】 for every beat", "Every scaffold reads one 【theme store】", "Dense scaffolds pack 【many blocks】 per slide"], icon: SvgIcons.Menu },
            { title: "Act IV · In motion", items: ["【Transitions & reveals】", "Media & 【export】, drop-in", "One 【key set】 drives the whole talk", "Reveals step each block, one advance at a time"], icon: SvgIcons.Spinner },
        ], 2)
    }, "overview", "Act I")
}

@memo
function Density(): void {
    DenseSlide("Density is content", (): void => {
        TextGrid([
            { title: "Content, not a theme", items: [
                "One slide carries several blocks — a grid, a table, a matrix",
                "The same scaffolds, just more of them per slide",
                "A hero becomes a heading; a list becomes a table",
            ], icon: SvgIcons.Menu },
            { title: "Color emphasis", items: [
                "Keywords are highlighted 【red】, not enlarged",
                "【brackets】 mark the accent inside a sentence",
                "The type scale stays small and uniform",
            ], icon: SvgIcons.Star },
            { title: "Structure", items: [
                "A title bar with a hairline rule opens the slide",
                "The 【nine-grid】 and 【four-quadrant】 partition the space",
                "Numbered sections ①②③ keep the hierarchy",
            ], icon: SvgIcons.Settings },
            { title: "Economy", items: [
                "Fewer slides — each one says more",
                "A table replaces a whole bullet list",
                "Source lines and notes sit in the footer",
            ], icon: SvgIcons.Check },
        ], 2)
    }, "the dense style", "Act I")
}

const WHY_QUADRANTS: Array<Quadrant> = [
    { label: "Strength · S", title: "One executable", body: "Deterministic rendering on any machine; source you can diff, test and version; one binary to distribute.", icon: SvgIcons.Check },
    { label: "Weakness · W", title: "Needs a toolchain", body: "A build toolchain and runtime to run it — a steeper learning curve than drag-and-drop slideware.", icon: SvgIcons.Error },
    { label: "Opportunity · O", title: "Live content", body: "Live data, video and audio; AI-generated decks; export to PDF and MP4.", icon: SvgIcons.Star },
    { label: "Threat · T", title: "Incumbent habit", body: "Legacy slide tools and presenter muscle memory — the share-a-PPT habit is hard to break.", icon: SvgIcons.Alarm },
]

@memo
function Why(): void {
    MatrixSlide("A deck is a program · four-quadrant", WHY_QUADRANTS, "a SWOT of decks-as-programs", "Act I")
}

@memo
function Numbers(): void {
    DenseTable("By the numbers",
        ["Metric", "Value", "Meaning"],
        [
            ["Executable", "1", "One binary ships the whole deck"],
            ["Design space", "1280×720", "Fixed coordinates; scales, never reflows"],
            ["Transitions", "5", "Fade / Slide / SlideUp / Zoom / None"],
            ["Reveal directions", "8", "Four edges + fade + none + zoom + spin"],
            ["Golden tests", "11", "Headless PNG regression baselines"],
            ["Unit tests", "33", "Navigation & key semantics"],
            ["Density profiles", "2", "spacious & dense — content-bound, not a toggle"],
            ["Dense scaffolds", "5", "title bar · grid · matrix · table · emphasis"],
        ], "the premise", "Act II")
}

// ── Act II — the authoring model ───────────────────────────────────────────

@memo
function Pipeline(): void {
    DenseSlide("From source to screen", (): void => {
        Body((): void => {
            DenseSection("The pipeline", (): void => {
                DenseFlow(["prompt", ".ets source", ".abc bytecode", "memo tree", "reveal on screen"])
            })
            Columns(
                (): void => {
                    Article("Author", [
                        "Each slide is one named 【@memo function】",
                        "fragmentCount declares its 【build steps】",
                        "Content is code — you can diff and test it",
                        "Reveal(at) gates each step's appearance",
                    ])
                },
                (): void => {
                    Article("Compile", [
                        "The memo plugin rewrites every 【callsite】",
                        "One .abc bytecode ships the whole deck",
                        "Fonts and media travel inside the 【binary】",
                        "Strict ArkTS — no runtime surprises",
                    ])
                },
            )
            Columns(
                (): void => {
                    Article("Run", [
                        "The runtime builds a reactive 【memo tree】",
                        "Damage-based redraw — only dirty regions repaint",
                        "One fixed 1280×720 space scales onto any window",
                        "Reveal fragments step each block",
                    ])
                },
                (): void => {
                    Article("Ship", [
                        "One executable carries fonts and media",
                        "exportDeckToPdf renders a vector document",
                        "exportDeckToVideo narrates the MP4",
                        "The deck and the document are one source",
                    ])
                },
            )
        })
    }, "the authoring model", "Act II")
}

const ARCH_SOURCE: string = `flowchart TD
    Deck[PresoDeck] --> Player[DeckPlayer]
    Player --> Viewport[SlideViewport]
    Player --> Page[AnimatedContent]
    Slide["@memo slide + Reveal"] --> Page
    Keys[KeyboardEvent] --> Player
    Player --> Cursor[SlideCursor]
    Cursor --> Reveal[Reveal fragments]`

@memo
function Architecture(): void {
    DenseSlide("The runtime model", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("The player", [
                        "DeckPlayer owns the 【cursor】 and the page transitions",
                        "One key set drives the whole talk",
                        "Damage-based, 【incremental】 redraw",
                    ])
                },
                (): void => {
                    Article("The viewport", [
                        "Slides are laid out at a fixed 【1280×720】 space",
                        "The player scales it onto any window",
                        "Transform-aware partial repaint",
                    ])
                },
            )
            Figure("How a deck flows", (): void => {
                Diagram(ARCH_SOURCE)
            })
        })
    }, "deck, player, viewport, reveal", "Act II")
}

const SEQUENCE_SOURCE: string = `sequenceDiagram
    participant P as Presenter
    participant K as DeckPlayer
    participant C as Cursor
    participant S as Slide
    P->>K: press Right
    K->>C: advance()
    C-->>K: next slide + fragment
    K->>S: render
    S-->>K: reveal blocks`

@memo
function SequenceNav(): void {
    DenseSlide("Navigation", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("The keys", [
                        "Right / Down / Space — 【advance】",
                        "Home / End — 【first and last】",
                        "Digits + Enter — 【jump to a slide】",
                    ])
                },
                (): void => {
                    Article("The cursor step", [
                        "Every advance is a pure 【cursor step】",
                        "A step yields a slide plus a fragment",
                        "Tap-to-advance and keys share one path",
                    ])
                },
            )
            Figure("A key press, in sequence", (): void => {
                Diagram(SEQUENCE_SOURCE)
            })
        })
    }, "a key press, in sequence", "Act II")
}

const STATE_SOURCE: string = `flowchart LR
    A(( )) --> P[Presenting]
    P --> O[Overview: O]
    P --> B[Blank: B/W]
    P --> F[Fullscreen: F]
    P --> Z(( ))`

@memo
function PlayerStates(): void {
    DenseSlide("Player states", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("Presenting", [
                        "The base state — slides advance and reveal",
                        "Overlays dismiss on 【Escape】",
                    ])
                },
                (): void => {
                    Article("Overlays", [
                        "O — 【overview】 of every slide",
                        "B / W — 【blank】 black or white",
                        "F — 【fullscreen】 window chrome",
                    ])
                },
            )
            Figure("One closed state machine", (): void => {
                Diagram(STATE_SOURCE)
            })
        })
    }, "presenting, overview, blank, fullscreen", "Act II")
}

// ── Act III — the toolkit ──────────────────────────────────────────────────

const TOOLKIT_CELLS: Array<TextGridCell> = [
    { title: "CoverSlide", items: ["hero cover", "centered title"], icon: SvgIcons.Home },
    { title: "SectionDivider", items: ["section break", "big number"], icon: SvgIcons.Mirror },
    { title: "QuoteSlide", items: ["pull-quote", "with attribution"], icon: SvgIcons.Info },
    { title: "BulletSlide", items: ["bullet list", "staggered reveal"], icon: SvgIcons.Check },
    { title: "StatSlide", items: ["big numbers", "count-up animation"], icon: SvgIcons.Thermometer },
    { title: "StepsSlide", items: ["process steps", "numbered walk-through"], icon: SvgIcons.RunningPerson },
    { title: "MatrixSlide", items: ["four-quadrant", "SWOT analysis"], icon: SvgIcons.Settings },
    { title: "DenseTable", items: ["data table", "fills the full slide"], icon: SvgIcons.Calendar },
    { title: "TextGrid", items: ["nine-grid", "this very slide"], icon: SvgIcons.Menu },
]

@memo
function Toolkit(): void {
    DenseSlide("The toolkit", (): void => {
        TextGrid(TOOLKIT_CELLS, 3)
    }, "scaffolds for every beat", "Act III")
}

const DENSE_MAP_SOURCE: string = `flowchart TD
    Dense[DenseSlide] --> Grid[Grid + TextGrid]
    Dense --> Matrix[MatrixSlide]
    Dense --> Table[DenseTable]
    Dense --> Rich[DenseText]
    Grid --> Cells[text cells]
    Matrix --> Quad[quadrants]
    Table --> Rows[stretched rows]
    Rich --> Emphasis[emphasis]`

@memo
function DenseMap(): void {
    DenseSlide("The dense map", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("Grid & TextGrid", [
                        "Fixed N-column cells, laid out 【row-major】",
                        "A partial last row stays 【aligned】",
                        "Icons and 【accent titles】 lead each cell",
                    ])
                },
                (): void => {
                    Article("Matrix & Table", [
                        "A 2×2 【quadrant】 for SWOT-style analysis",
                        "A table with an 【accent header】 row",
                        "Body rows stretch to fill the slide",
                    ])
                },
            )
            Figure("One banner, four scaffolds", (): void => {
                Diagram(DENSE_MAP_SOURCE)
            })
        })
    }, "one banner, four scaffolds", "Act III")
}

const CLASS_SOURCE: string = `flowchart LR
    Deck["PresoDeck<br/>title: string<br/>slides: PresoSlide[]"] -->|has| Slide["PresoSlide<br/>id: string<br/>fragmentCount: int"]
    Cursor["SlideCursor<br/>slideIndex: int<br/>fragment: int"] -->|points at| Slide
    Slide -->|reads| Theme["SlideTheme<br/>accent: Color<br/>gutter: int"]`

@memo
function CoreTypes(): void {
    DenseSlide("The core types", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("The deck", [
                        "A 【title】 plus an ordered list of slides",
                        "A deck is data you can serialize",
                    ])
                },
                (): void => {
                    Article("The cursor", [
                        "A 【slide + fragment】 pair",
                        "Reveal gates each fragment's appearance",
                    ])
                },
            )
            Figure("The object model", (): void => {
                Diagram(CLASS_SOURCE)
            })
        })
    }, "deck, slide, cursor, theme", "Act III")
}

@memo
function Theming(): void {
    DenseTable("Design tokens",
        ["Role", "Token", "Meaning"],
        [
            ["Background", "background", "page ground"],
            ["Surface", "surface", "card fill"],
            ["Accent", "accent", "brand red #C4161D"],
            ["Primary text", "textPrimary", "headings"],
            ["Secondary text", "textSecondary", "body"],
            ["Muted text", "textMuted", "captions & notes"],
            ["Accent alt", "accentAlt", "soft red emphasis"],
            ["On accent", "onAccent", "text over the accent color"],
        ], "one object restyles the deck", "Act III")
}

const THEME_SOURCE: string = `flowchart LR
    Theme[Theme] --> Colors[Colors]
    Theme --> Type[Typography]
    Theme --> Shapes[Shapes]
    Theme --> Spacing[ThemeSpacing]
    Colors --> SlideTheme[SlideTheme]
    Type --> SlideTheme
    Shapes --> SlideTheme
    Spacing --> SlideTheme
    SlideTheme --> Scaffolds[scaffolds read tokens]`

@memo
function ThemeFlow(): void {
    DenseSlide("One theme store", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("Palettes", [
                        "Five palettes — midnight, light, aurora, 【Huawei】",
                        "Each palette ships at two 【density】 profiles",
                        "Radius stays a palette property",
                    ])
                },
                (): void => {
                    Article("Refacing", [
                        "themeWithFont re-faces a theme for 【CJK】",
                        "The font threads into every scaffold's Text",
                        "Swap one object — the deck restyles",
                    ])
                },
            )
            Figure("Tokens flow into every scaffold", (): void => {
                Diagram(THEME_SOURCE)
            })
        })
    }, "tokens flow into every scaffold", "Act III")
}

const DATA_SCHEMA_SOURCE: string = `flowchart LR
    Deck["DeckConfig<br/>title: string<br/>theme: string"] -->|has slides| Slide["SlideData<br/>kind: string<br/>title: string"]
    Slide -->|has nodes| Node["LayoutNode<br/>type: string<br/>value: string"]`

@memo
function DataSchema(): void {
    DenseSlide("The data schema", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("The model", [
                        "DeckConfig declares the 【theme and transition】",
                        "SlideData describes 【one slide】",
                        "LayoutNode is a 【custom tree node】",
                    ])
                },
                (): void => {
                    Article("The edges", [
                        "A deck 【has many】 slides",
                        "A slide 【has many】 layout nodes",
                        "A kind maps onto a 【scaffold, 1:1】",
                    ])
                },
            )
            Figure("Entities and their edges", (): void => {
                Diagram(DATA_SCHEMA_SOURCE)
            })
        })
    }, "the data-driven model", "Act III")
}

const MEMO_DSL_SOURCE: string = `@memo
function QSlide(rows: Array<Stat>): void {
  const n = rememberMutableState(0)
  DenseSlide("Q3", () => {
    Column {
      DenseSection("Topline") { EmphasizedText("【+24%】") }
      RepeatByArray(rows, (r, i) => i, r => StatRow(r))
      DenseFlow(["book", "close", "report"])
    }
  }, "results", "Act II")
}
deckOf("Q3", [slideOf("q3", "Q", () => QSlide(ROWS), 4)], SLIDE_WIDE)`

const DATA_DSL_SOURCE: string = `deckFromData({
  title: "Talk", theme: "dense-huawei",
  slides: [
    { kind: "cover", title: "Title" },
    { kind: "matrix", quadrants: [
        { label: "S", title: "One", icon: "Check" } ] },
    { kind: "grid", columns: 3, cells: [
        { title: "Card", items: ["a", "b"], icon: "Home" } ] },
  ],
})`

@memo
function SlideDsl(): void {
    DenseSlide("Two ways to author", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("Code authoring", [
                        "Each slide is a 【named @memo function】",
                        "deckOf assembles them into a deck",
                    ])
                },
                (): void => {
                    Article("Data authoring", [
                        "deckFromData reads plain 【structured data】",
                        "A kind maps onto a scaffold, 1:1",
                    ])
                },
            )
            Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                const theme = currentSlideTheme()
                Row({
                    contentGap: theme.gap,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    Container({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        stroke: stroke(1, theme.surfaceBorder),
                        corners: RoundedCorners.dp(theme.radius),
                    }) {
                        Markdown("```typescript\n" + MEMO_DSL_SOURCE + "\n```", {
                            codeBackgroundColor: theme.surface,
                            codeFontSize: theme.captionSize,
                        })
                    }
                    Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                        CodeBlock("json", DATA_DSL_SOURCE)
                    }
                }
            }
        })
    }, "code or data — the same deck", "Act III")
}

@memo
function DeckPie(): void {
    DenseSlide("Deck composition", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("By kind", [
                        "Diagrams and tables carry the 【deep-dives】",
                        "Grids hold the overview and the toolkit",
                        "A matrix and a cover bookend the deck",
                    ])
                },
                (): void => {
                    Article("By reuse", [
                        "Every figure is 【regression-checked】",
                        "Slides share the newspaper skeleton",
                        "Notes double as the video voiceover",
                    ])
                },
            )
            Figure("Deck composition · legend", (): void => {
                TextGrid([
                    { title: "covers", items: ["2 slides"], icon: SvgIcons.Home },
                    { title: "grids", items: ["3 slides"], icon: SvgIcons.Menu },
                    { title: "tables", items: ["3 slides"], icon: SvgIcons.Calendar },
                    { title: "matrix", items: ["1 slide"], icon: SvgIcons.Star },
                    { title: "diagrams", items: ["7 slides"], icon: SvgIcons.Settings },
                    { title: "other", items: ["4 slides"], icon: SvgIcons.Info },
                ], 3)
            })
        })
    }, "this deck, counted by kind", "Act III")
}

// ── Act IV — in motion ─────────────────────────────────────────────────────

@memo
function EffectLine(text: string): void {
    const theme = currentSlideTheme()
    Text(text, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily })
}

@memo
function Effects(): void {
    const theme = currentSlideTheme()
    DenseSlide("In motion", (): void => {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                Column({
                    contentGap: theme.gap * 2,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    RevealFrom(1, RevealDirection.Fade) { EffectLine("Fade — a smooth dissolve") }
                    RevealFrom(2, RevealDirection.Left) { EffectLine("Slide — a directional push") }
                    RevealFrom(3, RevealDirection.Zoom) { EffectLine("Zoom — a scale-in") }
                    RevealFrom(4, RevealDirection.Spin) { EffectLine("Spin — a settle-in") }
                }
            }
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                Article("The reveal directions", [
                    "Eight directions — four edges, fade, none, zoom, spin",
                    "Reveal(at) steps a block on each 【advance】",
                    "RevealFrom(at, dir) adds a 【directional】 entrance",
                    "Bullets(items) auto-staggers a 【list】",
                ])
            }
        }
    }, "one reveal per advance", "Act IV")
}

@memo
function Export(): void {
    DenseSlide("Export & media", (): void => {
        TextGrid([
            { title: "PDF", items: ["exportDeckToPdf", "Vector, one page per slide", "SkPicture into PdfDocument"], icon: SvgIcons.Save },
            { title: "MP4", items: ["exportDeckToVideo", "Narrated, one segment per slide", "edge-tts voices, ffmpeg muxes"], icon: SvgIcons.Spinner },
            { title: "PPTX", items: ["On the roadmap", "Text, tables, diagrams map naturally"], icon: SvgIcons.Calendar },
            { title: "Video", items: ["AutoVideo", "AV1 codec, drop-in", "Autoplays on its slide"], icon: SvgIcons.RunningPerson },
            { title: "Audio", items: ["AutoAudio", "Autoplays, released on leave", "Six voices in one clip"], icon: SvgIcons.MusicNotes },
            { title: "Narration", items: ["edge-tts narration", "Notes voiced live and in the MP4"], icon: SvgIcons.Microphone },
        ], 3)
    }, "ship the deck as a file", "Act IV")
}

@memo
function Media(): void {
    const fill = rememberMutableState<boolean>(false)
    // One state shared by the grid cell and the full-slide player, so ⤡/⛶
    // switches presentation without reloading the clip.
    const video = rememberSharedVideoState()
    if (fill.value) {
        // Full-slide video playback; the control bar's ⤡ button returns to the grid.
        VideoPlayer("demo/bigbuckbunny.mp4", 1280, 720, { fill: fill, state: video })
    } else {
        DenseSlide("Media, drop-in", (): void => {
            Grid([
                {
                    title: "Video",
                    icon: SvgIcons.RunningPerson,
                    content: (): void => {
                        const theme = currentSlideTheme()
                        Container({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                            corners: RoundedCorners.dp(16),
                            stroke: stroke(1, theme.surfaceBorder),
                            backgroundColor: theme.surface,
                            padding: indents(8),
                        }) {
                            VideoPlayer("demo/bigbuckbunny.mp4", 320, 180, { fill: fill, stretch: true, state: video })
                        }
                    },
                },
                {
                    title: "Audio",
                    icon: SvgIcons.MusicNotes,
                    content: (): void => {
                        const theme = currentSlideTheme()
                        Column({ contentGap: theme.gap, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                            Text("six-voices.mp3 · six languages", { fontSize: theme.captionSize, color: theme.textMuted })
                            AudioPlayer("demo/six-voices.mp3")
                        }
                    },
                },
                {
                    title: "Image",
                    icon: SvgIcons.Home,
                    content: (): void => {
                        const theme = currentSlideTheme()
                        Container({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                            corners: RoundedCorners.dp(16),
                            stroke: stroke(1, theme.surfaceBorder),
                            backgroundColor: theme.surface,
                            padding: indents(8),
                        }) {
                            SlideImage("demo/cat.jpg", 0, 0)
                        }
                    },
                },
                {
                    title: "Notes",
                    icon: SvgIcons.Info,
                    content: (): void => {
                        const theme = currentSlideTheme()
                        Column({ contentGap: theme.gap / 2, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentHorizontalAlignment: HorizontalAlignment.Start }) {
                            HighlightedText("Play/pause on demand — the 【presenter】 controls playback", theme.captionSize, theme.textSecondary, HighlightedTextMode.Line)
                            Text("Video: a 460 KB AV1 loop, drop-in", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Start })
                            Text("Audio: six edge-tts voices in one clip", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Start })
                            Text("Image: framed with the theme radius", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Start })
                            Text("Bundled media travels inside the .preso", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Start })
                        }
                    },
                },
            ], 2)
        }, "video · audio · image", "Act IV")
    }
}

// Notes double as the video voiceover (edge-tts narrates them for the MP4).
const demoDeck: PresoDeck = deckOf("arktsx.preso", [
    slideOf("cover", "Self-portrait", Cover, 0,
        "arktsx.preso — a presentation framework where a deck is a program. Author in ArkTS, ship one executable, render identically on every screen."),
    slideOf("overview", "Four acts", Overview, 0,
        "Four acts in one grid: why a deck should be a program, how code becomes slides, the toolkit, and motion."),
    slideOf("density", "Density is content", Density, 0,
        "Density is content. More blocks per slide, keywords emphasized by color — the grammar of a serious corporate deck."),
    slideOf("why", "Why, as a matrix", Why, 0,
        "A deck-as-a-program, in four quadrants: deterministic, diffable, alive with live data, and one binary to distribute."),
    slideOf("numbers", "By the numbers", Numbers, 0,
        "The pitch in numbers — and every figure here is regression-checked by the framework's own test suite."),
    slideOf("pipeline", "Source to screen", Pipeline, 0,
        "From idea to screen in four hops: source, compiler, bytecode, and a reactive memo tree."),
    slideOf("architecture", "The runtime model", Architecture, 0,
        "The runtime model: a deck flows through the player, viewport, and cursor into fragments — damage-based and incremental."),
    slideOf("sequence", "Navigation", SequenceNav, 0,
        "A key press, traced end to end: presenter, player, cursor, slide — pure, predictable navigation."),
    slideOf("state", "Player states", PlayerStates, 0,
        "One small, closed state machine: presenting, overview, blank, fullscreen. No hidden modes."),
    slideOf("toolkit", "The toolkit", Toolkit, 0,
        "Nine scaffolds in a nine-grid — a scaffold for every beat of a talk, all reading one theme."),
    slideOf("dense-map", "The dense map", DenseMap, 0,
        "One banner, four dense scaffolds: grid, matrix, table, and inline emphasis."),
    slideOf("core-types", "The core types", CoreTypes, 0,
        "The whole model in four types: a deck, a slide, a cursor, a theme. Small enough to reason about."),
    slideOf("theming", "Design tokens", Theming, 0,
        "One token store — colors, radii, type scale, gutters. Swap one object, and the entire deck restyles."),
    slideOf("theme-flow", "One theme store", ThemeFlow, 0,
        "Tokens flow from the theme into every scaffold. One source of truth."),
    slideOf("data-schema", "The data schema", DataSchema, 0,
        "Author decks as plain structured data — the same scaffolds, no code required."),
    slideOf("slide-dsl", "The slide DSL", SlideDsl, 0,
        "Two ways to author: code for full control, or data for speed. The same deck either way."),
    slideOf("deck-pie", "Deck composition", DeckPie, 0,
        "This very deck, counted by kind — twenty slides, five scaffold families."),
    slideOf("effects", "In motion", Effects, 4,
        "Reveals step each block, one per advance: fade, slide, zoom, spin."),
    slideOf("export", "Export & media", Export, 0,
        "Ship the deck as a file: vector PDF, narrated MP4, and the audio and video that play inside."),
    slideOf("media", "Media, drop-in", Media, 0,
        "Video, audio and image, drop-in — presenter-controlled playback with play/pause."),
    slideOf("close", "Ship the deck", Close, 0,
        "One command. One binary. One beautiful talk. Ship the deck."),
], SLIDE_WIDE, { brand: "arktsx.preso", label: "dense deck · self-portrait" })

/** The deck factory a `.preso` player invokes reflectively — pure content, no presentation logic. */
export function getPresentation(): PresoDeck {
    return demoDeck
}

/** The deck's intrinsic presentation options (theme, transition) so the player renders it as authored. */
export function getPresentationOptions(): PresentationOptions {
    return {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Zoom,
        transitionDurationMs: 450,
    }
}

export function main(): void {
    // The demo's media slides play AV1/MP3, so register the codec backend here.
    // (The .preso player registers its own backend; getPresentation stays codec-free.)
    registerGav1Backend()
    const options = getPresentationOptions()
    // The standalone demo is grasp-drivable out of the box; GRASP_PROXY overrides.
    options.graspUrl = getGraspProxyEnv() ?? "arkts-presodemo@localhost:4001"
    runPresentationCli(getPresentation(), options)
}
