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
    Column,
    Container,
    currentSlideTheme,
    deckOf,
    DenseFlow,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    EmphasizedText,
    FontStyle,
    HorizontalAlignment,
    indents,
    PresentationOptions,
    PresoDeck,
    PresoSlide,
    RoundedCorners,
    Row,
    runPresentationCli,
    slideOf,
    SizePolicy,
    SlideImage,
    SLIDE_WIDE,
    SlideTransitionKind,
    stroke,
    SvgIcons,
    Text,
    TextAlignment,
    TextGrid,
    VerticalAlignment,
} from "../lib/index"

// This deck narrates TileCard — but the voice-over is not a slide read-aloud.
// It tells the story of WHY the feature was cheap to build: the agent-friendly
// primitives (@memo reactivity, reuse, context-locals, coding standards, the
// headless/golden harness, the grasp proxy, and this preso export) that let an
// agent go from idea to a verified, narrated feature in one pass.

const USAGE_SOURCE: string = `@memo
function Example(): void {
  TileCard({ minCellWidth: 120, cellHeight: 96, columnsGap: 8, rowsGap: 8 }) {
    TileCardArea({ columnSpan: 2, rowSpan: 2 }, { backgroundColor: steel }) {
      Text('Hero')
    }
    TileCardArea({}, { backgroundColor: mist }) { Text('A') }
    TileCardArea({}, { backgroundColor: sage }) { Text('B') }
    TileCardArea({ columnSpan: 2 }, { backgroundColor: sand }) { Text('Footer') }
  }
}`

const MECH_SOURCE: string = `// TileCard provides the cell layout to its children
contextLocalScope(TILE_CARD_CELL_LAYOUT, { cellHeight, rowsGap }, content)

// each area reads it and sizes its own rows
const minHeight = rowSpan * cellHeight + (rowSpan - 1) * rowsGap`

const PIPELINE_STEPS: Array<string> = ["reuse primitives", "declarative @memo", "context-local geometry", "headless verify", "export MP4"]

// ── Newspaper primitives ───────────────────────────────────────────────────

/** A single dense body line. */
@memo
function Line(text: string): void {
    const theme = currentSlideTheme()
    EmphasizedText(text, theme.captionSize, theme.textSecondary)
}

/** A headline over several dense body lines. */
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

/** A code block as plain text lines — no tokenizer, clean at any scale. */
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

/** A framed screenshot. */
@memo
function Shot(url: string, width: int, height: int, caption: string): void {
    const theme = currentSlideTheme()
    Column({ contentGap: theme.gap / 2, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
        Container({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            corners: RoundedCorners.dp(theme.radius),
            stroke: stroke(1, theme.surfaceBorder),
            backgroundColor: theme.surface,
            padding: indents(6),
        }) {
            SlideImage(url, width, height, theme.radius)
        }
        Text(caption, { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Center })
    }
}

/** A headline plus dense lines, for the text column beside a screenshot. */
@memo
function Points(headline: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    Column({ contentGap: theme.gap, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
        Text(headline, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        RepeatByArray(lines, (line: string, index: int): int => index,
            (line: string, index: int): void => { Line(line) })
    }
}

// ── Slides ─────────────────────────────────────────────────────────────────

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
            Text("TileCard", { fontSize: theme.displaySize, color: theme.textPrimary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Container({ width: 140, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.dp(4) })
            Text("a responsive card layout for ArkTS", { fontSize: theme.subtitleSize, color: theme.textSecondary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("built agent-fast on @memo, reuse, context-locals", { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

@memo
function What(): void {
    DenseSlide("What is TileCard", (): void => {
        TextGrid([
            { title: "A card container", items: [
                "Card chrome: white bg, rounded corners, stroke, padding",
                "Wraps an existing 【AdaptiveGrid】 — no new grid code",
                "Tiles are 【GridItems】 placed first-fit, never overlapping",
            ], icon: SvgIcons.Menu },
            { title: "Declarative", items: [
                "【TileCard(style, content)】 owns the chrome + grid",
                "【TileCardArea(options, style, content)】 is one tile",
                "【columnSpan × rowSpan】 picks the tile footprint",
            ], icon: SvgIcons.Settings },
        ], 2)
    }, "a card of tiles", "01")
}

@memo
function Api(): void {
    DenseSlide("Two functions, no ceremony", (): void => {
        Column({ contentGap: 12, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            Article("The whole API", [
                "TileCard declares the cell grid and the card chrome",
                "TileCardArea declares a tile's column × row footprint",
                "Placement is first-fit — tiles can never overlap",
            ])
            CodeBlock("arkts", USAGE_SOURCE)
        }
    }, "the usage", "02")
}

@memo
function Mechanism(): void {
    DenseSlide("One context-local, regular rows", (): void => {
        Column({ contentGap: 12, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            TextGrid([
                { title: "Propagate geometry", items: [
                    "【contextLocalScope / contextLocalValue】 carry cellHeight + rowsGap down",
                    "No threading geometry params through every child",
                ], icon: SvgIcons.Star },
                { title: "Regular on both axes", items: [
                    "【minCellWidth】 sets the column count (AdaptiveGrid)",
                    "【minHeight】 = rowSpan × cellHeight + (rowSpan−1) × rowsGap",
                    "Taller content still grows its own row",
                ], icon: SvgIcons.Check },
            ], 2)
            CodeBlock("mechanism", MECH_SOURCE)
        }
    }, "the key mechanism", "03")
}

@memo
function AgentFast(): void {
    DenseSlide("Why it was fast to build", (): void => {
        TextGrid([
            { title: "@memo reactivity", items: ["Declarative components", "No manual diffing"], icon: SvgIcons.LightningBolt },
            { title: "Reuse first", items: ["AdaptiveGrid / GridItem", "Card chrome precedent"], icon: SvgIcons.Home },
            { title: "Context-locals", items: ["contextLocalScope", "contextLocalValue"], icon: SvgIcons.Star },
            { title: "Coding standards", items: ["inline styles, undefined not null", "UseComponentInfo registry"], icon: SvgIcons.Check },
            { title: "Headless + goldens", items: ["one-command visual regression", "golden PNG baselines"], icon: SvgIcons.Calendar },
            { title: "grasp + preso", items: ["live screenshot / hierarchy", "this MP4, same toolchain"], icon: SvgIcons.Microphone },
        ], 3)
    }, "the agent-friendly primitives", "04")
}

@memo
function PhoneShot(): void {
    const theme = currentSlideTheme()
    DenseSlide("Phone · 440×900", (): void => {
        Row({
            contentGap: theme.gap * 3,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Center,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                Points("Two columns", [
                    "A narrow card reflows to a 【2-column】 grid",
                    "【Hero】 spans 2×2; A and B sit side by side",
                    "The 【footer】 strip runs the full width",
                ])
            }
            Shot("demo/assets/tilecard-movie-phone.jpg", 237, 480, "window 440×900")
        }
    }, "form factors", "05")
}

@memo
function FoldShot(): void {
    const theme = currentSlideTheme()
    DenseSlide("Foldable · 870×950", (): void => {
        Row({
            contentGap: theme.gap * 3,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Center,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                Points("More columns, same tiles", [
                    "The same source gains a column automatically",
                    "Tiles re-place first-fit — still 【no overlap】",
                    "Rows stay 【regular】 on both axes",
                ])
            }
            Shot("demo/assets/tilecard-movie-fold.jpg", 442, 480, "window 870×950")
        }
    }, "form factors", "06")
}

@memo
function TabletShot(): void {
    const theme = currentSlideTheme()
    DenseSlide("Tablet · 1500×1000", (): void => {
        Row({
            contentGap: theme.gap * 3,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            verticalAlignment: VerticalAlignment.Center,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                Points("Free responsive reflow", [
                    "Tiles spread across 【~8 columns】",
                    "No per-form-factor code — just 【minCellWidth】",
                    "Revealed live via the 【grasp】 proxy",
                ])
            }
            Shot("demo/assets/tilecard-movie-tablet.jpg", 722, 480, "window 1500×1000")
        }
    }, "form factors", "07")
}

@memo
function Pipeline(): void {
    DenseSlide("One feature, one path", (): void => {
        Article("From idea to narrated video", [
            "Each stage maps onto a framework primitive — none of it is bespoke",
            "The agent writes once; the toolchain does the rest",
        ])
        DenseFlow(PIPELINE_STEPS)
    }, "the loop", "08")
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
            contentHorizontalAlignment: HorizontalAlignment.Center,
        }) {
            Text("One component, built agent-fast", { fontSize: theme.displaySize, color: theme.textPrimary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Container({ width: 140, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.dp(4) })
            Text("TileCard · @arktsx/framework", { fontSize: theme.subtitleSize, color: theme.textSecondary, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
            Text("谢谢观看 · Thank you", { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

// The voice-over: Chinese notes narrate the "how/why it was efficient" story
// while the slides keep showing the feature itself.
function cnSlide(id: string, title: string, content: @memo()() => void, zh: string): PresoSlide {
    return slideOf(id, title, content, 0, zh, { "zh": zh })
}

const tilecardDeck: PresoDeck = deckOf("TileCard", [
    cnSlide("cover", "TileCard", Cover,
        "大家好。今天的主角，是框架里的一个新组件，TileCard。不过我想讲的，不只是这个组件本身，而是它背后的故事——为什么在这个框架里，一个智能体能在很短的时间内，把一个特性从设计、实现，一路做到测试和验证。这是一个关于效率的故事。"),
    cnSlide("what", "What is TileCard", What,
        "TileCard 是一个卡片容器。它最聪明的一点，是从一开始就没打算自己写网格，而是直接复用了框架里现成的 AdaptiveGrid 和 GridItem，把瓦片按 first-fit 的方式摆放，保证它们永远不重叠。卡片的外框——白底、圆角、描边、内边距——也完全沿用了 Card 组件的视觉规范。这就是复用优先。"),
    cnSlide("api", "Two functions", Api,
        "对外接口只有两个函数。TileCard 负责卡片外壳和网格，TileCardArea 声明一块瓦片占几列几行。你只需要写 columnSpan 和 rowSpan，剩下的布局交给框架。整个 API 是声明式的，读起来就像在描述结果，而不是在指挥过程。"),
    cnSlide("mechanism", "One context-local", Mechanism,
        "真正的关键，是一个很小的机制：上下文局部变量。TileCard 用一个 context-local，把 cellHeight 和 rowsGap 悄悄传给每一个子瓦片。每个瓦片据此算出自己的最小高度：行数乘以单元格高度，再加上行间距。就这么一行算术，网格在水平和垂直两个方向上都变得规整。而水平方向的列数，则由 AdaptiveGrid 的 minCellWidth 免费提供。"),
    cnSlide("agent-fast", "Why it was fast", AgentFast,
        "现在说说为什么这个特性写得快。第一，组件只是带 @memo 注解的普通函数，增量响应式由 memo 插件自动处理，不需要手写任何 diff 逻辑。第二，能复用的都复用了。第三，上下文局部变量，是一个干净小巧的传参机制。第四，UseComponentInfo 让组件自动注册进组件系统，而编码规范约束了内联样式、用 undefined 而不是 null 这些反模式，让智能体生成的代码，第一次就能编译通过。"),
    cnSlide("phone", "Phone · 440×900", PhoneShot,
        "验证阶段也很快。框架支持无头运行，通过 grasp 代理实时截图、检查层级。我们把窗口缩到手机尺寸，四百四乘九百，立刻就能看到：瓦片排成两列，Hero 占二乘二，A 和 B 并排，底部是一条通栏。"),
    cnSlide("fold", "Foldable · 870×950", FoldShot,
        "再切到折叠屏尺寸，八百七乘九百五。同样的代码，列数自动增加，瓦片重新排布，依旧不重叠，依旧规整。"),
    cnSlide("tablet", "Tablet · 1500×1000", TabletShot,
        "最后是平板，一千五乘一千。瓦片铺开成一行，列数更多。请注意，我们没有为任何一种屏幕尺寸写任何特判代码——响应式重排，完全来自 minCellWidth 这一个参数。这是免费的。"),
    cnSlide("pipeline", "One feature, one path", Pipeline,
        "无头测试框架加上 golden 图，让视觉回归变成一条命令。grasp 代理让智能体能实时看到它写出来的界面。而最后，你现在看到的这个视频，就是由 preso 框架——同一个工具链——自动导出成带中文旁白的 MP4。从写代码到出视频，整个闭环是完全自动化的。"),
    cnSlide("close", "Built agent-fast", Close,
        "所以，TileCard 不只是一个新组件，它是一条清晰路径的证明：复用原语、声明式组件、上下文局部、无头验证、自动导出。这就是一个智能体友好型框架的价值。谢谢观看。"),
], SLIDE_WIDE, { brand: "arkui3", label: "TileCard" })

/** The deck's intrinsic presentation options so the export renders it as authored. */
export function getPresentationOptions(): PresentationOptions {
    return {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Fade,
        transitionDurationMs: 350,
    }
}

export function main(): void {
    runPresentationCli(tilecardDeck, getPresentationOptions())
}
