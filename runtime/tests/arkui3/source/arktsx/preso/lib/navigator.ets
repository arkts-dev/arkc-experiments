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
import { MutableState, RepeatByArray, RunEffect } from "arkui.incremental.runtime"
import { PointerEvent } from "arktsx.graphics"
import {
    Color,
    Column,
    Container,
    indents,
    Orientation,
    rememberScrollAdapter,
    RoundedCorners,
    Row,
    Scrollable,
    ScrollBar,
    SizePolicy,
    stroke,
    Text,
    TextOverflow,
    VerticalAlignment,
    withOrientation,
} from "arktsx.ui"
import { PresoDeck, PresoSlide } from "./deck"
import { currentSlideTheme, SlideTheme } from "./theme"

// Rail width and mini-slide thumbnail size, both in screen space — the
// navigator lives outside the design space so its text stays legible.
// Exported so RunPresentation can widen the window to fit it beside the slide.
export const NAVIGATOR_WIDTH: int = 300
// Vertical pitch of one rail entry: thumbnail + top/bottom padding.
/** Vertical pitch of one rail entry: the title line plus its top/bottom padding. */
const NAV_ENTRY_HEIGHT: int = 38
/** Trailing inset that keeps an entry's fill clear of the overlaid scroll bar. */
const SCROLLBAR_INSET: int = 20

/** One entry: left-aligned "N. title" plus a mini-slide placeholder on the right. */
@memo
function NavigatorEntry(deck: PresoDeck, settledIndex: MutableState<int>, slide: PresoSlide, index: int, jumpToSlide: (index: int) => void): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        onClick: (event: PointerEvent): void => {
            // consume() stops the click from bubbling to the player's
            // tap-to-advance handler — a jump must not also advance a fragment.
            event.consume()
            jumpToSlide(index)
        },
    }) {
        // The highlight follows settledIndex — a plain MutableState updated once
        // when a transition finishes — so the rail is untouched mid-transition.
        NavigatorEntryCell(deck, slide, index, settledIndex.value == index, theme)
    }
}

@memo
function NavigatorEntryCell(deck: PresoDeck, slide: PresoSlide, index: int, current: boolean, theme: SlideTheme): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: current ? theme.accent : Color.Transparent,
        corners: RoundedCorners.dp(6),
        padding: indents(10, 8, 10, 8),
    }) {
        // The title owns the whole rail width. It used to share the row with a
        // thumbnail, but per-slide previews need offscreen rendering that is
        // not wired up — every entry drew the same placeholder, so it carried
        // no information and cost the title more than half its width.
        Text(`${(index + 1).toString()}. ${slide.title}`, {
            fontSize: 15,
            color: current ? theme.onAccent : theme.textSecondary,
            widthPolicy: SizePolicy.Stretched,
            // Long titles still ellipsize rather than crop a pixel into the
            // rail (a text-cropped-x LAYOUT_ERROR).
            textOverflow: TextOverflow.Ellipsis,
        })
    }
}


/** The scrollable slide list with a visible scrollbar — enough entries overflow the rail. */
@memo
function SlideList(deck: PresoDeck, settledIndex: MutableState<int>, jumpToSlide: (index: int) => void): void {
    const adapter = rememberScrollAdapter()
    // Keep the settled slide visible, centered when possible: the rail scrolls so
    // the current entry lands mid-viewport rather than pinned to the top edge.
    RunEffect(settledIndex.value, (current: int): void => {
        const centered = current.toDouble() * NAV_ENTRY_HEIGHT.toDouble() - (adapter.viewSize.toDouble() - NAV_ENTRY_HEIGHT.toDouble()) / 2.0
        adapter.scrollTo(Math.max(0.0, centered).toFloat(), 200)
    })
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Scrollable(adapter, withOrientation(Orientation.Vertical, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            // Extra room on the trailing edge: the scroll bar is drawn over the
            // list, not beside it, so a symmetric inset lets the current
            // entry's accent fill run underneath the bar.
            padding: indents(10, 10, SCROLLBAR_INSET, 10),
        })) {
            RepeatByArray(deck.slides, (slide: PresoSlide, index: int): int => index,
                (slide: PresoSlide, index: int): void => {
                    NavigatorEntry(deck, settledIndex, slide, index, jumpToSlide)
                })
        }
        ScrollBar(adapter, Orientation.Vertical)
    }
}

/** A click-to-jump slide rail docked while windowed; collapses in fullscreen. `jumpToSlide` is the player's navigate path, `settledIndex` keeps it static mid-transition. */
@memo
export function SlideNavigator(
    deck: PresoDeck,
    settledIndex: MutableState<int>,
    fullscreen: MutableState<boolean>,
    jumpToSlide: (index: int) => void,
): void {
    const theme = currentSlideTheme()
    // Wrapped width so the rail collapses to nothing when fullscreen: the
    // `fullscreen.value` read sits inside the content lambda (reactive), while
    // the fixed-width rail itself is rendered only on the windowed branch.
    Container({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Stretched,
    }) {
        if (!fullscreen.value) {
            Row({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Container({
                    // NAVIGATOR_WIDTH includes the 1px separator so the slide
                    // keeps its exact design width.
                    width: NAVIGATOR_WIDTH - 1,
                    heightPolicy: SizePolicy.Stretched,
                    backgroundColor: theme.surface,
                }) {
                    SlideList(deck, settledIndex, jumpToSlide)
                }
                // Vertical hairline separating the rail from the slide.
                Container({
                    width: 1,
                    heightPolicy: SizePolicy.Stretched,
                    backgroundColor: theme.surfaceBorder,
                })
            }
        }
    }
}
