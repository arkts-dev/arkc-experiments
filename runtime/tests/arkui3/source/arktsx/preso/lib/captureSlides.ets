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

/**
 * Shared headless capture loop for the deck exporters (PDF / PPTX / aesthetics
 * corpus). Each slide is navigated to its fully-revealed state, settled, then
 * rasterized — the caller decides the sink via [onSlide]. Mirrors the loop that
 * exportPptx/exportAesthetics both used to duplicate.
 */

import { ApplicationContext, ApplicationControl, FrameDataOptions } from "arktsx.ui"
import { DirectBuffer } from "arktsx.io"
import { FrameData } from "arktsx.graphics"
import { SlideMediaDeck } from "./slideMedia"
import { PresoDeck, PresoSlide } from "./deck"
import { SlideCursor } from "./presentation"
import { PresoPlayerState } from "./player"

/**
 * One captured slide: its PNG bytes plus its hierarchy dump (when available).
 *
 * Bytes, not the frame. `getFrameDataThen` hands out a pooled frame that is
 * recycled the moment its callback returns, and a Promise resolved inside that
 * callback does not resume until after it — so a sink that encoded the frame
 * afterwards was racing the pool and would intermittently fail the whole export
 * with "Frame data is not active (disposed or pooled)" (seen at slide 26 of 30).
 * Encoding here, inside the callback, is the only point at which the pixels are
 * guaranteed live.
 */
export class CapturedSlide {
    readonly png: DirectBuffer
    readonly semantics: string | undefined

    constructor(png: DirectBuffer, semantics: string | undefined) {
        this.png = png
        this.semantics = semantics
    }
}

/** Encodes one frame to PNG inside the capture callback; `scratch` is raw-RGBA sized and reused across slides. */
export function captureSlide(control: ApplicationControl, scratch: DirectBuffer, scale: float): Promise<CapturedSlide> {
    return new Promise<CapturedSlide>((resolve: (c: CapturedSlide) => void): void => {
        control.getFrameDataThen((frame: FrameData | undefined, semantics: string | undefined): void => {
            if (frame === undefined) {
                resolve(new CapturedSlide(new DirectBuffer(0), semantics))
                return
            }
            const size = frame.toPNGTo(scratch, scale)
            const png = new DirectBuffer(size)
            png.copyFrom(scratch, 0, 0, size)
            resolve(new CapturedSlide(png, semantics))
        }, { captureSemantics: true } as FrameDataOptions)
    })
}

/**
 * Renders one frame and discards it — used to burn the frame on a navigation
 * boundary, which needs the wakeup but not the pixels.
 */
function burnFrame(control: ApplicationControl): Promise<boolean> {
    return new Promise<boolean>((resolve: (rendered: boolean) => void): void => {
        control.getFrameDataThen((_frame: FrameData | undefined, _semantics: string | undefined): void => {
            resolve(true)
        }, { captureSemantics: false } as FrameDataOptions)
    })
}

/**
 * Walk the deck to its final revealed state, capturing each slide and handing
 * it to `onSlide`. `onSlide` returns a Promise so sinks that stream (e.g. the
 * PPTX writer) can await their I/O before the next navigation.
 */
export async function captureDeckSlides(
    deck: PresoDeck,
    settleMs: int,
    scale: float,
    playerState: PresoPlayerState,
    app: ApplicationContext,
    control: ApplicationControl,
    onSlide: (index: int, slide: PresoSlide, png: DirectBuffer, semantics: string | undefined) => Promise<void>,
): Promise<void> {
    const dispatcher = app.getDispatcher()
    // One raw-RGBA-sized scratch for the whole run: the PNG is copied out of it
    // and handed to the sink, so the next slide can reuse it immediately.
    const scratch = new DirectBuffer(deck.design.width * scale.toInt() * deck.design.height * scale.toInt() * 4)
    for (let index = 0; index < deck.slideCount; index++) {
        const slide = deck.slideAt(index)
        // Whatever this slide recorded earlier is stale until it has rendered
        // again: a panel composed in a state the slide has since left would
        // otherwise be exported onto a slide that no longer shows it.
        SlideMediaDeck.forget(index)
        playerState.navigate(new SlideCursor(index, slide.fragmentCount))
        await dispatcher.delay(settleMs)
        // A wakeup renders exactly one frame, and the animated slide host swaps
        // its page on a frame boundary: the first frame after a navigation can
        // still carry the *previous* slide's composition while the chrome
        // (footer, page number) is already the new one, so a single-frame capture
        // lands a slide that silently repeats its predecessor. Burn one frame on
        // that boundary, then capture the settled frame. The discarded frame
        // needs no semantics — walking the hierarchy is the expensive half.
        await burnFrame(control)
        const captured = await captureSlide(control, scratch, scale)
        const png = captured.png
        if (png.length() == 0) {
            png.close()
            scratch.close()
            throw new Error(`no frame data for slide ${index + 1} ("${slide.title}")`)
        }
        await onSlide(index, slide, png, captured.semantics)
        console.log(`[preso-export] slide ${index + 1}/${deck.slideCount} ("${slide.title}")`)
        // Defer the next navigation out of the capture callback.
        await dispatcher.delay(0)
    }
    scratch.close()
}
