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
import { FontStyle } from "arktsx.graphics"
import {
    Alignment,
    Color,
    Column,
    Container,
    CoverSlide,
    currentSlideTheme,
    deckOf,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    EmphasizedParagraph,
    getGraspProxyEnv,
    HorizontalAlignment,
    IconColorLayer,
    ImageFit,
    indents,
    MultiColorIcon,
    PresentationOptions,
    PresoDeck,
    RoundedCorners,
    Row,
    runPresentationCli,
    SizePolicy,
    SlideImage,
    slideOf,
    SLIDE_WIDE,
    SlideTheme,
    SlideTransitionKind,
    stroke,
    Text,
    TextAlignment,
    VerticalAlignment,
} from "../lib/index"

// Team efficiency in AI-driven OHOS development — English edition, in the
// GQ-report house style: white ground, brand red + ink blue, dense pillars
// with 【…】 emphasis and metric footers, no page numbering.

// ── Slide 2 · efficiency gains — pillar machinery ──────────────────────────

class Gain {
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

function iconBackdrop(tint: Color): IconColorLayer {
    return { path: "M1 1h22v22H1z", color: tint.withAlpha(34) }
}

/** A gauge — the speedup multiple. */
function speedupIcon(tint: Color, green: Color, muted: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M12 4a8 8 0 1 0 8 8h-1.7A6.3 6.3 0 1 1 12 5.7z", color: muted },
        { path: "M12 12l4.6-4.6 1.2 1.2L13.2 13.2z", color: tint },
        { path: "M18 12h3v1.7h-3z", color: green },
        { path: "M18 8.4l1.6-1.6 1.2 1.2-1.6 1.6z", color: green },
    ]
}

/** Stacked layers — skill based batch development. */
function batchIcon(tint: Color, ink: Color, muted: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M5 14.5l7-4 7 4-7 4z", color: ink },
        { path: "M5 10.5l7-4 7 4-7 4z", color: muted },
        { path: "M5 6.5l7-4 7 4-7 4z", color: tint },
    ]
}

/** A phone with a spark — demo apps at zero cost. */
function demoIcon(tint: Color, green: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M7 3h10a1.6 1.6 0 0 1 1.6 1.6v15.8A1.6 1.6 0 0 1 17 22H7a1.6 1.6 0 0 1-1.6-1.6V4.6A1.6 1.6 0 0 1 7 3z", color: green },
        { path: "M10 5h4v1.4h-4z", color: green },
        { path: "M9.4 10.4l1 2.6 2.6 1-2.6 1-1 2.6-1-2.6-2.6-1 2.6-1z", color: tint },
        { path: "M15.8 13.8l.6 1.6 1.6.6-1.6.6-.6 1.6-.6-1.6-1.6-.6 1.6-.6z", color: tint },
    ]
}

/** A screen with an eye — agent-verified UI. */
function verifyIcon(tint: Color, ink: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M4 5h16v12H4z", color: ink },
        { path: "M8 17h8v1.6H8z", color: ink },
        { path: "M12 8a3 3 0 0 1 3 3 3 3 0 0 1-3 3 3 3 0 0 1-3-3 3 3 0 0 1 3-3z", color: tint },
        { path: "M12 9.6a1.4 1.4 0 1 0 0 2.8 1.4 1.4 0 1 0 0-2.8z", color: Color.White },
    ]
}

const GAIN_ICON_SIZE: int = 40
const GAIN_ROW_HEIGHT: int = 404
const GAIN_TEXT_INSET: int = 12
const GAIN_TITLE_LINES: int = 2

@memo
function GainPillar(gain: Gain): void {
    const theme = currentSlideTheme()
    const titleBlock = Math.ceil(theme.subtitleSize.toFloat() * 1.5f * GAIN_TITLE_LINES.toFloat()).toInt()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap, theme.gap, theme.gap + GAIN_TEXT_INSET, theme.gap),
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
                MultiColorIcon(GAIN_ICON_SIZE, gain.icon)
                Text(gain.index, {
                    fontSize: theme.titleSize,
                    color: theme.textMuted,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                })
            }
            Container({
                widthPolicy: SizePolicy.Stretched,
                height: titleBlock,
            }) {
                Text(gain.title, {
                    fontSize: theme.subtitleSize,
                    color: theme.textPrimary,
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    widthPolicy: SizePolicy.Stretched,
                })
            }
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.accent })
            RepeatByArray(gain.lines, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    EmphasizedParagraph(line, theme.captionSize, theme.textSecondary)
                })
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
            Text(gain.metric, {
                fontSize: theme.captionSize,
                color: theme.accent,
                fontFamily: theme.fontFamily,
                fontStyle: FontStyle.BOLD,
                widthPolicy: SizePolicy.Stretched,
                textAlign: TextAlignment.End,
            })
        }
    }
}

@memo
function gainsOf(theme: SlideTheme): Array<Gain> {
    const green = theme.seriesColors[1]
    const ink = theme.accentAlt
    return [
        new Gain("01", "C-API development and verification", [
            "【3–4×】 speedup development work",
            "Template-based 【batch generation】",
            "【Automated review】 cuts rework",
            "Accelerated 【CI / test】 loops",
        ], "2000+ API covered", speedupIcon(theme.accent, green, theme.textMuted)),
        new Gain("02", "Skill based development", [
            "NDK migration to 【C-API】 for 20 components",
            "Classic effort: 【man-months】",
            "With AI skills: 【weeks】",
            "AI skills merged into 【ACE master】",
        ], "ACE master has our skills", batchIcon(ink, theme.accent, theme.textMuted)),
        new Gain("03", "Demo app development", [
            "Demo app development is 【inevitable cost】",
            "a demo shows the 【real effect】",
            "Cost cut from 【days → almost zero】",
            "Significant saving across 【all new APIs】",
        ], "Valuable for ACE 100+ components", demoIcon(theme.accent, green)),
        new Gain("04", "Cycle on the build machine", [
            "GRASP: 【hands & eyes】 for AI agents",
            "Simulator (Previewer) + 【Emulator (Qemu)】",
            "Design, develop, 【verify by agent】",
            "Engineers focus on 【product value】",
        ], "visual tests · OHOS 1.1", verifyIcon(ink, theme.accent)),
    ]
}

@memo
function GainsSlide(): void {
    const theme = currentSlideTheme()
    const gains = gainsOf(theme)
    DenseSlide("AI in OHOS Development: Efficiency gains", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            Row({
                contentGap: theme.gap / 2,
                widthPolicy: SizePolicy.Stretched,
                height: GAIN_ROW_HEIGHT,
            }) {
                RepeatByArray(gains, (gain: Gain, index: int): int => index,
                    (gain: Gain, index: int): void => {
                        GainPillar(gain)
                    })
            }
        }
    }, "what AI changed in numbers · since late 2025")
}

/**
 * The same efficiency-gains body as [GainsSlide], but framed for the GQ
 * delivery deck: the colleague's numbered kicker ("10b · …") is kept so the
 * 01–21 sequence stays intact when this frame replaces the data-deck grid.
 */
@memo
export function EfficiencyGainsFrame(): void {
    const theme = currentSlideTheme()
    const gains = gainsOf(theme)
    DenseSlide("AI in OHOS Development: Efficiency gains", (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            Row({
                contentGap: theme.gap / 2,
                widthPolicy: SizePolicy.Stretched,
                height: GAIN_ROW_HEIGHT,
            }) {
                RepeatByArray(gains, (gain: Gain, index: int): int => index,
                    (gain: Gain, index: int): void => {
                        GainPillar(gain)
                    })
            }
        }
    }, "what AI changed in numbers · since late 2025", "", "10b")
}

// ── Slide 3 · the toolkit in production ────────────────────────────────────

@memo
function ToolCell(title: string, accent: Color, lines: Array<string>, ref: string): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        padding: indents(8, 6),
    }) {
        Column({
            contentGap: 4,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            Text(title, { fontSize: theme.bodySize, color: accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            RepeatByArray(lines, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    EmphasizedParagraph(line, theme.captionSize, theme.textSecondary)
                })
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
            Text(ref, { fontSize: 11, color: theme.textSecondary, fontFamily: theme.fontFamily, letterSpacing: 0.5 })
        }
    }
}

/** One numbered sub-tool inside a merged card: a mini chip, a bold name, lines. */
@memo
function ToolSubHead(name: string): void {
    const theme = currentSlideTheme()
    Text(name, { fontSize: theme.captionSize - 2, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
}

/** A card merging two tools under one heading, separated by a hairline divider. */
@memo
function MergedToolCell(
    title: string,
    accent: Color,
    nameA: string, linesA: Array<string>,
    nameB: string, linesB: Array<string>,
    ref: string,
): void {
    const theme = currentSlideTheme()
    const lineSize: int = theme.captionSize - 4
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        padding: indents(6, 3),
    }) {
        Column({
            contentGap: 1,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            Text(title, { fontSize: theme.bodySize, color: accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
            ToolSubHead(nameA)
            RepeatByArray(linesA, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    EmphasizedParagraph(line, lineSize, theme.textSecondary)
                })
            Container({ height: 1, widthPolicy: SizePolicy.Stretched, backgroundColor: theme.surfaceBorder })
            ToolSubHead(nameB)
            RepeatByArray(linesB, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    EmphasizedParagraph(line, lineSize, theme.textSecondary)
                })
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
            Text(ref, { fontSize: 11, color: theme.textSecondary, fontFamily: theme.fontFamily, letterSpacing: 0.5 })
        }
    }
}

/** A column heading with a hairline underneath. */
@memo
function PillarHead(label: string, accent: Color): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 4,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        Text(label, { fontSize: theme.bodySize, color: accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        Container({ height: 1, widthPolicy: SizePolicy.Stretched, backgroundColor: theme.surfaceBorder })
    }
}

@memo
export function ToolkitSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("AI in OHOS Development: AI toolkit in production", (): void => {
        Row({
            contentGap: 6,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            // Pillar 1 — skills and generators that speed up OS development
            Column({
                contentGap: 4,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                PillarHead("AI for OS Development Efficiency", theme.accent)
                MergedToolCell("OHOS Skills", theme.accent,
                "Test auto-fix", [
                        "Skill 【capi-test-fixer】",
                        "Auto-fixes 【failed ACE engine】 tests",
                        "Cuts routine test maintenance",
                        "Status: 【merged to master】",
                    ],
                    "Native UT generation", [
                        "Skill 【capi-test-naming-verifier】 + regenerate_ut.sh",
                        "Generates native tests · verifies code quality",
                        "One naming template for all C API unit tests",
                        "Status: 【merged to master】",
                    ], "gitcode · arkui_ace_engine/.claude/skills + regenerate_ut.sh")
                MergedToolCell("Test generation tools", theme.accent,
                    "XTS regression tool", [
                        "【xts_compare】 — made with AI",
                        "Runs XTS · finds regressions automatically",
                        "Speeds up 【generated-code verification】",
                        "Used in 【OHOS 1.2 delivery】",
                    ],
                    "E2E test generator", [
                        "【Attribute-based】 tests for ArkUI components",
                        "Generator + runner — 【made with AI】",
                        "Generated tests exercise component APIs end to end",
                        "Used in 【OHOS 1.2 delivery】",
                    ], "gitcode · arkui_utils/xts_compare · gitee · e2e_testing")
            }
            // Pillar 2 — AI shipped inside the product itself
            Column({
                contentGap: 4,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                PillarHead("AI inside Products", theme.accentAlt)
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    backgroundColor: theme.surface,
                    stroke: stroke(1, theme.surfaceBorder),
                    padding: indents(8, 6),
                }) {
                    Column({
                        contentGap: 4,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        contentHorizontalAlignment: HorizontalAlignment.Start,
                    }) {
                        Text("A2UI Launcher Cards", { fontSize: theme.bodySize, color: theme.accentAlt, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        Text("Interactive cards on the Harmony launcher", { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        EmphasizedParagraph("Launcher cards rendered by the 【GenUI engine】 on A2UI v0.9: the whole card — layout, state, game rules — lives in the 【A2UI data model】, so a card can host games and other interactive apps, not just static widgets.", theme.captionSize - 2, theme.textSecondary)
                        Text("Just generate and play", { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        EmphasizedParagraph("Generation happens 【once, offline】 — the card consumes 【zero LLM tokens】 at runtime. The signed HAP runs live on the rk3568 launcher.", theme.captionSize - 2, theme.textSecondary)
                        SlideImage("demo/media/blocks.png", 0, 0, theme.radius, ImageFit.Contain)
                    }
                }
            }
            // Pillar 3 — tooling that develops and verifies AI-built UIs
            Column({
                contentGap: 4,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                PillarHead("AI for Developing AI", theme.accent)
                ToolCell("GRASP", theme.accent, [
                    "Actively used in 【OHOS UI development】",
                    "【Hands & eyes】 for the AI agent",
                    "Design · development · 【verification by agents】",
                    "Previewer + Emulator (Qemu) — cycle 【on the build machine】",
                ], "grasp · previewer · emulator")
                ToolCell("Visual tests framework", theme.accentAlt, [
                    "Designed, implemented — 【feasibility fully proved】 for OHOS 1.1",
                    "【Real renderer tests】 with quick execution",
                    "AI agent verifies 【real rendering】 inside OHOS app code",
                    "Proof of the whole tool set working together",
                ], "visual tests framework · OHOS 1.1")
            }
        }
    }, "built and used by the team · everything for OHOS production")
}

// ── Slide 1 · cover ─────────────────────────────────────────────────────────

@memo
function EfficiencyCover(): void {
    CoverSlide(
        "AI in OHOS Development",
        "Team efficiency · tools and practice",
        "UI Framework Team · 2026")
}

// ── Deck ────────────────────────────────────────────────────────────────────

export const aiEfficiencyDeck: PresoDeck = deckOf("AI in OHOS Development", [
    slideOf("cover", "Cover", EfficiencyCover, 0,
        "The team actively uses and creates AI tools from the end of 2025 — first for particular development tasks, then as a solid set of processes, skills, practices and tools that speeds up the whole OHOS development, verification and integration cycle."),
    slideOf("gains", "Efficiency gains", GainsSlide, 0,
        "What AI changed in numbers: 3-4x development speedup driven by template-based batch generation, automated review and faster CI/test loops; NDK migration to C-API for 20 components (classic effort man-months, with AI skills weeks) — the skills are merged into ACE master; demo app development cut from days to almost zero, valuable for ACE 100+ components; GRASP with Simulator (Previewer) and Emulator (Qemu) moves the whole cycle onto the build machine."),
    slideOf("toolkit", "AI toolkit in production", ToolkitSlide, 0,
        "Links: capi-test-fixer https://gitcode.com/openharmony/arkui_ace_engine/tree/master/.claude/skills/capi-test-fixer ; " +
        "capi-test-naming-verifier https://gitcode.com/openharmony/arkui_ace_engine/tree/master/.claude/skills/capi-test-naming-verifier ; " +
        "regenerate_ut.sh https://gitcode.com/openharmony/arkui_ace_engine/blob/master/test/unittest/capi/regenerate_ut.sh ; " +
        "xts_compare https://gitcode.com/ilyaerokhin/arkui_utils/tree/master/xts_compare ; " +
        "e2e testing https://gitee.com/maksimovnikita/e2e_testing/blob/master/docs/ARCHITECTURE.md"),
], SLIDE_WIDE, { brand: "UI Framework Team", label: "AI · team efficiency", showNumber: false })

export function getPresentation(): PresoDeck {
    return aiEfficiencyDeck
}

export function getPresentationOptions(): PresentationOptions {
    return {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Fade,
        transitionDurationMs: 300,
    }
}

export function main(): void {
    const options = getPresentationOptions()
    options.graspUrl = getGraspProxyEnv() ?? "ai-efficiency@localhost:4001"
    runPresentationCli(getPresentation(), options)
}
