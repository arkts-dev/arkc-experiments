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
import { rememberMutableState, RunEffect } from "arkui.incremental.runtime"
import {
    Alignment,
    Color,
    Container,
    indents,
    RoundedCorners,
    SizePolicy,
    Text,
    TextAlignment,
    VerticalAlignment,
} from "arktsx.ui"
import { PresoDeck } from "./deck"
import { PresoCursorState } from "./fragment"
import { narrationTextFor, NarrationSource } from "./narration"
import { currentSlideTheme } from "./theme"

/**
 * How much closer to the bottom edge the caption sits in fullscreen. The slide
 * is scaled up to fill the display there, so the same proportional inset reads
 * as a larger gap under a larger picture.
 */
const FULLSCREEN_DROP: int = 10

/**
 * A deck can be narrated in one language and read in another — a talk given in
 * English to an audience that wants the Chinese original, or the reverse. The
 * caption is what makes that work: the narration is synthesized from the
 * *spoken* language's notes while the caption prints the *read* language's.
 */
@memo
export function SlideSubtitle(deck: PresoDeck, cursor: PresoCursorState, language: string,
    fullscreen: boolean = false): void {
    const theme = currentSlideTheme()
    // The caption is driven through state rather than read straight off the
    // cursor: `RunEffect` is what subscribes this component to the slide index,
    // and without it the caption composes once — leaving the first slide's line
    // burnt into every frame of the export.
    const text = rememberMutableState<string>("")
    RunEffect(cursor.value.slideIndex, (index: int): void => {
        text.value = subtitleTextFor(deck, index, language)
    })
    if (text.value == "") return
    // Captions are burned into the frame, not laid on a subtitle track: the deck
    // already carries a CJK face, so the words render here without depending on
    // the muxer's font configuration, and the result survives any player.
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        zOrder: 900,
        alignment: Alignment.CenterBottom,
        // A gutter of clearance. The inset is a fraction of the design space,
        // so the band holds the same position relative to the slide at any
        // window size — fullscreen scales it with the slide rather than moving
        // it.
        padding: indents(theme.gutter, 0, theme.gutter,
            Math.max(theme.gutter - (fullscreen ? FULLSCREEN_DROP : 0), 0)),
    }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            // Light enough to read the slide through: a caption sits over the
            // content, and a heavy band turns the bottom of every slide into a
            // black stripe.
            backgroundColor: Color.rgb(0, 0, 0).withAlpha(96),
            corners: RoundedCorners.dp(6),
            padding: indents(theme.gap, theme.gap / 2),
            // A hugging child places itself by its OWN alignment, not the
            // parent's — the outer container's CenterBottom is what the band
            // would use if it stretched, and it does not.
            verticalAlignment: VerticalAlignment.Bottom,
        }) {
            Text(text.value, {
                fontSize: theme.bodySize,
                color: Color.White,
                fontFamily: theme.fontFamily,
                widthPolicy: SizePolicy.Stretched,
                textAlign: TextAlignment.Center,
            })
        }
    }
}

/**
 * The caption for one slide: the notes in `language`, falling back to the
 * deck's default notes exactly as the narration does — so a deck that localizes
 * only its spoken language still captions in its written one.
 */
export function subtitleTextFor(deck: PresoDeck, slideIndex: int, language: string): string {
    if (language === "" || slideIndex < 0 || slideIndex >= deck.slideCount) return ""
    return narrationTextFor(deck.slideAt(slideIndex), NarrationSource.Notes, language)
}
