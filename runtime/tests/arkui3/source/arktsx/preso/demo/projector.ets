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
    Alignment,
    Chart,
    ChartSeries,
    ChartType,
    Column,
    Container,
    currentSlideTheme,
    deckOf,
    DenseFlow,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    DENSE_MIDNIGHT_THEME,
    Diagram,
    EmphasizedText,
    FontStyle,
    getGraspProxyEnv,
    HorizontalAlignment,
    IconByPathSVG,
    indents,
    PresentationOptions,
    PresoDeck,
    ProvideSlideTheme,
    RoundedCorners,
    Row,
    runPresentationCli,
    slideOf,
    SizePolicy,
    SLIDE_WIDE,
    SlideTransitionKind,
    stroke,
    SvgIcons,
    Table,
    Text,
    TextAlignment,
    TextGrid,
    TextGridCell,
    VerticalAlignment,
} from "../lib/index"

// The Smarty Projector pitch: prompt-defined generative UI channels for the
// school big screen. A teacher types a topic; smarty accumulates web search,
// the school library and news wires into a live, curriculum-matched channel;
// the billboard client (a2ui-billboard) projects it fullscreen. Dense Huawei
// corporate grammar throughout — the same visual language as preso's dense
// self-portrait, applied to the projector story on branch ni/projector.

// ── Icons (24x24 Material paths, same source as the framework set) ─────────

const ICON_BOOK: string = 'M21 5c-1.11-.35-2.33-.5-3.5-.5-1.95 0-4.05.4-5.5 1.5-1.45-1.1-3.55-1.5-5.5-1.5S2.45 4.9 1 6v14.65c0 .25.25.5.5.5.1 0 .15-.05.25-.05C3.1 20.45 5.05 20 6.5 20c1.95 0 4.05.4 5.5 1.5 1.35-.85 3.8-1.5 5.5-1.5 1.65 0 3.35.3 4.75 1.05.1.05.15.05.25.05.25 0 .5-.25.5-.5V6c-.6-.45-1.25-.75-2-1zm0 13.5c-1.1-.35-2.3-.5-3.5-.5-1.7 0-4.15.65-5.5 1.5V8c1.35-.85 3.8-1.5 5.5-1.5 1.2 0 2.4.15 3.5.5v11.5z'
const ICON_SCREEN: string = 'M21 2H3c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h7l-2 3v1h8v-1l-2-3h7c1.1 0 2-.9 2-2V4c0-1.1-.9-2-2-2zm0 14H3V4h18v12z'
const ICON_LAYERS: string = 'M11.99 18.54l-7.37-5.73L3 14.07l9 7 9-7-1.63-1.27-7.38 5.74zM12 16l7.36-5.73L21 9l-9-7-9 7 1.63 1.27L12 16z'
const ICON_SHIELD: string = 'M12 1L3 5v6c0 5.55 3.84 10.74 9 12 5.16-1.26 9-6.45 9-12V5l-9-4zm-2 16l-4-4 1.41-1.41L10 14.17l6.59-6.59L18 9l-8 8z'
const ICON_TARGET: string = 'M12 8c-2.21 0-4 1.79-4 4s1.79 4 4 4 4-1.79 4-4-1.79-4-4-4zm8.94 3c-.46-4.17-3.77-7.48-7.94-7.94V1h-2v2.06C6.83 3.52 3.52 6.83 3.06 11H1v2h2.06c.46 4.17 3.77 7.48 7.94 7.94V23h2v-2.06c4.17-.46 7.48-3.77 7.94-7.94H23v-2h-2.06zM12 19c-3.87 0-7-3.13-7-7s3.13-7 7-7 7 3.13 7 7-3.13 7-7 7z'
const ICON_TREND: string = 'M16 6l2.29 2.29-4.88 4.88-4-4L2 16.59 3.41 18l6-6 4 4 6.3-6.29L22 12V6z'
const ICON_CYCLE: string = 'M12 6v3l4-4-4-4v3c-4.42 0-8 3.58-8 8 0 1.57.46 3.03 1.24 4.26L6.7 14.8c-.45-.83-.7-1.79-.7-2.8 0-3.31 2.69-6 6-6zm6.76 1.74L17.3 9.2c.44.84.7 1.79.7 2.8 0 3.31-2.69 6-6 6v-3l-4 4 4 4v-3c4.42 0 8-3.58 8-8 0-1.57-.46-3.03-1.24-4.26z'
const ICON_GRAD: string = 'M5 13.18v4L12 21l7-3.82v-4L12 17l-7-3.82zM12 3L1 9l11 6 9-4.91V17h2V9L12 3z'
const ICON_PLAY: string = 'M8 5v14l11-7z'
const ICON_FILTER: string = 'M10 18h4v-2h-4v2zM3 6v2h18V6H3zm3 7h12v-2H6v2z'
const ICON_GRID: string = 'M3 3h8v8H3V3zm10 0h8v8h-8V3zM3 13h8v8H3v-8zm10 0h8v8h-8v-8z'
const ICON_SPARK: string = 'M19 9l1.25-2.75L23 5l-2.75-1.25L19 1l-1.25 2.75L15 5l2.75 1.25L19 9zm-7.5.5L9 4 6.5 9.5 1 12l5.5 2.5L9 20l2.5-5.5L17 12l-5.5-2.5zM19 15l-1.25 2.75L15 19l2.75 1.25L19 23l1.25-2.75L23 19l-2.75-1.25L19 15z'

// ── Newspaper primitives (the dense self-portrait's idiom) ──────────────────

/** A single dense body line with 【…】 red-keyword emphasis. */
@memo
function Line(text: string): void {
    const theme = currentSlideTheme()
    EmphasizedText(text, theme.captionSize, theme.textSecondary)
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

/** A bordered panel of left-aligned lines — the teacher's prompt card. */
@memo
function PromptPanel(label: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.accent),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Column({
            contentGap: theme.gap / 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            Text(label, { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD, textAlign: TextAlignment.Start })
            RepeatByArray(lines, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    Text(line, { fontSize: theme.bodySize, color: theme.textPrimary, fontFamily: theme.fontFamily, textAlign: TextAlignment.Start, widthPolicy: SizePolicy.Stretched })
                })
        }
    }
}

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
            IconByPathSVG(150, ICON_SCREEN, { foreground: theme.accent })
            Text("Smarty Projector", { fontSize: theme.displaySize, color: theme.textPrimary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Container({ width: 140, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.dp(4) })
            Text("Prompt-defined generative UI channels for the classroom big screen.", { fontSize: theme.subtitleSize, color: theme.textSecondary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("smarty accumulates web search · school libraries · news — the channel stays current all term", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("arktsx.a2ui-billboard · smarty billboard watch · ni/projector · 2026", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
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
            IconByPathSVG(150, ICON_TARGET, { foreground: theme.accent })
            Text("One prompt in. A channel for the term.", { fontSize: theme.displaySize, color: theme.textPrimary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Container({ width: 140, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.dp(4) })
            Text("Actual · relevant · content-rich — by construction: the prompt constrains the rundown, curation ranks against it, validation guards the screen.", { fontSize: theme.subtitleSize, color: theme.textSecondary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("npm run demo:projector -C arktsx/preso · /smarty/ws/billboard", { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
        }
    }
}

// ── Act I — the premise ────────────────────────────────────────────────────

const AGENDA_CELLS: Array<TextGridCell> = [
    { title: "01 · The problem", items: ["Classroom media is 【static】", "Decks freeze at 【authoring time】", "Prep cost falls on the 【teacher】"], icon: SvgIcons.Clock },
    { title: "02 · The idea", items: ["【One prompt】 defines a channel", "Smarty 【accumulates】 continuously", "A projection that 【stays current】"], icon: ICON_SPARK },
    { title: "03 · Architecture", items: ["The full path, prompt to 【pixel】", "Agent · sources · composer · watch", "One 【WebSocket】 carries the deck"], icon: ICON_LAYERS },
    { title: "04 · Safe generative UI", items: ["The LLM picks from a 【closed catalog】", "Output is 【schema-validated】", "Deterministic 【fallback】 — never blank"], icon: ICON_SHIELD },
    { title: "05 · The channel", items: ["A lesson, scheduled like a 【broadcast】", "【90 s】 ticks · dwell rotation", "Lifecycle: accumulate → 【decay】"], icon: ICON_PLAY },
    { title: "06 · Status & roadmap", items: ["Client + server are 【already live】", "Phase 1 — prompt channels", "Phase 3 — the school 【fleet】"], icon: ICON_TREND },
]

@memo
function Agenda(): void {
    DenseSlide("Agenda · six beats", (): void => {
        TextGrid(AGENDA_CELLS, 3)
    }, "what this deck covers", "Act I")
}

const PROBLEM_CELLS: Array<TextGridCell> = [
    { title: "Stale by default", items: [
        "Slides and videos are fixed at 【authoring time】",
        "Nothing on screen follows 【this week's】 events",
        "The world updates daily; the deck never does",
    ], icon: SvgIcons.Clock },
    { title: "Prep burns the teacher", items: [
        "Every topical lesson means 【assembling media】",
        "Hunt diagrams, check sources, format slides",
        "Hours per topic — spent on 【packaging】",
    ], icon: SvgIcons.Person },
    { title: "One size fits none", items: [
        "The same deck fronts 【every class and level】",
        "It cannot level its 【language】 or deepen",
        "No locale, no pace, no 【follow-up】",
    ], icon: ICON_LAYERS },
]

@memo
function Problem(): void {
    DenseSlide("The problem — classroom media is static, the subject isn't", (): void => {
        Body((): void => {
            TextGrid(PROBLEM_CELLS, 3)
            Article("The gap is the pipeline, not the display", [
                "A class studies 【photosynthesis】 the week a solar-generation record is broken — the screen still shows a deck authored 【three years ago】",
                "What is missing is a feed that 【accumulates】, 【curates】 and 【renders itself】 — continuously, on the big screen already hanging in the room",
            ])
        })
    }, "three failure modes of static classroom media", "Act I")
}

const PROMISE_CELLS: Array<TextGridCell> = [
    { title: "Actual", items: [
        "【Live data】 and this week's events",
        "Not a frozen snapshot — a 【feed】",
        "The channel changes when the 【world】 does",
    ], icon: SvgIcons.LightningBolt },
    { title: "Relevant", items: [
        "Matched to the 【topic】 and 【grade】",
        "Ranked against the teacher's prompt",
        "Aligned to what is studied 【right now】",
    ], icon: ICON_TARGET },
    { title: "Content-rich", items: [
        "Diagrams · stats · timelines · 【news ticks】",
        "A full 【broadcast】, not bullet text",
    ], icon: ICON_LAYERS },
]

@memo
function Idea(): void {
    DenseSlide("The idea — one prompt in, a living channel out", (): void => {
        Body((): void => {
            PromptPanel("TEACHER · CHANNEL PROMPT", [
                "Grade 7 biology — photosynthesis.",
                "Chapter 4 test on Friday; cover light reactions and",
                "the carbon cycle. Tie in this week's energy news.",
                "Bilingual class — keep examples local.",
            ])
            DenseFlow(["Prompt", "Smarty agent", "Themed channel", "Projection"])
            TextGrid(PROMISE_CELLS, 3)
        })
    }, "projection starts with the prompt", "Act I")
}

// ── Act II — the machinery ─────────────────────────────────────────────────

const ARCH_SOURCE: string = `flowchart LR
    subgraph smarty[smarty server]
        A[Agent loop — plans the rundown] --> S[Source connectors]
        S --> C[Curate and synthesize]
        C --> G[A2UI composer — LLM]
        G --> W[Feed watch — 90 s ticks]
    end
    T[Teacher prompt] --> A
    W --> B[Billboard client]
    B --> P((Big screen))`

@memo
function Architecture(): void {
    DenseSlide("System architecture — from prompt to pixel", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("Transport", [
                        "【/smarty/ws/billboard】 — the endpoint types the session",
                        "Init carries client, catalog and 【screen 1920×1080】",
                        "ui_update streams surfaces down; 【actions】 go up",
                    ])
                },
                (): void => {
                    Article("Sources", [
                        "【Web search】 — current figures, explanations, data",
                        "【School library】 — the licensed, canonical spine",
                        "【News wires】 — the actual in the promise",
                    ])
                },
            )
            Figure("The full path", (): void => {
                Diagram(ARCH_SOURCE)
            })
        })
    }, "every box below the teacher already runs on ni/projector", "Act II")
}

const CATALOG_CELLS: Array<TextGridCell> = [
    { title: "SlideCanvas", items: ["1920×1080 design space"], icon: ICON_SCREEN },
    { title: "DisplayText", items: ["title · subtitle · body roles"], icon: SvgIcons.Menu },
    { title: "Kicker", items: ["accent bar + label"], icon: SvgIcons.Info },
    { title: "KpiStat", items: ["count-up + trend"], icon: ICON_TREND },
    { title: "StatRow", items: ["step-down stat lineup"], icon: ICON_TREND },
    { title: "Panel / PanelRow", items: ["bordered cells"], icon: SvgIcons.Home },
    { title: "Callout", items: ["accent-edged note"], icon: SvgIcons.Check },
    { title: "Background", items: ["aurora / fluid shader"], icon: SvgIcons.Star },
    { title: "Chart", items: ["themed line + bar"], icon: ICON_TREND },
    { title: "StepsFlow", items: ["ordered steps"], icon: ICON_FILTER },
    { title: "Quote", items: ["quote + attribution"], icon: SvgIcons.Info },
    { title: "SplitLayout", items: ["two-cell composition"], icon: ICON_LAYERS },
    { title: "Marquee", items: ["continuous scroll strip"], icon: ICON_PLAY },
    { title: "Clock", items: ["time · date · datetime"], icon: SvgIcons.Clock },
    { title: "Rotator", items: ["crossfade dwell carousel"], icon: ICON_CYCLE },
    { title: "+ a2ui base", items: ["columns · text · actions"], icon: ICON_GRID },
]

@memo
function Composition(): void {
    DenseSlide("Generative UI, safe by construction", (): void => {
        Body((): void => {
            Columns(
                (): void => {
                    Article("The composition loop", [
                        "Each tick compacts the curated facts into a 【data digest】",
                        "The 【LLM】 drafts a screen as JSON from the catalog reference",
                        "Draft is 【structurally validated】 — or the deterministic template renders the digest",
                    ])
                },
                (): void => {
                    Article("Why it cannot break", [
                        "Only 【catalog components】 with valid props can reach the screen",
                        "The 【theme】 owns sizes, colors and motion — the server describes what, never how it looks",
                        "LLM down → template; feeds down → 【standby screen】 — never blank",
                    ])
                },
            )
            Figure("The billboard catalog — 16 signage components the LLM may pick from", (): void => {
                TextGrid(CATALOG_CELLS, 4)
            })
        })
    }, "the LLM picks components; it cannot invent them", "Act II")
}

const RUNDOWN_ROWS: Array<Array<string>> = [
    ["09:00", "Channel kickoff — today's rundown", "prompt", "Kicker · DisplayText · StatRow"],
    ["09:04", "Light reactions, step by step", "library", "SplitLayout · StepsFlow · Chart"],
    ["09:12", "Energy desk — this week's numbers", "news · live", "KpiStat · Callout"],
    ["09:18", "Carbon cycle by the numbers", "web data", "Chart · StatRow"],
    ["09:26", "Five facts loop · dwell 20 s", "rotator", "Rotator · Quote · Marquee"],
    ["09:35", "Chapter 4 checkpoint · Friday prep", "review", "PanelRow · Callout"],
    ["09:45", "Standby → next lesson", "idle", "Background aurora · Clock"],
]

@memo
function Channel(): void {
    DenseSlide("The dynamic channel — a lesson, scheduled like a broadcast", (): void => {
        Body((): void => {
            DenseFlow(["Accumulate", "Refresh · 90 s", "Curate", "Decay"])
            Figure("CH 07 · Photosynthesis · Grade 7 — the rundown", (): void => {
                Table(["Time", "Segment", "Source", "Billboard components"], RUNDOWN_ROWS)
            })
        })
    }, "the rundown is set by the prompt; the ticks keep it alive", "Act II")
}

const SOURCE_ROWS: Array<Array<string>> = [
    ["Web search", "Current figures, explanations, datasets, diagrams; locale-aware examples", "per tick · 90 s", "Domain allowlist + rank against the prompt; source chips on every fact"],
    ["News wires", "This week's events that touch the topic — the actual in the promise", "per tick · 90 s", "Age-appropriate filter; news airs as a labeled desk, never mixed into theory"],
    ["School library", "The textbook's chapters, licensed media, past exams — the canonical spine", "on change", "Already approved by the school; highest trust tier, fronts the rundown"],
    ["Curriculum map", "What this class studies this week; leveling targets; exam dates", "per term", "Set by the school; constrains the plan — the channel cannot drift off-syllabus"],
    ["Teacher", "The defining prompt; pins, regenerations, mid-lesson corrections", "anytime", "Final authority — approval mode holds new segments until released"],
]

@memo
function Sources(): void {
    DenseSlide("Where the material comes from", (): void => {
        Body((): void => {
            Figure("The source fabric — contribution, cadence, trust", (): void => {
                Table(["Source", "Contributes", "Cadence", "Trust handling"], SOURCE_ROWS)
            })
            DenseFlow(["Schema validation", "Deterministic fallback", "Provenance on air", "Teacher approval"])
        })
    }, "three live source classes run today; education connectors are next", "Act II")
}

// ── Act III — on air ───────────────────────────────────────────────────────

/** One KPI in the mock screen: big value over a muted label. */
@memo
function MockStat(value: string, label: string): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 4,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(value, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        Text(label, { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
    }
}

/** A bordered mock panel: accent caption over content filling the panel. */
@memo
function MockPanel(caption: string, content: @memo()() => void): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Column({
            contentGap: theme.gap / 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Text(caption, { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 1, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                content()
            }
        }
    }
}

const UPTAKE_SERIES: Array<ChartSeries> = [
    { name: "CO2 uptake", values: [0.0, 7.0, 12.0, 15.0, 16.5] },
]

/** The left half of the on-air slide: a composed billboard screen mock. */
@memo
function ScreenMock(): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Row({
            contentGap: theme.gap,
            verticalAlignment: VerticalAlignment.Center,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({ width: 26, height: 4, backgroundColor: theme.accent })
            Text("CH 07 · BIOLOGY · GRADE 7", { fontSize: theme.captionSize, color: theme.accent, letterSpacing: 2, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            Container({ widthPolicy: SizePolicy.Stretched, height: 1 })
            Text("LIVE · TICK 90 S · 3 SOURCES", { fontSize: theme.captionSize, color: theme.textMuted, letterSpacing: 1, fontFamily: theme.fontFamily })
        }
        Text("Photosynthesis — light reactions", { fontSize: theme.titleSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        Text("How chloroplasts turn light into chemical energy · Chapter 4 · test Friday", { fontSize: theme.bodySize, color: theme.textSecondary, fontFamily: theme.fontFamily })
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            MockStat("3.4 bn yrs", "of photosynthesis on Earth")
            MockStat("52 → 61 TW", "global solar · this yr · news")
            MockStat("~1%", "of sunlight a leaf converts")
            MockStat("121 Pg", "carbon fixed per year · web")
        }
        Row({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                MockPanel("CO2 UPTAKE VS IRRADIANCE · MEASURED CURVE", (): void => {
                    Chart(UPTAKE_SERIES, ChartType.Line, 0.0)
                })
            }
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                MockPanel("FROM THIS WEEK'S ENERGY DESK", (): void => {
                    Text("Grid solar crossed a record share this month — the same light reactions, at continental scale. Full story after the carbon cycle.", { fontSize: theme.bodySize, color: theme.textSecondary, fontFamily: theme.fontFamily, textAlign: TextAlignment.Start, widthPolicy: SizePolicy.Stretched })
                })
            }
        }
        Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
        Text("TICKER · Ch. 4 test Friday · library: Biology 7 pp. 88-104 · next: carbon cycle", { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
    }
}

/** The right half of the on-air slide: component annotations. */
@memo
function ScreenAnnotations(): void {
    DenseSection("Every block is a catalog component", (): void => {
        Line("【Kicker + Clock】 — channel identity, 1 Hz recompute")
        Line("【DisplayText】 — theme-set roles: title, subtitle, body")
        Line("【KpiStat · StatRow】 — count-up values with trend deltas")
        Line("【Chart】 — themed series, drawn from live tick data")
        Line("【Panel】 — the news desk, provenance-labeled")
        Line("【Marquee】 — runtime scroll API, not interval transforms")
        Line("【Rotator】 — crossfades fact blocks on a dwell timer")
        Line("【Background】 — aurora SKSL loop, made for always-on")
    })
}

@memo
function OnAir(): void {
    ProvideSlideTheme(DENSE_MIDNIGHT_THEME) {
        DenseSlide("On air — what the class actually sees", (): void => {
            Row({
                contentGap: 12,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) { ScreenMock() }
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) { ScreenAnnotations() }
            }
        }, "a composed surface, midnight signage theme", "Act III")
    }
}

// ── Act IV — status & roadmap ──────────────────────────────────────────────

const STATUS_CELLS: Array<TextGridCell> = [
    { title: "Projector client · live", items: [
        "【arktsx/a2ui-billboard】 — signage client",
        "Fullscreen 【1920×1080】, attract screen",
        "F / Esc / Space keys, 【backoff】 reconnect",
    ], icon: ICON_SCREEN },
    { title: "Smarty server · live", items: [
        "【billboard-updates.ts】 — per-session watch",
        "【90 s】 ticks, diffing, auto failover",
        "LLM composition + 【template fallback】",
    ], icon: ICON_SPARK },
    { title: "Protocol & tests", items: [
        "【billboard_catalog.json】 — schema",
        "Init → ack → 【ui_update】 stream",
        "Options-parsing tests · CI wired",
    ], icon: ICON_CYCLE },
]

@memo
function Status(): void {
    DenseSlide("Where this stands — the hard parts already run", (): void => {
        Body((): void => {
            TextGrid(STATUS_CELLS, 3)
            DenseSection("Feeds airing today", (): void => {
                DenseFlow(["gitee · PR pulse", "hackernews · digest", "weather · local"])
                Line("A failing feed walks the order automatically; 【Space】 round-robins live — the same machinery the education connectors plug into")
            })
            Article("What is genuinely left", [
                "Education source connectors — 【library】 and 【curriculum】",
                "The 【channel-prompt session layer】 and the teacher console",
                "Rendering, transport, generation-with-fallback, failover — the 【risky parts】 — are done and dogfooded daily",
            ])
        })
    }, "everything left of this slide is working code on ni/projector", "Act IV")
}

const ROADMAP_CELLS: Array<TextGridCell> = [
    { title: "Phase 0 · now", items: [
        "Billboard client + 【16-component】 catalog",
        "Feed watch with failover — 【live】",
        "LLM composition + validated fallback",
    ], icon: ICON_CYCLE },
    { title: "Phase 1 · next", items: [
        "【Channel-prompt sessions】 — topic → rundown",
        "Connectors: 【library】, curriculum maps",
        "Provenance chips + 【grade leveling】",
    ], icon: ICON_BOOK },
    { title: "Phase 2", items: [
        "Teacher console — 【approve · pin · regenerate】",
        "Approval mode for sensitive ages",
        "Interactive 【quiz blocks】 via actions",
    ], icon: SvgIcons.Person },
    { title: "Phase 3", items: [
        "Many rooms, per-class channels, 【one cluster】",
        "Term lifecycle — channels 【archive】 with the syllabus",
        "【OHOS projector】 reference image",
    ], icon: ICON_GRAD },
]

@memo
function Roadmap(): void {
    DenseSlide("Roadmap — from signage loop to classroom fleet", (): void => {
        Body((): void => {
            TextGrid(ROADMAP_CELLS, 4)
            Article("Why this order", [
                "Phase 1 is 【additive】 on a running loop — new connectors and a session layer, no client rewrite",
                "The client already renders anything the catalog can express, so 【every later phase is server-side only】",
            ])
        })
    }, "each phase ships value on its own", "Act IV")
}

// ── Deck ───────────────────────────────────────────────────────────────────

const projectorDeck: PresoDeck = deckOf("Smarty Projector", [
    slideOf("cover", "Smarty Projector", Cover, 0,
        "Smarty Projector: prompt-defined generative UI channels for the classroom big screen.",
        { "zh": "Smarty 投影：为教室大屏定义的生成式界面频道。" }),
    slideOf("agenda", "Agenda", Agenda, 0,
        "Six beats: the problem, the idea, the architecture, safe generative UI, the channel, and status with roadmap."),
    slideOf("problem", "The problem", Problem, 0,
        "Classroom media is static while the subject moves. Three failure modes: stale by default, prep burns the teacher, one size fits none."),
    slideOf("idea", "The idea", Idea, 0,
        "One prompt in, a living channel out. Smarty accumulates web search, school libraries and news into a curriculum-matched projection. Actual, relevant, content-rich."),
    slideOf("architecture", "Architecture", Architecture, 0,
        "Teacher prompt, smarty server — agent loop, source connectors, curation, A2UI composer, feed watch — then the WebSocket bus down to the billboard client and the big screen."),
    slideOf("composition", "Safe generative UI", Composition, 0,
        "The LLM picks components from a closed sixteen-entry catalog; output is schema-validated with a deterministic template fallback. The theme owns the pixels."),
    slideOf("channel", "The channel", Channel, 0,
        "A lesson scheduled like a broadcast: kickoff, library segments, a live news desk, web data charts, a rotator loop, and a checkpoint — refreshed on ninety-second ticks."),
    slideOf("sources", "Sources", Sources, 0,
        "Web search, news wires, the school library, the curriculum map, and the teacher — each with a cadence and a trust handling. Guardrails: validation, fallback, provenance, approval."),
    slideOf("onair", "On air", OnAir, 0,
        "The composed screen the class sees: kicker, title, KPI stats, a measured CO2 uptake chart, the news desk panel, and the ticker — every block a catalog component."),
    slideOf("status", "Status", Status, 0,
        "The billboard client, the smarty feed watch, the protocol and tests are live on ni/projector. What is left: education connectors, the channel-prompt session layer, the teacher console."),
    slideOf("roadmap", "Roadmap", Roadmap, 0,
        "Phase 0 runs today. Phase 1 adds prompt channels and education connectors. Phase 2 brings the teacher console. Phase 3 is the school fleet."),
    slideOf("close", "Close", Close, 0,
        "One prompt in. A channel that stays current — all term. Actual, relevant, content-rich, by construction.",
        { "zh": "一句提示，一个贯穿整学期的频道。" }),
], SLIDE_WIDE, { brand: "Huawei Device · arkui3", label: "Smarty Projector" })

export function main(): void {
    const options: PresentationOptions = {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Slide,
        transitionDurationMs: 450,
        graspUrl: getGraspProxyEnv() ?? "smarty-projector@localhost:4001",
    }
    runPresentationCli(projectorDeck, options)
}
