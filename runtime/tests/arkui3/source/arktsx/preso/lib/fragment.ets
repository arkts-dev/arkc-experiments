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
import {
    contextLocalScope,
    contextLocalValue,
    MutableState,
    rememberMutableState,
    RepeatByArray,
    RunEffect,
} from "arkui.incremental.runtime"
import {
    Alignment,
    AnimatedVisibility,
    Column,
    Container,
    RoundedCorners,
    Row,
    SizePolicy,
    Text,
    TransformRotateOptions,
    TransformScaleOptions,
    VerticalAlignment,
} from "arktsx.ui"
import { SlideCursor } from "./presentation"
import { currentSlideTheme } from "./theme"

const PRESO_CURSOR_NAME = "arktsx.preso.cursor"
const PRESO_SLIDE_INDEX_NAME = "arktsx.preso.slideIndex"

// Single-token alias: the memo plugin's call rewriting mangles nested
// generics in contextLocalValue<MutableState<...>> calls.
export type PresoCursorState = MutableState<SlideCursor>

/** Provides the player cursor to slide content (used by [Reveal]). */
@memo
export function ProvidePresoCursor(
    cursor: PresoCursorState,
    @memo content: () => void,
): void {
    contextLocalScope(PRESO_CURSOR_NAME, cursor, content)
}

/** Requires the player cursor — throws when no [DeckPlayer] scope provides it. */
@memo
export function requirePresoCursor(): PresoCursorState {
    // contextLocalValue is a memo intrinsic: it throws from the runtime when
    // no DeckPlayer scope provides the cursor — slide code always runs in one.
    return contextLocalValue<PresoCursorState>(PRESO_CURSOR_NAME)
}

/** Provides the rendered slide's index to its content (used by [Reveal]). */
@memo
export function ProvidePresoSlideIndex(
    index: int,
    @memo content: () => void,
): void {
    contextLocalScope(PRESO_SLIDE_INDEX_NAME, index, content)
}

/** Requires the rendered slide's index — throws when no [ProvidePresoSlideIndex] scope provides it. */
@memo
export function requirePresoSlideIndex(): int {
    return contextLocalValue<int>(PRESO_SLIDE_INDEX_NAME)
}

/**
 * A boolean that falls back to false as soon as its slide stops being the one on
 * screen — for slide-local state that can take the screen, such as a clip or a
 * figure opened to fill it.
 *
 * The slide host renders every slide and keeps it: a `rememberMutableState` in
 * slide code lives for the whole deck, not for one visit. So a clip left in full
 * screen is still full screen when the presenter comes back to that slide, and
 * the slide appears to *start* that way. Resetting on exit means a slide always
 * arrives in its laid-out form, and the full-screen view stays something the
 * presenter asked for on this visit.
 */
@memo
export function rememberSlideExitState(): MutableState<boolean> {
    const value = rememberMutableState<boolean>(false)
    const slideIndex = requirePresoSlideIndex()
    const cursor = requirePresoCursor()
    RunEffect(cursor.value.slideIndex, (current: int): void => {
        if (current != slideIndex && value.value) {
            value.value = false
        }
    })
    return value
}

const PRESO_VIDEO_AUTOPLAY_NAME = "arktsx.preso.videoAutoplay"

/**
 * Provides whether slide content may take the screen for its demo recordings.
 *
 * The player provides `true`. An exporter provides `false`: an export captures
 * a slide's *layout*, and a recording that took the screen would replace every
 * video slide's picture with its own footage.
 */
@memo
export function ProvidePresoVideoAutoplay(
    enabled: boolean,
    @memo content: () => void,
): void {
    contextLocalScope(PRESO_VIDEO_AUTOPLAY_NAME, enabled, content)
}

/** Whether demo recordings play full screen — false inside an export. */
@memo
export function requirePresoVideoAutoplay(): boolean {
    return contextLocalValue<boolean>(PRESO_VIDEO_AUTOPLAY_NAME)
}

/** Direction content travels FROM when a reveal animates in. */
export enum RevealDirection {
    /** Rises from below (the default). */
    Up = 0,
    /** Drops from above. */
    Down = 1,
    /** Slides in from the left edge. */
    Left = 2,
    /** Slides in from the right edge. */
    Right = 3,
    /** Fades in place (no motion). */
    Fade = 4,
    /** Appears instantly (no animation). */
    None = 5,
    /** Grows in from a slightly smaller scale. */
    Zoom = 6,
    /** Rotates a few degrees into place. */
    Spin = 7,
}

// A literal inside a ternary branch has no contextual type, so the reveal
// enter/leave variants carry theirs explicitly.
const ZOOM_ENTER_SCALE: TransformScaleOptions = { x: 0.85f, y: 0.85f }
const IDENTITY_SCALE: TransformScaleOptions = { x: 1.0f, y: 1.0f }
const SPIN_ENTER_ROTATION: TransformRotateOptions = { angle: -6.0f }
const IDENTITY_ROTATION: TransformRotateOptions = { angle: 0.0f }

function revealAlignment(direction: RevealDirection): Alignment {
    switch (direction) {
        case RevealDirection.Down:
            return Alignment.CenterTop
        case RevealDirection.Left:
            return Alignment.StartCenter
        case RevealDirection.Right:
            return Alignment.EndCenter
        default:
            return Alignment.CenterBottom
    }
}

/** Reveals content at a fragment step, animating in from `direction`; only the current slide animates (leaving fades the reveal out in place). */
@memo
export function RevealFrom(at: int, direction: RevealDirection, @memo content: () => void): void {
    const cursor = requirePresoCursor()
    const slideIndex = requirePresoSlideIndex()
    if (direction == RevealDirection.None) {
        AnimatedVisibility(cursor.value.fragment >= at, {
            duration: 0,
        }, content)
        return
    }
    // The slide read stays inline in the literal: a captured local here
    // freezes at its first value (the literal's memoized compute only re-runs
    // on tracked state reads). Leaving the slide fades the reveal out in place
    // rather than snapping, so the page transition stays a single clean motion.
    if (direction == RevealDirection.Fade) {
        AnimatedVisibility(cursor.value.fragment >= at, {
            duration: 600,
            fadeTo: 0,
        }, content)
        return
    }
    if (direction == RevealDirection.Zoom) {
        AnimatedVisibility(cursor.value.fragment >= at, {
            duration: 600,
            fadeTo: 0,
            // Leaving slides shrink-free so the page transition stays one motion;
            // the entering slide grows in from 0.85.
            scale: cursor.value.slideIndex == slideIndex ? ZOOM_ENTER_SCALE : IDENTITY_SCALE,
        }, content)
        return
    }
    if (direction == RevealDirection.Spin) {
        AnimatedVisibility(cursor.value.fragment >= at, {
            duration: 600,
            fadeTo: 0,
            rotate: cursor.value.slideIndex == slideIndex ? SPIN_ENTER_ROTATION : IDENTITY_ROTATION,
        }, content)
        return
    }
    AnimatedVisibility(cursor.value.fragment >= at, {
        duration: 250,
        fadeTo: 0,
        slide: cursor.value.slideIndex == slideIndex ? revealAlignment(direction) : Alignment.Center,
    }, content)
}

/** Reveals content at a fragment step, rising from below. */
@memo
export function Reveal(at: int, @memo content: () => void): void {
    RevealFrom(at, RevealDirection.Up, content)
}

/** Staggered bullet list: each item reveals on successive advances, offset by `startAt`. */
@memo
export function Bullets(items: Array<string>, startAt: int = 1): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        RepeatByArray(items, (item: string, index: int): int => index,
            (item: string, index: int): void => {
                RevealFrom(startAt + index, RevealDirection.Left) {
                    Row({
                        contentGap: 20,
                        verticalAlignment: VerticalAlignment.Center,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        Container({
                            width: 12,
                            height: 12,
                            backgroundColor: theme.accent,
                            corners: RoundedCorners.Circle,
                        })
                        Text(item, {
                            fontSize: theme.bodySize,
                            color: theme.textPrimary,
                            fontFamily: theme.fontFamily,
                        })
                    }
                }
            })
    }
}
