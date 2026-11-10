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
    Color,
    Column,
    Container,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    VerticalAlignment,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { DenseSlide, HighlightedText, HighlightedTextMode } from "./dense"
import { currentSlideTheme } from "./theme"

// Transform slides — the "from X to Y" grammar of Chinese corporate decks:
// two spec cards (the before and after states) flanking a wider tool card,
// joined by accent arrows, with a muted footnote under the diagram. The
// classic shape is a platform migration: "APP Android/iOS → AI Migration
// Tool → APP HarmonyOS". Cards keep their own corner radius (12dp) and read
// their fill/border from the card data, so a deck styles its tool "bubble"
// without the scaffold knowing which card is special.

/** One `label: value` line of a [SpecCard]. */
export interface SpecLine {
    label: string
    value: string
}

/**
 * A rounded card of stacked `label: value` spec lines under a bold title.
 * `fill`/`border` are optional per-card styling — e.g. a gray-filled
 * "bubble" for the tool card between plain before/after cards.
 */
export interface SpecCard {
    title: string
    specs: Array<SpecLine>
    /** Optional closing line at caption size; 【…】 runs render in the accent color. */
    note: string
}

const CARD_RADIUS = 12
const SIDE_CARD_WIDTH = 300

@memo
function SpecCardBody(card: SpecCard): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap / 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(card.title, { fontSize: theme.subtitleSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        RepeatByArray(card.specs, (line: SpecLine, index: int): int => index,
            (line: SpecLine, index: int): void => {
                Column({
                    contentGap: 1,
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    Text(`${line.label}:`, { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
                    Text(line.value, { fontSize: theme.captionSize, color: theme.textSecondary, fontFamily: theme.fontFamily })
                }
            })
        if (card.note != "") {
            HighlightedText(card.note, theme.captionSize, theme.textSecondary, HighlightedTextMode.Line)
        }
    }
}

// Two Container variants instead of ternaries in the style literal: a
// Fixed-width side card and a Stretched middle card. Style literals with
// conditional fields (`width: w > 0 ? w : 0`) do not survive the memo
// rewriting — the fill/border silently drop.
@memo
function SpecCardPanel(card: SpecCard, width: int, fill: Color, border: Color): void {
    const theme = currentSlideTheme()
    if (width > 0) {
        Container({
            width: width,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: fill,
            stroke: stroke(1, border),
            corners: RoundedCorners.dp(CARD_RADIUS),
            padding: indents(theme.gap),
        }) {
            SpecCardBody(card)
        }
    } else {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: fill,
            stroke: stroke(1, border),
            corners: RoundedCorners.dp(CARD_RADIUS),
            padding: indents(theme.gap),
        }) {
            SpecCardBody(card)
        }
    }
}

@memo
function TransformArrow(): void {
    const theme = currentSlideTheme()
    Text("→", { fontSize: theme.subtitleSize, color: theme.accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
}

/**
 * A before → tool → after slide: two spec cards flanking a larger highlighted
 * middle card, joined by accent arrows, with an optional muted `caption` under
 * the diagram — the migration/conversion pattern.
 */
@memo
export function TransformSlide(
    title: string,
    from: SpecCard,
    transform: SpecCard,
    to: SpecCard,
    subtitle: string = "",
    section: string = "",
    caption: string = "",
    transformFill: Color | undefined = undefined,
    transformBorder: Color | undefined = undefined,
): void {
    const theme = currentSlideTheme()
    // Resolve the optional colors in the body (a `Color | undefined` param read
    // inside a content lambda / style literal does not survive the memo
    // rewriting — the plain-Color shape below does, cf. DenseTable's fills).
    // Three cards side by side, and the middle one is the point of the slide:
    // without, with, after. All three used to be `surface`, so the diagram read
    // as three equal boxes and only the arrows said which was which. The tool
    // card is a *tonal container* — the same thing a filled surface does
    // everywhere else here — so it separates from the two that stay neutral.
    const toolFill: Color = transformFill ?? theme.primaryContainer
    const toolBorder: Color = transformBorder ?? theme.primaryDim
    const sideFill: Color = theme.surface
    const sideBorder: Color = theme.surfaceBorder
    DenseSlide(title, (): void => {
        Column({
            contentGap: theme.gap,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
            Row({
                contentGap: theme.gap,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Center,
            }) {
                SpecCardPanel(from, SIDE_CARD_WIDTH, sideFill, sideBorder)
                TransformArrow()
                SpecCardPanel(transform, 0, toolFill, toolBorder)
                TransformArrow()
                SpecCardPanel(to, SIDE_CARD_WIDTH, sideFill, sideBorder)
            }
            if (caption != "") {
                Text(caption, { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
            }
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched })
        }
    }, subtitle, section)
}
