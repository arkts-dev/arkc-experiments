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
import { Easing, memoize, rememberAnimatedState, RepeatByArray, timeAnimation } from "arkui.incremental.runtime"
import {
    Color,
    Column,
    Container,
    HorizontalAlignment,
    indents,
    lerpRGB,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    TextAlignment,
    ZStack,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { currentSlideTheme, SlideTheme } from "./theme"

/** One line of the generated panel: a label and the figure it resolves to. */
export class RevealLine {
    readonly label: string
    readonly value: string

    constructor(label: string, value: string) {
        this.label = label
        this.value = value
    }
}

/** Per-line timings, in milliseconds. */
export interface GenerativeRevealOptions {
    /** How long one line takes to resolve from placeholder to real. */
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    /** Delay between consecutive lines — the top-down stagger. */
    // @SuppressWarnings("optional-interface-property")
    stagger?: int
    /** How long the finished panel is held before it starts over. */
    // @SuppressWarnings("optional-interface-property")
    holdMs?: int
}

const DEFAULT_DURATION: int = 520
const DEFAULT_STAGGER: int = 260
const DEFAULT_HOLD: int = 1600
/** Height of a resolved line and of the placeholder bar that stands in for it. */
const LINE_HEIGHT: int = 30

/**
 * A generated panel resolving from placeholder to real.
 *
 * This is the deck's "placeholder-first" principle made visible: every line
 * starts as a grey bar — the shape of the content, with none of it — and
 * resolves top-down into its real text, one line after the next, then holds and
 * starts over. It is the same idea the diagram reveal animates for a tree, at
 * the scale of a single screen.
 *
 * Nothing here is a fade *of the whole panel*: the placeholder bar and the real
 * text occupy the same box and cross over, so a line reads as coming into
 * focus rather than as one panel replacing another. Time never enters the
 * layout — the clock only produces the per-line progress the colours are
 * interpolated from, so any frame is reproducible, and the clock returns a
 * constant once the cycle is over (the value is modulo the cycle length, so it
 * never runs away).
 */
@memo
export function GenerativeReveal(title: string, lines: Array<RevealLine>, options?: GenerativeRevealOptions): void {
    const theme = currentSlideTheme()
    const duration = options?.duration ?? DEFAULT_DURATION
    const stagger = options?.stagger ?? DEFAULT_STAGGER
    const hold = options?.holdMs ?? DEFAULT_HOLD
    // Title resolves first, then each line, then the panel is held.
    const cycle = duration + stagger * (lines.length + 1) + hold
    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const t = elapsed.toDouble()
        return t - Math.floor(t / cycle.toDouble()) * cycle.toDouble()
    }), true)
    const elapsed = clock.value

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
            // The head line: where a generated panel puts its title.
            RevealText(title, theme.subtitleSize, theme.textPrimary, FontStyle.BOLD,
                progressAt(elapsed, 0, duration, stagger), theme)
            RepeatByArray(lines, (line: RevealLine, index: int): int => index,
                (line: RevealLine, index: int): void => {
                    RevealRow(line, theme, progressAt(elapsed, index + 1, duration, stagger))
                })
        }
    }
}

/** One row: label on the left, figure on the right, both resolving together. */
@memo
function RevealRow(line: RevealLine, theme: SlideTheme, progress: float): void {
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        // The placeholder: the row's shape, none of its content. It resolves by
        // dissolving into the card's own surface, so the bar leaves nothing
        // behind when the text arrives.
        Container({
            widthPolicy: SizePolicy.Stretched,
            height: LINE_HEIGHT,
            backgroundColor: lerpRGB(1.0f - progress, theme.surfaceBorder, theme.surface),
            corners: RoundedCorners.dp(4),
        })
        Container({
            widthPolicy: SizePolicy.Stretched,
            height: LINE_HEIGHT,
        }) {
            Row({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Text(line.label, {
                    fontSize: theme.captionSize,
                    color: theme.textSecondary.withAlpha(alphaOf(progress)),
                    fontFamily: theme.fontFamily,
                    widthPolicy: SizePolicy.Stretched,
                })
                Text(line.value, {
                    fontSize: theme.captionSize,
                    color: theme.accent.withAlpha(alphaOf(progress)),
                    fontFamily: theme.fontFamily,
                    fontStyle: FontStyle.BOLD,
                    textAlign: TextAlignment.End,
                })
            }
        }
    }
}

/** A heading that resolves the same way, on a taller bar. */
@memo
function RevealText(text: string, size: int, color: Color, style: FontStyle, progress: float, theme: SlideTheme): void {
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Container({
            width: 220,
            height: size + 10,
            backgroundColor: lerpRGB(1.0f - progress, theme.surfaceBorder, theme.surface),
            corners: RoundedCorners.dp(4),
        })
        Container({
            widthPolicy: SizePolicy.Stretched,
            height: size + 10,
        }) {
            Text(text, {
                fontSize: size,
                color: color.withAlpha(alphaOf(progress)),
                fontFamily: theme.fontFamily,
                fontStyle: style,
                widthPolicy: SizePolicy.Stretched,
            })
        }
    }
}

/**
 * One element's progress, 0..1 — its own start offset into the stagger, eased.
 * Pure: the same `elapsedMs` always yields the same value.
 */
export function progressAt(elapsedMs: double, index: int, duration: int, stagger: int): float {
    const start = (index * stagger).toDouble()
    const span = Math.max(duration, 1).toDouble()
    const raw = (elapsedMs - start) / span
    if (raw <= 0.0) return 0.0f
    if (raw >= 1.0) return 1.0f
    return Easing.EaseOut(raw.toFloat()).toFloat()
}

/** Alpha for a colour taking `progress` of the way in — 0 leaves it invisible. */
function alphaOf(progress: float): int {
    if (progress <= 0.0f) return 0
    if (progress >= 1.0f) return 255
    return Math.round(progress.toDouble() * 255.0).toInt()
}
