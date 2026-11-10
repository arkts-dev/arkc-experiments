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

// Bilingual (EN + 中文) edition of the AI efficiency deck, for a mixed
// audience: every block carries the English line first, the Chinese line
// right under it, in the same GQ house style (white, red + ink blue).

// ── Slide 2 · efficiency gains — pillars ───────────────────────────────────

class Gain {
    readonly index: string
    readonly title: string
    readonly titleZh: string
    readonly lines: Array<string>
    readonly linesZh: Array<string>
    readonly metric: string
    readonly icon: Array<IconColorLayer>

    constructor(index: string, title: string, titleZh: string, lines: Array<string>, linesZh: Array<string>, metric: string, icon: Array<IconColorLayer>) {
        this.index = index
        this.title = title
        this.titleZh = titleZh
        this.lines = lines
        this.linesZh = linesZh
        this.metric = metric
        this.icon = icon
    }
}

function iconBackdrop(tint: Color): IconColorLayer {
    return { path: "M1 1h22v22H1z", color: tint.withAlpha(34) }
}

function speedupIcon(tint: Color, green: Color, muted: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M12 4a8 8 0 1 0 8 8h-1.7A6.3 6.3 0 1 1 12 5.7z", color: muted },
        { path: "M12 12l4.6-4.6 1.2 1.2L13.2 13.2z", color: tint },
        { path: "M18 12h3v1.7h-3z", color: green },
        { path: "M18 8.4l1.6-1.6 1.2 1.2-1.6 1.6z", color: green },
    ]
}

function batchIcon(tint: Color, ink: Color, muted: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M5 14.5l7-4 7 4-7 4z", color: ink },
        { path: "M5 10.5l7-4 7 4-7 4z", color: muted },
        { path: "M5 6.5l7-4 7 4-7 4z", color: tint },
    ]
}

function demoIcon(tint: Color, green: Color): Array<IconColorLayer> {
    return [
        iconBackdrop(tint.withAlpha(34)),
        { path: "M7 3h10a1.6 1.6 0 0 1 1.6 1.6v15.8A1.6 1.6 0 0 1 17 22H7a1.6 1.6 0 0 1-1.6-1.6V4.6A1.6 1.6 0 0 1 7 3z", color: green },
        { path: "M10 5h4v1.4h-4z", color: green },
        { path: "M9.4 10.4l1 2.6 2.6 1-2.6 1-1 2.6-1-2.6-2.6-1 2.6-1z", color: tint },
        { path: "M15.8 13.8l.6 1.6 1.6.6-1.6.6-.6 1.6-.6-1.6-1.6-.6 1.6-.6z", color: tint },
    ]
}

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
            if (gain.titleZh != "") {
                Text(gain.titleZh, {
                    fontSize: theme.captionSize,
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
        new Gain("01", "C-API development and verification", "C-API 开发与验证",
            [
                "【3–4×】 speedup development work · 开发提速",
                "Template-based 【batch generation】 · 模板化批量生成",
                "【Automated review】 · CI / tests · 自动审查与持续集成",
            ],
            [
            ],
            "2000+ API covered", speedupIcon(theme.accent, green, theme.textMuted)),
        new Gain("02", "Skill based development", "基于技能的开发",
            [
                "NDK migration to 【C-API】, 20 components · 20 个组件迁移",
                "Classic 【man-months】 → AI 【weeks】 · 人月变数周",
                "AI skills merged into 【ACE master】 · 技能已合入主干",
            ],
            [
            ],
            "ACE master has our skills", batchIcon(ink, theme.accent, theme.textMuted)),
        new Gain("03", "Demo app development", "演示应用开发",
            [
                "Demo app development is 【inevitable cost】 · 必要成本",
                "a demo shows the 【real effect】 · 展示真实效果",
                "Cost cut from 【days → almost zero】 · 数天降至近零",
            ],
            [
            ],
            "Valuable for ACE 100+ components", demoIcon(theme.accent, green)),
        new Gain("04", "Cycle on the build machine", "开发闭环在构建机",
            [
                "GRASP: 【hands & eyes】 for agents · 智能体的手与眼",
                "Simulator + Emulator · 【verify by agent】 · 智能体验证",
                "Engineers focus on 【product value】 · 聚焦产品价值",
            ],
            [
            ],
            "visual tests · OHOS 1.1", verifyIcon(ink, theme.accent)),
    ]
}

@memo
function GainsSlide(): void {
    const theme = currentSlideTheme()
    const gains = gainsOf(theme)
    DenseSlide("AI in OHOS Development: Efficiency gains · 效率提升", (): void => {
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
    }, "what AI changed in numbers · since late 2025 · 数字见证 AI 效能 · 始于 2025 年末")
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
                    EmphasizedParagraph(line, theme.captionSize - 2, theme.textSecondary)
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
    const lineSize: int = theme.captionSize - 6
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
function ToolkitSlide(): void {
    const theme = currentSlideTheme()
    DenseSlide("AI in OHOS Development: AI toolkit in production · 生产中的 AI 工具集", (): void => {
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
                PillarHead("AI for OS Development Efficiency · OS 开发效率", theme.accent)
                MergedToolCell("OHOS Skills · OHOS 技能", theme.accent,
                "Test auto-fix · 测试自动修复", [
                        "Skill 【capi-test-fixer】",
                        "Auto-fixes 【failed ACE】 tests · 自动修复失败测试",
                        "Status: 【merged to master】 · 已合入",
                    ],
                    "Native UT generation · 原生用例生成", [
                        "Skill 【capi-test-naming-verifier】 + regenerate_ut.sh",
                        "Native test generation · 【code quality】 verification",
                        "One naming template for all C API unit tests",
                        "Status: 【merged to master】 · 已合入",
                    ], "gitcode · arkui_ace_engine/.claude/skills + regenerate_ut.sh")
                MergedToolCell("Test generation tools · 测试生成工具", theme.accent,
                    "XTS regression tool · XTS 回归工具", [
                        "【xts_compare】 — made with AI · AI 构建",
                        "Runs XTS · finds regressions · 加速验证集成",
                        "Used in 【OHOS 1.2 delivery】 · 用于 1.2 交付",
                    ],
                    "E2E test generator · 端到端测试生成", [
                        "【Attribute-based】 tests for ArkUI components",
                        "Generator + runner — 【made with AI】 · AI 构建",
                        "Used in 【OHOS 1.2 delivery】 · 用于 1.2 交付",
                    ], "gitcode · arkui_utils/xts_compare · gitee · e2e_testing")
            }
            // Pillar 2 — AI shipped inside the product itself
            Column({
                contentGap: 4,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                PillarHead("AI inside Products · 产品内 AI", theme.accentAlt)
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    backgroundColor: theme.surface,
                    stroke: stroke(1, theme.surfaceBorder),
                    padding: indents(8, 6),
                }) {
                    Column({
                        contentGap: 2,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        contentHorizontalAlignment: HorizontalAlignment.Start,
                    }) {
                        Text("A2UI Launcher Cards · A2UI 桌面卡片", { fontSize: theme.bodySize, color: theme.accentAlt, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        Text("Interactive cards on the Harmony launcher", { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        EmphasizedParagraph("Launcher cards rendered by the 【GenUI engine】 on A2UI v0.9: the whole card — layout, state, game rules — lives in the 【A2UI data model】, so a card can host games and other interactive apps, not just static widgets. · 卡片完全生于 A2UI 数据模型，可承载游戏等交互应用", theme.captionSize - 3, theme.textSecondary)
                        Text("Just generate and play", { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        EmphasizedParagraph("Generation happens 【once, offline】 — the card consumes 【zero LLM tokens】 at runtime. The signed HAP runs live on the rk3568 launcher. · 【一次离线】生成 · 运行时【零 token】", theme.captionSize - 3, theme.textSecondary)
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
                PillarHead("AI for Developing AI · 开发 AI 的 AI", theme.accent)
                ToolCell("GRASP", theme.accent,
                    [
                        "Actively used in 【OHOS UI development】",
                        "【Hands & eyes】 for the AI agent · 智能体的手与眼",
                        "Design · development · 【verification by agents】",
                        "Previewer + Emulator — 【on build machine】",
                    ],
                    "grasp · previewer · emulator")
                ToolCell("Visual tests framework · 视觉测试框架", theme.accentAlt,
                    [
                        "Designed & implemented for 【OHOS 1.1】",
                        "【Real renderer tests】 · quick execution",
                        "Agent verifies 【real rendering】 · 真实渲染验证",
                    ],
                    "visual tests framework · OHOS 1.1")
            }
        }
    }, "built and used by the team · everything for OHOS production · 团队构建并使用 · 面向 OHOS 生产全流程")
}

// ── Slide 1 · cover ─────────────────────────────────────────────────────────

@memo
function EfficiencyCover(): void {
    CoverSlide(
        "AI in OHOS Development · OHOS 开发中的 AI",
        "Team efficiency · tools and practice · 团队效率 · 工具与实践",
        "UI Framework Team · 2026")
}

// ── Deck ────────────────────────────────────────────────────────────────────

export const aiEfficiencyBilingualDeck: PresoDeck = deckOf("AI in OHOS Development · 效率提升", [
    slideOf("cover", "Cover", EfficiencyCover, 0,
        "The team actively uses and creates AI tools from the end of 2025 — first for particular development tasks, then as a solid set of processes, skills, practices and tools that speeds up the whole OHOS development, verification and integration cycle."),
    slideOf("gains", "Efficiency gains · 效率提升", GainsSlide, 0,
        "What AI changed in numbers: 3-4x development speedup driven by template-based batch generation, automated review and faster CI/test loops; NDK migration to C-API for 20 components (classic effort man-months, with AI skills weeks) — the skills are merged into ACE master; demo app development cut from days to almost zero, valuable for ACE 100+ components; GRASP with Simulator (Previewer) and Emulator (Qemu) moves the whole cycle onto the build machine."),
    slideOf("toolkit", "AI toolkit in production · 生产中的 AI 工具集", ToolkitSlide, 0,
        "Links: capi-test-fixer https://gitcode.com/openharmony/arkui_ace_engine/tree/master/.claude/skills/capi-test-fixer ; " +
        "capi-test-naming-verifier https://gitcode.com/openharmony/arkui_ace_engine/tree/master/.claude/skills/capi-test-naming-verifier ; " +
        "regenerate_ut.sh https://gitcode.com/openharmony/arkui_ace_engine/blob/master/test/unittest/capi/regenerate_ut.sh ; " +
        "xts_compare https://gitcode.com/ilyaerokhin/arkui_utils/tree/master/xts_compare ; " +
        "e2e testing https://gitee.com/maksimovnikita/e2e_testing/blob/master/docs/ARCHITECTURE.md"),
], SLIDE_WIDE, { brand: "UI Framework Team", label: "AI · team efficiency · 团队效率", showNumber: false })

export function getPresentation(): PresoDeck {
    return aiEfficiencyBilingualDeck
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
    options.graspUrl = getGraspProxyEnv() ?? "ai-efficiency-bi@localhost:4001"
    runPresentationCli(getPresentation(), options)
}
