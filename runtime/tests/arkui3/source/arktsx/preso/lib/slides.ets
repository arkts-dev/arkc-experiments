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
    FontFamily,
    FontLoader,
    HorizontalAlignment,
    IconByPathSVG,
    Image,
    ImageFit,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    TextAlignment,
    VerticalAlignment,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { Bullets, RevealFrom, RevealDirection, requirePresoCursor } from "./fragment"
import { slideIndexName } from "./deck"
import { currentSlideTheme } from "./theme"
import { CountUp, parseStatValue } from "./animatedNumber"
import { ImageBackground, PresoBackgroundKind, SlideBackground } from "./background"

// Layout scaffolds: ready-made compositions reading the active theme; "" == absent for optional strings.

/** Small accent label with a leading bar — used above slide titles. */
@memo
export function Kicker(text: string): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 14,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        Container({
            width: 40,
            height: 4,
            backgroundColor: theme.accent,
            corners: RoundedCorners.dp(2),
        })
        Text(text.toUpperCase(), {
            fontSize: theme.captionSize,
            color: theme.accent,
            letterSpacing: 2,
            fontFamily: theme.fontFamily,
        })
    }
}

/** Shared header: optional kicker + title + optional subtitle. */
@memo
export function SlideHeader(title: string, kicker: string, subtitle: string): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        if (kicker != "") {
            Kicker(kicker)
        }
        Text(title, { fontSize: theme.titleSize, color: theme.textPrimary, fontFamily: theme.fontFamily })
        if (subtitle != "") {
            Text(subtitle, { fontSize: theme.subtitleSize, color: theme.textSecondary, fontFamily: theme.fontFamily })
        }
    }
}

/** Standard content slide: themed background, optional header, then the `content` body. */
@memo
export function SlideFrame(
    title: string,
    content: @memo()() => void,
    kicker: string = "",
    subtitle: string = "",
    background: PresoBackgroundKind = PresoBackgroundKind.None,
    backgroundImage: string = "",
): void {
    const theme = currentSlideTheme()
    if (background == PresoBackgroundKind.Image) {
        ImageBackground(backgroundImage, (): void => {
            SlideFrameBody(title, content, kicker, subtitle, false)
        })
    } else {
        SlideBackground(background) {
            SlideFrameBody(title, content, kicker, subtitle, background == PresoBackgroundKind.None)
        }
    }
}

@memo
function SlideFrameBody(
    title: string,
    content: @memo()() => void,
    kicker: string,
    subtitle: string,
    opaque: boolean,
): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: opaque ? theme.background : Color.Transparent,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            SlideHeader(title, kicker, subtitle)
            content()
        }
    }
}

/** Hero cover: centered display title, accent bar, optional kicker/subtitle. */
@memo
export function CoverSlide(
    title: string,
    subtitle: string = "",
    kicker: string = "",
    background: PresoBackgroundKind = PresoBackgroundKind.None,
    backgroundImage: string = "",
    logo: string = "",
    attribution: string = "",
): void {
    if (background == PresoBackgroundKind.Image) {
        ImageBackground(backgroundImage, (): void => {
            CoverSlideBody(title, subtitle, kicker, false, logo, attribution)
        })
    } else {
        SlideBackground(background) {
            CoverSlideBody(title, subtitle, kicker, background == PresoBackgroundKind.None, logo, attribution)
        }
    }
}

@memo
function CoverSlideBody(title: string, subtitle: string, kicker: string, opaque: boolean, logo: string, attribution: string): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: opaque ? theme.background : Color.Transparent,
        padding: indents(40, 24),
    }) {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
            contentHorizontalAlignment: HorizontalAlignment.Center,
            // Main-axis (vertical) placement of the children block — the
            // default is Top, which pins a short cover block to the top edge;
            // center it so title + bar + subtitle sit mid-slide.
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            if (logo != "") {
                Row({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    Container({ widthPolicy: SizePolicy.Stretched, height: 1 })
                    Image(logo, { width: 148, height: 33, imageFit: ImageFit.Contain })
                }
            }
            if (kicker != "") {
                Kicker(kicker)
            }
            Text(title, {
                fontSize: theme.displaySize,
                color: theme.textPrimary,
                textAlign: TextAlignment.Center,
                fontFamily: theme.fontFamily,
                fontStyle: FontStyle.BOLD,
            })
            // Brand covers (with attribution) use their own composition; the
            // accent bar stays for plain covers.
            if (attribution == "") {
                Container({
                    width: 140,
                    height: 8,
                    backgroundColor: theme.accent,
                    corners: RoundedCorners.dp(4),
                })
            }
            if (subtitle != "") {
                Text(subtitle, {
                    fontSize: theme.subtitleSize,
                    color: theme.textSecondary,
                    textAlign: TextAlignment.Center,
                    fontFamily: theme.fontFamily,
                })
            }
            if (attribution != "") {
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
                Text(attribution, {
                    fontSize: theme.captionSize,
                    color: theme.textSecondary,
                    textAlign: TextAlignment.Center,
                    fontFamily: theme.fontFamily,
                })
            }
        }
    }
}

/** Full-bleed section break: big number, title, accent bar, subtitle. */
@memo
export function SectionDivider(
    sectionNumber: string,
    title: string,
    subtitle: string = "",
    background: PresoBackgroundKind = PresoBackgroundKind.None,
    backgroundImage: string = "",
    icon: string = "",
): void {
    if (background == PresoBackgroundKind.Image) {
        ImageBackground(backgroundImage, (): void => {
            SectionDividerBody(sectionNumber, title, subtitle, false, icon)
        })
    } else {
        SlideBackground(background) {
            SectionDividerBody(sectionNumber, title, subtitle, background == PresoBackgroundKind.None, icon)
        }
    }
}

@memo
function SectionDividerBody(sectionNumber: string, title: string, subtitle: string, opaque: boolean, icon: string = ""): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: opaque ? theme.background : Color.Transparent,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
        }) {
            if (icon != "") {
                IconByPathSVG(48, icon, { foreground: theme.accent })
            }
            Text(sectionNumber, { fontSize: theme.displaySize, color: theme.accent, fontFamily: theme.fontFamily })
            Text(title, { fontSize: theme.titleSize, color: theme.textPrimary, fontFamily: theme.fontFamily })
            Container({
                width: 120,
                height: 6,
                backgroundColor: theme.accent,
                corners: RoundedCorners.dp(3),
            })
            if (subtitle != "") {
                Text(subtitle, { fontSize: theme.subtitleSize, color: theme.textMuted, fontFamily: theme.fontFamily })
            }
        }
    }
}

/** Title + staggered bullet list. `startAt` offsets the first reveal step. */
@memo
export function BulletSlide(
    title: string,
    bullets: Array<string>,
    kicker: string = "",
    subtitle: string = "",
    startAt: int = 1,
): void {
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
            SlideHeader(title, kicker, subtitle)
            Bullets(bullets, startAt)
        }
    }
}

/** Centered pull-quote with a decorative mark and optional attribution. */
@memo
export function QuoteSlide(quote: string, attribution: string = ""): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
            contentHorizontalAlignment: HorizontalAlignment.Center,
        }) {
            // The quote speaks in the third accent family, so it is visibly a
            // different voice from the deck's primary accent rather than the
            // same blue at a larger size. The mark is a *tonal* fill — the
            // family's container tone, not the family itself — which is how a
            // large decorative glyph stays present without competing with the
            // words it introduces.
            Text("“", { fontSize: 120, color: theme.tertiaryContainer, fontFamily: theme.fontFamily })
            Text(quote, {
                fontSize: theme.titleSize,
                color: theme.textPrimary,
                textAlign: TextAlignment.Center,
                fontFamily: theme.fontFamily,
            })
            Container({
                width: 80,
                height: 6,
                backgroundColor: theme.tertiary,
                corners: RoundedCorners.dp(3),
            })
            if (attribution != "") {
                Text(attribution, { fontSize: theme.subtitleSize, color: theme.textMuted, fontFamily: theme.fontFamily })
            }
        }
    }
}

/** A single big-number stat. */
export interface Stat {
    value: string
    label: string
}

/**
 * Value/label font sizes for a stat row. A single Row must hold every stat —
 * two sibling rows drop the second row's children (repeat-in-function memo
 * callsite handling) — so past four columns the type steps down until six
 * fit without the value wrapping mid-number or the label mid-word.
 */
function statTypeSizes(count: int, displaySize: int, bodySize: int, captionSize: int): Array<int> {
    if (count <= 4) return [displaySize, bodySize]
    if (count <= 6) return [56, captionSize]
    return [44, captionSize]
}

/** Big-number stats in one row, each revealed in turn. `animate` counts each value up on reveal. */
@memo
export function StatSlide(
    stats: Array<Stat>,
    title: string = "",
    kicker: string = "",
    animate: boolean = false,
): void {
    const theme = currentSlideTheme()
    const sizes = statTypeSizes(stats.length, theme.displaySize, theme.bodySize, theme.captionSize)
    const valueSize = sizes[0]
    const labelSize = sizes[1]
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
        }) {
            if (title != "") {
                SlideHeader(title, kicker, "")
            }
            Row({
                contentGap: theme.gap * 3,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentHorizontalAlignment: HorizontalAlignment.Center,
            }) {
                RepeatByArray(stats, (s: Stat, index: int): int => index,
                    (s: Stat, index: int): void => {
                        RevealFrom(index + 1, RevealDirection.Up) {
                            if (animate) {
                                AnimatedStat(s.value, s.label, index + 1, valueSize, labelSize)
                            } else {
                                Column({
                                    contentGap: 8,
                                    widthPolicy: SizePolicy.Wrapped,
                                    heightPolicy: SizePolicy.Wrapped,
                                    contentHorizontalAlignment: HorizontalAlignment.Center,
                                }) {
                                    Text(s.value, { fontSize: valueSize, color: theme.accent, fontFamily: theme.fontFamily })
                                    Text(s.label, { fontSize: labelSize, color: theme.textMuted, fontFamily: theme.fontFamily })
                                }
                            }
                        }
                    })
            }
        }
    }
}

/** A stat whose value counts up when its reveal step fires. */
@memo
function AnimatedStat(value: string, label: string, at: int, valueSize: int, labelSize: int): void {
    const theme = currentSlideTheme()
    const cursor = requirePresoCursor()
    const parsed = parseStatValue(value)
    Column({
        contentGap: 8,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        CountUp(parsed.value, parsed.decimals, parsed.suffix, cursor.value.fragment >= at, valueSize, theme.accent)
        Text(label, { fontSize: labelSize, color: theme.textMuted, fontFamily: theme.fontFamily })
    }
}

/** Two-column split; `left`/`right` are named @memo functions (the plugin tracks callsites). */
@memo
export function SplitSlide(left: @memo()() => void, right: @memo()() => void): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter),
    }) {
        Row({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                left()
            }
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                right()
            }
        }
    }
}

/** Themed surface panel with an optional title and a hairline border. */
@memo
export function Card(title: string, content: @memo()() => void): void {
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
            if (title != "") {
                Text(title, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily })
            }
            content()
        }
    }
}

/**
 * Accent-edged note box: a tonal panel with a left accent bar and an optional
 * lead-in title.
 *
 * The note is an aside, so it speaks in the tertiary family rather than in the
 * deck's primary one — the reference's `tertiaryContainer` exists for exactly
 * this, a filled area set apart from the page that is not the main message.
 * Filling it with `surface` and edging it with the primary accent, as it did
 * before, made it visually identical to a [Card]: the two are both a rectangle
 * with a hairline, and only the six-pixel bar told them apart. The border is
 * `tertiaryDim` rather than the shared outline role, so the box is bounded by
 * its own family instead of by a grey that belongs to the page.
 */
@memo
export function Callout(text: string, title: string = ""): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.tertiaryContainer,
        stroke: stroke(1, theme.tertiaryDim),
        corners: RoundedCorners.dp(theme.radius),
        padding: indents(theme.gap),
    }) {
        Row({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({
                width: 6,
                heightPolicy: SizePolicy.Stretched,
                backgroundColor: theme.tertiary,
                corners: RoundedCorners.dp(3),
            })
            Column({
                contentGap: 8,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                if (title != "") {
                    Text(title, { fontSize: theme.captionSize, color: theme.onTertiaryContainer, letterSpacing: 1, fontFamily: theme.fontFamily, minFontSize: theme.captionSize * 3 / 4, maxFontSize: theme.captionSize })
                }
                Text(text, { fontSize: theme.bodySize, color: theme.onTertiaryContainer, fontFamily: theme.fontFamily, minFontSize: theme.bodySize * 3 / 4, maxFontSize: theme.bodySize })
            }
        }
    }
}

/** One panel in [Panels]: an optional heading plus a named @memo body. */
export interface Panel {
    title: string
    content: @memo()() => void
}

/**
 * N equal-width themed panels in a row, each sized to its own content. The row
 * and panels are height-wrapped (unlike [Card]'s single-panel shape) so a
 * panel with long body copy grows instead of clipping it against a fixed cell
 * — the panel is a full-width column child, so the enclosing slide column
 * absorbs the extra height. Widths stay Stretched so the panels still divide
 * the row equally; heights may differ across panels.
 */
@memo
export function Panels(panels: Array<Panel>): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        RepeatByArray(panels, (panel: Panel, index: int): int => index,
            (panel: Panel, index: int): void => {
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
                        if (panel.title != "") {
                            Text(panel.title, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily })
                        }
                        panel.content()
                    }
                }
            })
    }
}

/** Numbered table-of-contents; each row reveals on successive advances, offset by `startAt`. */
@memo
export function AgendaSlide(
    title: string,
    items: Array<string>,
    kicker: string = "",
    startAt: int = 1,
): void {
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
            SlideHeader(title, kicker, "")
            Column({
                contentGap: theme.gap,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                RepeatByArray(items, (item: string, index: int): int => index,
                    (item: string, index: int): void => {
                        RevealFrom(startAt + index, RevealDirection.Left) {
                            AgendaRow(slideIndexName(index), item)
                        }
                    })
            }
        }
    }
}

@memo
function AgendaRow(itemNumber: string, label: string): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: theme.gap,
        verticalAlignment: VerticalAlignment.Center,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(itemNumber, { fontSize: theme.subtitleSize, color: theme.accent, fontFamily: theme.fontFamily })
        Text(label, { fontSize: theme.titleSize, color: theme.textPrimary, fontFamily: theme.fontFamily })
    }
}

/** A numbered step in [StepsSlide]. */
export interface Step {
    label: string
    detail: string
    /** Optional SVG path rendered in the number chip. */
    // @SuppressWarnings("optional-interface-property")
    icon?: string
}

/** Horizontal numbered steps; each step reveals on successive advances, offset by `startAt`. */
@memo
export function StepsSlide(
    steps: Array<Step>,
    title: string = "",
    kicker: string = "",
    startAt: int = 1,
): void {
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
            if (title != "") {
                SlideHeader(title, kicker, "")
            }
            Row({
                contentGap: theme.gap * 3,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentHorizontalAlignment: HorizontalAlignment.Center,
            }) {
                RepeatByArray(steps, (step: Step, index: int): int => index,
                    (step: Step, index: int): void => {
                        RevealFrom(startAt + index, RevealDirection.Up) {
                            StepItem(index, `${index + 1}`, step.label, step.detail, step.icon)
                        }
                    })
            }
        }
    }
}

@memo
/**
 * One step of a process slide. The disc takes its hue from the step's
 * *position*, so a process reads as a progression — one accent family per
 * stage, cycling through all three. Every disc used to be the primary accent,
 * which is what a deck looks like when only one accent role is ever live.
 *
 * The billboard's `StepsFlow` draws the same idiom; the two must agree or a
 * process renders differently in a deck and on a board.
 */
function StepItem(index: int, stepNumber: string, label: string, detail: string, icon?: string): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 12,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        Container({
            width: 72,
            height: 72,
            backgroundColor: theme.accentAt(index),
            corners: RoundedCorners.Circle,
            alignment: Alignment.Center,
        }) {
            if ((icon ?? "") != "") {
                // @SuppressWarnings("redundant-non-null-assertion")
                IconByPathSVG(30, icon!, { foreground: theme.onAccentAt(index) })
            } else {
                Text(stepNumber, { fontSize: theme.subtitleSize, color: theme.onAccentAt(index), fontFamily: theme.fontFamily })
            }
        }
        Text(label, { fontSize: theme.bodySize, color: theme.textPrimary, fontFamily: theme.fontFamily })
        if (detail != "") {
            Text(detail, { fontSize: theme.captionSize, color: theme.textMuted, textAlign: TextAlignment.Center, fontFamily: theme.fontFamily })
        }
    }
}

// ── Code highlighting ──────────────────────────────────────────────────────

/** Highlight kinds for [tokenizeCodeLine]. */
const CODE_SEGMENT_PLAIN: int = 0
const CODE_SEGMENT_KEYWORD: int = 1
const CODE_SEGMENT_STRING: int = 2
const CODE_SEGMENT_COMMENT: int = 3
const CODE_SEGMENT_NUMBER: int = 4

const CODE_KEYWORDS: string = "const,let,var,function,export,import,from,return,if,else,for,while,do,new,class,interface,void,true,false,null,undefined,async,await,this,enum"

// Split once at module load — the tokenizer calls isCodeKeyword per word, and
// code slides re-tokenize on every mount (slides unmount/remount per navigation).
const CODE_KEYWORD_LIST: Array<string> = CODE_KEYWORDS.split(",")

function isCodeKeyword(word: string): boolean {
    for (let i: int = 0; i < CODE_KEYWORD_LIST.length; i++) {
        if (CODE_KEYWORD_LIST[i] == word) return true
    }
    return false
}

function isWordChar(c: string): boolean {
    return (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || (c >= "0" && c <= "9") || c == "_"
}

/** One highlighted span of a source line. */
interface CodeSegment {
    text: string
    kind: int
}

/**
 * Splits one source line into plain/keyword/string/comment/number segments —
 * a pragmatic TypeScript highlighter, not a parser: line comments, double-
 * quoted strings, keywords, and leading-independent number literals.
 */
function tokenizeCodeLine(line: string): Array<CodeSegment> {
    const segments: Array<CodeSegment> = []
    let plain = ""
    let i: int = 0
    while (i < line.length) {
        const c = line.substring(i, i + 1)
        if (c == "/" && line.substring(i + 1, i + 2) == "/") {
            if (plain != "") {
                segments.push({ text: plain, kind: CODE_SEGMENT_PLAIN })
                plain = ""
            }
            segments.push({ text: line.substring(i), kind: CODE_SEGMENT_COMMENT })
            return segments
        }
        if (c == "\"") {
            let j = i + 1
            while (j < line.length && line.substring(j, j + 1) != "\"") j++
            if (plain != "") {
                segments.push({ text: plain, kind: CODE_SEGMENT_PLAIN })
                plain = ""
            }
            segments.push({ text: line.substring(i, j + 1), kind: CODE_SEGMENT_STRING })
            i = j + 1
            continue
        }
        if (isWordChar(c)) {
            let j = i
            while (j < line.length && isWordChar(line.substring(j, j + 1))) j++
            const word = line.substring(i, j)
            if (isCodeKeyword(word)) {
                if (plain != "") {
                    segments.push({ text: plain, kind: CODE_SEGMENT_PLAIN })
                    plain = ""
                }
                segments.push({ text: word, kind: CODE_SEGMENT_KEYWORD })
            } else {
                plain += word
            }
            i = j
            continue
        }
        plain += c
        i++
    }
    if (plain != "") {
        segments.push({ text: plain, kind: CODE_SEGMENT_PLAIN })
    }
    return segments
}

@memo
function CodeSegmentText(segment: CodeSegment, fontSize: int, fontFamily: FontFamily): void {
    const theme = currentSlideTheme()
    let color = theme.textPrimary
    if (segment.kind == CODE_SEGMENT_KEYWORD) color = theme.accent
    else if (segment.kind == CODE_SEGMENT_STRING) color = theme.accentAlt
    else if (segment.kind == CODE_SEGMENT_COMMENT) color = theme.textMuted
    else if (segment.kind == CODE_SEGMENT_NUMBER) color = theme.textSecondary
    Text(segment.text, { fontSize: fontSize, color: color, fontFamily: fontFamily })
}

/** One source line as a row of colored segments; blank lines keep their height. */
@memo
function CodeLine(line: string, fontSize: int, fontFamily: FontFamily): void {
    const theme = currentSlideTheme()
    const segments = tokenizeCodeLine(line)
    if (segments.length == 0) {
        Text(" ", { fontSize: fontSize, color: theme.textPrimary, fontFamily: fontFamily })
        return
    }
    // Stretched so segments anchor at the card's start edge — a wrapped row
    // centers inside the code card's content block instead.
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        RepeatByArray(segments, (s: CodeSegment, index: int): int => index,
            (s: CodeSegment, index: int): void => {
                CodeSegmentText(s, fontSize, fontFamily)
            })
    }
}

// The monospace face [Code] uses by default. No mono font ships with the
// framework, so preso bundles one (resources/fonts/DejaVuSansMono.ttf) and
// registers it asset-root-relative — never by absolute filesystem path, which
// would only resolve on the machine that hardcoded it. A deck-local
// "fonts/<mono>.ttf" asset wins if present. Registration MUST happen before
// the app loop starts (see [registerPresoFonts]): a face registered lazily
// from inside the first [Code] render attaches to the node but never reaches
// the already-built paragraph, and code silently renders proportional.
const MONO_ASSETS: string[] = [
    "resources/fonts/DejaVuSansMono.ttf",
    "fonts/DejaVuSansMono.ttf",
]
// Documented deviation from the no-module-mutable rule (same shape as the
// icon-path cache in diagram/lib/render/draw.ets): write-once during
// [registerPresoFonts] before the app loop starts, never rewritten, and a
// single font handle is exactly the bounded resource a module cache should hold.
let monoFace: FontFamily | undefined = undefined

/**
 * Registers preso's bundled faces (mono + mono bold) before the app loop
 * starts. Called by the deck entry points ([runPresentationCli] /
 * [RunPresentation]); calling it twice is a no-op.
 */
export function registerPresoFonts(): void {
    FontLoader.registerFontFile("resources/fonts/DejaVuSansMono-Bold.ttf")
    for (let i = 0; i < MONO_ASSETS.length; i++) {
        if (FontLoader.registerFontFile(MONO_ASSETS[i])) {
            monoFace = FontFamily.fromUrl(MONO_ASSETS[i])
            return
        }
    }
}

export function monoFontFamily(): FontFamily {
    if (monoFace === undefined) {
        registerPresoFonts()
        if (monoFace === undefined) monoFace = FontFamily.Default
    }
    return monoFace!
}

/**
 * A code block on a surface panel, lightly syntax-highlighted (keywords,
 * strings, comments). Defaults to the best available monospace face (see
 * [monoFontFamily]); pass an explicit `fontFamily` to override — e.g.
 * `FontFamily.fromUrl("/fonts/<mono>.ttf")` for a face bundled with the deck.
 */
@memo
export function Code(code: string, language: string = "", fontFamily: FontFamily = monoFontFamily()): void {
    const theme = currentSlideTheme()
    // Long samples step type down so the card clears the footer zone: at body
    // size a 13-line sample plus header overruns the slide's content box.
    const lines = code.split("\n")
    const dense = lines.length > 10
    // A custom face (the mono default) runs taller line boxes than the theme
    // face at the same size — code-heavy slides re-starve their siblings. Step
    // the glyph size down to keep the block's height roughly where it was.
    const base = dense ? 20 : theme.bodySize
    const codeSize = fontFamily !== FontFamily.Default ? Math.max(14, base - 2).toInt() : base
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
        }) {
            if (language != "") {
                Text(language.toUpperCase(), { fontSize: theme.captionSize, color: theme.textMuted, letterSpacing: 1, fontFamily: theme.fontFamily })
            }
            RepeatByArray(lines, (line: string, index: int): int => index,
                (line: string, index: int): void => {
                    CodeLine(line, codeSize, fontFamily)
                })
        }
    }
}

/** Full-slide code scaffold: header + [Code] block. */
@memo
export function CodeSlide(
    title: string,
    code: string,
    language: string = "",
    kicker: string = "",
): void {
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
            SlideHeader(title, kicker, "")
            Code(code, language)
        }
    }
}
