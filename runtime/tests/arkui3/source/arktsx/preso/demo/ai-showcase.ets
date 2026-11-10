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
import { Process } from "arktsx.io"
import { HttpClient } from "arktsx.http-client"
import {
    Alignment,
    AmbientTheme,
    Column,
    Container,
    getGraspProxyEnv,
    indents,
    Markdown,
    RoundedCorners,
    Row,
    SizePolicy,
    size,
    stroke,
    Text,
    VerticalAlignment,
} from "arktsx.ui"
import {
    AIController,
    WithAI,
    AIText,
    AIMarkdown,
    AICode,
    AIList,
    AILayout,
    AIImage,
    AISpeech,
    AIVideo,
    AITranslate,
    AITheme,
    A2UI,
    getAIConfig,
    LlmVendor,
} from "arktsx.ai-components"
import {
    AgendaSlide,
    CoverSlide,
    currentSlideTheme,
    deckOf,
    HUAWEI_DARK_THEME,
    HUAWEI_THEME,
    PresoBackgroundKind,
    PresoDeck,
    ProvideSlideTheme,
    runPresentationCli,
    SectionDivider,
    slideOf,
    SLIDE_WIDE,
    SlideTransitionKind,
    SplitSlide,
} from "../lib/index"

// This deck advertises @arktsx/ai-components: every component gets its own slide
// with a live demo on the right and a feature list on the left. It renders in the
// Huawei corporate style (flat white pages, brand red #C4161D, hairline rules).
//
// The visible slide content is English; speaker notes carry a "zh" localization
// (notesByLanguage) so `--language zh` narrates the same deck in Chinese.

// A single controller is built in main() and shared by every slide — one HTTP
// client, one Yandex vendor config. Set YANDEX_API_KEY + YANDEX_FOLDER_ID to
// drive the live demos; without them each slide shows a hint instead.
// Static fields (not module-level `let`) so the mutable demo state has one owner.
class DemoEnv {
    static aiController: AIController | undefined = undefined
    static a2uiController: AIController | undefined = undefined
    static hasYandexAuth: boolean = false
    static hasDeepseekAuth: boolean = false
}

function readEnv(name: string): string {
    const value = Process.current().getEnv(name)
    return value.length > 0 ? value.trim() : ""
}

function buildAIController(): AIController {
    const config = getAIConfig(LlmVendor.Yandex, readEnv("YANDEX_API_KEY"))
    config.folderId = readEnv("YANDEX_FOLDER_ID")
    return new AIController(new HttpClient(), config)
}

// A2UI needs a model that reliably emits its strict JSONL schema; YandexGPT
// doesn't, so the A2UI demo runs on DeepSeek instead of the shared Yandex client.
function buildDeepseekController(): AIController {
    return new AIController(new HttpClient(), getAIConfig(LlmVendor.DeepSeek, readEnv("DEEPSEEK_API_KEY")))
}

// ── Cover & close ──────────────────────────────────────────────────────────

@memo
function Cover(): void {
    CoverSlide("AI Components", "Intelligence, drop-in — eleven components that make any ArkTS app think.", "arktsx.ai-components")
}

@memo
function Close(): void {
    CoverSlide("Ship intelligence", "Eleven components. One scope. Every app can think.", "arktsx.ai-components")
}

// ── Section dividers (Huawei dark for the break) ───────────────────────────

@memo
function TextDivider(): void {
    ProvideSlideTheme(HUAWEI_DARK_THEME) {
        SectionDivider("01", "Text intelligence", "understand, compose, translate", PresoBackgroundKind.Gradient)
    }
}

@memo
function MediaDivider(): void {
    ProvideSlideTheme(HUAWEI_DARK_THEME) {
        SectionDivider("02", "Media & surfaces", "image, speech, video, full UI", PresoBackgroundKind.Gradient)
    }
}

// ── Agenda ────────────────────────────────────────────────────────────────

@memo
function Agenda(): void {
    AgendaSlide("The lineup", [
        "Text — AIText, AIMarkdown, AICode, AIList, AILayout, AITranslate, AITheme",
        "Media & surfaces — AIImage, AISpeech, AIVideo, A2UI",
    ], "agenda")
}

// ── Shared slide pieces ────────────────────────────────────────────────────

/** Left column of a component slide: title, pitch, API signature, feature bullets. */
@memo
function FeatureBlock(title: string, pitch: string, api: string, @memo content: () => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 18,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.StartTop,
        padding: indents(0, 28, 0, 0),
    }) {
        Text(title, { fontSize: theme.titleSize, color: theme.textPrimary })
        Text(pitch, { fontSize: theme.subtitleSize, color: theme.textSecondary })
        Container({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: theme.surface,
            corners: RoundedCorners.dp(theme.radius),
            stroke: stroke(1, theme.surfaceBorder),
            padding: indents(30, 16, 30, 16),
        }) {
            Text(api, { fontSize: theme.subtitleSize, color: theme.accent })
        }
        Column({ contentGap: 14, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            content()
        }
    }
}

/** One accent-dot bullet in a feature list. */
@memo
function FeatureLine(text: string): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 12,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        Container({ width: 8, height: 8, backgroundColor: theme.accent, corners: RoundedCorners.Circle })
        Text(text, { fontSize: theme.bodySize, color: theme.textPrimary })
    }
}

/** Right column: the exact call (TS-highlighted), then the live demo. */
@memo
function DemoStage(example: string, @memo content: () => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 16,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.StartTop,
        padding: indents(0, 28, 0, 0),
    }) {
        Markdown("```typescript\n" + example + "\n```", { codeFontSize: 20 })
        if (DemoEnv.hasYandexAuth) {
            WithAI(DemoEnv.aiController!) {
                content()
            }
        } else {
            Text("Set YANDEX_API_KEY and YANDEX_FOLDER_ID to run the live demo", { fontSize: theme.bodySize, color: theme.textMuted })
        }
    }
}

/** Right column for the A2UI demo, scoped to the DeepSeek controller. */
@memo
function DeepseekDemoStage(example: string, @memo content: () => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 16,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.StartTop,
        padding: indents(0, 28, 0, 0),
    }) {
        Markdown("```typescript\n" + example + "\n```", { codeFontSize: 20 })
        if (DemoEnv.hasDeepseekAuth) {
            WithAI(DemoEnv.a2uiController!) {
                content()
            }
        } else {
            Text("Set DEEPSEEK_API_KEY to run the live demo", { fontSize: theme.bodySize, color: theme.textMuted })
        }
    }
}

// ── Act 1 — text intelligence ──────────────────────────────────────────────

@memo
function TextFeatures(): void {
    FeatureBlock("AIText", "One prompt, a paragraph of copy — streamed live.", "AIText(prompt: string, language: string, length: int)") {
        FeatureLine("Streams partial copy as the model generates")
        FeatureLine("Language and length controls")
        FeatureLine("Copy button and elapsed timer")
    }
}

@memo
function TextDemo(): void {
    DemoStage('AIText("Explain the AI component suite in one sentence", "English", 24)') {
        AIText("Explain the AI component suite in one sentence", "English", 24)
    }
}

@memo
function TextSlide(): void {
    SplitSlide(TextFeatures, TextDemo)
}

@memo
function MarkdownFeatures(): void {
    FeatureBlock("AIMarkdown", "Structured prose from one prompt.", "AIMarkdown(prompt: string, length: int, language: string)") {
        FeatureLine("One prompt to structured prose")
        FeatureLine("Renders headings, lists and emphasis")
        FeatureLine("Copy button and elapsed timer")
    }
}

@memo
function MarkdownDemo(): void {
    DemoStage('AIMarkdown("three key features of AI components", 30, "English")') {
        AIMarkdown("three key features of AI components", 30, "English")
    }
}

@memo
function MarkdownSlide(): void {
    SplitSlide(MarkdownFeatures, MarkdownDemo)
}

@memo
function CodeFeatures(): void {
    FeatureBlock("AICode", "A snippet in any language, on demand.", "AICode(prompt: string, language: string)") {
        FeatureLine("Syntax-aware, ready to paste")
        FeatureLine("Language picked per call")
        FeatureLine("Streams as it types")
    }
}

@memo
function CodeDemo(): void {
    DemoStage('AICode("a helper that greets a user in three languages", "typescript")') {
        AICode("a helper that greets a user in three languages", "typescript")
    }
}

@memo
function CodeSlide(): void {
    SplitSlide(CodeFeatures, CodeDemo)
}

@memo
function ListFeatures(): void {
    FeatureBlock("AIList", "Distill any topic into takeaways.", "AIList(prompt: string, language: string, count: int)") {
        FeatureLine("Count is yours to set")
        FeatureLine("Streams each point as it lands")
        FeatureLine("Copy button and elapsed timer")
    }
}

@memo
function ListDemo(): void {
    DemoStage('AIList("Top 3 reasons to adopt AI components in an ArkTS app", "English", 3)') {
        AIList("Top 3 reasons to adopt AI components in an ArkTS app", "English", 3)
    }
}

@memo
function ListSlide(): void {
    SplitSlide(ListFeatures, ListDemo)
}

@memo
function LayoutFeatures(): void {
    FeatureBlock("AILayout", "The model picks the layout.", "AILayout(prompt: string, content: () => void)") {
        FeatureLine("Horizontal or vertical, decided by the LLM")
        FeatureLine("Content re-parents into the chosen flow")
        FeatureLine("One line of code to a smart layout")
    }
}

@memo
function StatTile(value: string, label: string): void {
    const theme = currentSlideTheme()
    Column({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.Center,
        padding: indents(10, 18),
        backgroundColor: theme.surface,
        corners: RoundedCorners.dp(theme.radius),
        stroke: stroke(1, theme.surfaceBorder),
    }) {
        Text(value, { fontSize: theme.subtitleSize, color: theme.accent })
        Text(label, { fontSize: theme.bodySize, color: theme.textSecondary })
    }
}

@memo
function LayoutDemo(): void {
    DemoStage('AILayout("three key metrics for a fitness dashboard") { StatTile("12k", "steps") · StatTile("8.5h", "sleep") · StatTile("420", "kcal") }') {
        AILayout("three key metrics for a fitness dashboard") {
            StatTile("12k", "steps")
            StatTile("8.5h", "sleep")
            StatTile("420", "kcal")
        }
    }
}

@memo
function LayoutSlide(): void {
    SplitSlide(LayoutFeatures, LayoutDemo)
}

@memo
function TranslateFeatures(): void {
    FeatureBlock("AITranslate", "Auto-detected source, streamed translation.", "AITranslate(text: string, from: string = \"auto\", to: string)") {
        FeatureLine("Source language auto-detected")
        FeatureLine("Streams the translation live")
        FeatureLine("The same phrase in many languages")
    }
}

@memo
function TranslateDemo(): void {
    DemoStage('AITranslate("人工智能正在改变每一个应用。", "auto", "en" | "fr" | "ru" | "ja")') {
        Column({ contentGap: 10, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
            AITranslate("人工智能正在改变每一个应用。", "auto", "en")
            AITranslate("人工智能正在改变每一个应用。", "auto", "fr")
            AITranslate("人工智能正在改变每一个应用。", "auto", "ru")
            AITranslate("人工智能正在改变每一个应用。", "auto", "ja")
        }
    }
}

@memo
function TranslateSlide(): void {
    SplitSlide(TranslateFeatures, TranslateDemo)
}

@memo
function ThemeFeatures(): void {
    FeatureBlock("AITheme", "One prompt, one color theme.", "AITheme(prompt: string, content: () => void)") {
        FeatureLine("The LLM generates primary, background and accent colors")
        FeatureLine("Children render inside the generated theme scope")
        FeatureLine("One prompt to a cohesive palette")
    }
}

/** A themed card whose colors all come from the ambient (AI-generated) theme. */
@memo
function ThemeCard(): void {
    Column({ contentGap: 12, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
        Container({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: AmbientTheme().colors.background.surface,
            corners: RoundedCorners.dp(12),
            stroke: stroke(1, AmbientTheme().colors.foreground.level4),
            padding: indents(24, 20),
        }) {
            Column({ contentGap: 10, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
                Text("Themed card", { fontSize: 22, color: AmbientTheme().colors.base.primary })
                Text("Heading, body, and accent colors are generated by the LLM.", { fontSize: 15, color: AmbientTheme().colors.foreground.level1 })
                Row({ contentGap: 8, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
                    Container({ width: 28, height: 28, backgroundColor: AmbientTheme().colors.base.primary, corners: RoundedCorners.Circle })
                    Container({ width: 28, height: 28, backgroundColor: AmbientTheme().colors.special.rating, corners: RoundedCorners.Circle })
                    Container({ width: 28, height: 28, backgroundColor: AmbientTheme().colors.background.primary, corners: RoundedCorners.Circle })
                }
            }
        }
    }
}

@memo
function ThemeDemo(): void {
    DemoStage('AITheme("deep sea serenity") { ThemeCard() }') {
        AITheme("deep sea serenity") {
            ThemeCard()
        }
    }
}

@memo
function ThemeSlide(): void {
    SplitSlide(ThemeFeatures, ThemeDemo)
}

// ── Act 2 — media & surfaces ──────────────────────────────────────────────

@memo
function ImageFeatures(): void {
    FeatureBlock("AIImage", "A picture from a sentence.", "AIImage(prompt: string, size: Size, generationSize: string)") {
        FeatureLine("CogView-class image generation")
        FeatureLine("Size on demand")
        FeatureLine("Errors surface as status, not crash")
    }
}

@memo
function ImageDemo(): void {
    DemoStage('AIImage("Julia Dream", size(240, 240))') {
        Row({ contentGap: 16, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
            AIImage("Julia Dream", size(240, 240))
            AIImage("Julia Dream", size(240, 240))
        }
    }
}

@memo
function ImageSlide(): void {
    SplitSlide(ImageFeatures, ImageDemo)
}

@memo
function SpeechFeatures(): void {
    FeatureBlock("AISpeech", "Speak any text aloud.", "AISpeech(prompt: string, length: int, language: string)") {
        FeatureLine("Natural voices per language")
        FeatureLine("Autoplays the result")
        FeatureLine("Vendor voices come from config")
    }
}

@memo
function SpeechDemo(): void {
    DemoStage('AISpeech("Welcome to the AI components showcase.", 30, "en-US")') {
        AISpeech("Welcome to the AI components showcase.", 30, "en-US")
    }
}

@memo
function SpeechSlide(): void {
    SplitSlide(SpeechFeatures, SpeechDemo)
}

@memo
function VideoFeatures(): void {
    FeatureBlock("AIVideo", "A moving picture from a prompt.", "AIVideo(prompt: string, size: Size, length: int)") {
        FeatureLine("Async generation, polled to completion")
        FeatureLine("Auto-plays on completion")
        FeatureLine("Size and length on demand")
    }
}

@memo
function VideoDemo(): void {
    DemoStage('AIVideo("flowing red ribbons", size(256, 144), 5)') {
        AIVideo("flowing red ribbons", size(256, 144), 5)
    }
}

@memo
function VideoSlide(): void {
    SplitSlide(VideoFeatures, VideoDemo)
}

@memo
function A2UIFeatures(): void {
    FeatureBlock("A2UI", "A whole screen from a sentence.", "A2UI(prompt: string)") {
        FeatureLine("JSONL stream, rendered live")
        FeatureLine("Nested components, dense layout")
        FeatureLine("The full a2ui surface pipeline")
    }
}

@memo
function A2UIDemo(): void {
    DeepseekDemoStage('A2UI("a compact login form")') {
        A2UI("a compact login form")
    }
}

@memo
function A2UISlide(): void {
    SplitSlide(A2UIFeatures, A2UIDemo)
}

// ── Deck ───────────────────────────────────────────────────────────────────

const showcaseDeck: PresoDeck = deckOf("AI Components", [
    slideOf("cover", "AI Components", Cover, 0,
        "Eleven components that bring intelligence to any ArkTS app. Each one gets its own slide — a live demo beside its feature list.",
        { "zh": "十一个组件为任何 ArkTS 应用带来智能。每个组件都有专属页面——左侧特性列表，右侧实时演示。" }),
    slideOf("agenda", "The lineup", Agenda, 2,
        "The full lineup: seven text-intelligence components and four media and surface components.",
        { "zh": "完整阵容：七个文本智能组件，四个媒体与界面组件。" }),
    slideOf("text-divider", "Text intelligence", TextDivider, 0,
        "Act one. The components that understand, compose, and translate.",
        { "zh": "第一幕。理解、撰写与翻译的组件。" }),
    slideOf("ai-text", "AIText", TextSlide, 0,
        "AIText turns one prompt into a paragraph of copy, streamed live with copy and timer controls.",
        { "zh": "AIText 将一句提示变成一段文案，实时流式生成，并带有复制与计时控件。" }),
    slideOf("ai-markdown", "AIMarkdown", MarkdownSlide, 0,
        "AIMarkdown produces structured prose — headings, lists, and emphasis — from a single prompt.",
        { "zh": "AIMarkdown 从单句提示生成结构化文章——标题、列表与强调。" }),
    slideOf("ai-code", "AICode", CodeSlide, 0,
        "AICode writes a snippet in any language on demand.",
        { "zh": "AICode 按需生成任意语言的代码片段。" }),
    slideOf("ai-list", "AIList", ListSlide, 0,
        "AIList distills any topic into a numbered set of takeaways.",
        { "zh": "AIList 把任何主题提炼成编号的要点清单。" }),
    slideOf("ai-layout", "AILayout", LayoutSlide, 0,
        "AILayout lets the model decide horizontal or vertical, then re-parents the content.",
        { "zh": "AILayout 让模型决定横向或纵向，再把内容重新挂接到相应布局。" }),
    slideOf("ai-translate", "AITranslate", TranslateSlide, 0,
        "AITranslate auto-detects the source language and streams the translation live.",
        { "zh": "AITranslate 自动识别源语言并实时流式翻译。" }),
    slideOf("ai-theme", "AITheme", ThemeSlide, 0,
        "AITheme generates a color theme from a prompt and renders its children under it.",
        { "zh": "AITheme 从一句提示生成配色主题，并在该主题下渲染其子内容。" }),
    slideOf("media-divider", "Media & surfaces", MediaDivider, 0,
        "Act two. The components that generate image, speech, video, and full screens.",
        { "zh": "第二幕。生成图像、语音、视频与完整界面的组件。" }),
    slideOf("ai-image", "AIImage", ImageSlide, 0,
        "AIImage generates a picture from a sentence.",
        { "zh": "AIImage 从一句话生成一张图片。" }),
    slideOf("ai-speech", "AISpeech", SpeechSlide, 0,
        "AISpeech speaks any text aloud in a natural voice.",
        { "zh": "AISpeech 用自然音色把任意文本朗读出来。" }),
    slideOf("ai-video", "AIVideo", VideoSlide, 0,
        "AIVideo generates a moving picture from a prompt.",
        { "zh": "AIVideo 从一句话生成一段动态视频。" }),
    slideOf("a2ui", "A2UI", A2UISlide, 0,
        "A2UI generates a whole screen from a sentence, streamed as JSONL and rendered live.",
        { "zh": "A2UI 从一句话生成一整个界面，以 JSONL 流式输出并实时渲染。" }),
    slideOf("close", "Ship intelligence", Close, 0,
        "Eleven components, one scope. Every app can think.",
        { "zh": "十一个组件，一套体系，每个应用都能思考。" }),
], SLIDE_WIDE, { brand: "arktsx.ai-components", label: "AI Components" })

export function main(): void {
    DemoEnv.hasYandexAuth = readEnv("YANDEX_API_KEY").length > 0 && readEnv("YANDEX_FOLDER_ID").length > 0
    DemoEnv.hasDeepseekAuth = readEnv("DEEPSEEK_API_KEY").length > 0
    DemoEnv.aiController = buildAIController()
    DemoEnv.a2uiController = buildDeepseekController()
    runPresentationCli(showcaseDeck, {
        theme: HUAWEI_THEME,
        transition: SlideTransitionKind.Slide,
        transitionDurationMs: 450,
        graspUrl: getGraspProxyEnv() ?? "arkts-aishowcase@localhost:4001",
    })
}
