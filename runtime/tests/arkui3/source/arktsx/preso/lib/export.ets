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
import {
    ApplicationContext,
    ApplicationControl,
    ApplicationOptions,
    FrameDataOptions,
    LocalizedStrings,
    RunApplication,
    Theme,
} from "arktsx.ui"
import { FrameData, PdfDocument } from "arktsx.graphics"
import { DirectBuffer, writeBinarySync } from "arktsx.io"
import { PresoDeck } from "./deck"
import { SlideCursor } from "./presentation"
import { DeckPlayer, presoSwipeOptions, PresoPlayerState } from "./player"
import { SlideTransitionKind } from "./transition"

/**
 * Options for [exportDeckToPdf].
 */
export interface ExportPdfOptions {
    /**
     * Delay in ms before capture (default 900). It has to outlast the 600ms
     * Reveal animation, and then some: a slide's images decode off the app
     * thread, and a frame captured before they land draws their boxes empty —
     * the team portraits were missing from every exported page at the old
     * 700ms default and appeared at 800.
     */
    // @SuppressWarnings("optional-interface-property")
    settleMs?: int
    /** Theme to render the deck with (defaults to the deck's [DEFAULT_SLIDE_THEME]). */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
    /** Localized strings for the deck; slide `tr()` calls resolve against it. */
    // @SuppressWarnings("optional-interface-property")
    strings?: LocalizedStrings
}

/** Headless deck with hard-cut transitions and no footer so each frame is pure slide content. */
@memo
function ExportApplication(appContext: ApplicationContext, deck: PresoDeck, state: PresoPlayerState, theme: Theme | undefined, strings: LocalizedStrings | undefined): void {
    DeckPlayer({
        deck: deck,
        transition: SlideTransitionKind.None,
        transitionDurationMs: 0,
        state: state,
        tapToAdvance: false,
        showSlideNumber: false,
        showNavigator: false,
        theme: theme,
        strings: strings,
    })
}

/** Exports the deck to a multi-page vector PDF (one fully-revealed slide per page) and writes it to `path`. */
export function exportDeckToPdf(deck: PresoDeck, path: string, options?: ExportPdfOptions): void {
    const resolved: ExportPdfOptions = options ?? {}
    let playerState: PresoPlayerState | undefined = undefined
    const applicationOptions: ApplicationOptions = {
        appTitle: deck.title,
        frameWidth: deck.design.width,
        frameHeight: deck.design.height,
        headless: true,
        onInitApp: (app: ApplicationContext, control: ApplicationControl): void => {
            playerState = new PresoPlayerState(
                false,
                deck.slideCount,
                presoSwipeOptions(SlideTransitionKind.None, 0))
            const pdf = PdfDocument.make(deck.title)
            if (pdf === undefined) {
                throw new Error("PdfDocument.make failed — Skia PDF backend unavailable")
            }
            const dispatcher = app.getDispatcher()
            // Defer until the app loop is rendering, so the first capture has a
            // settled frame to draw from.
            dispatcher.setTimeout(() => {
                exportLoop(deck, path, resolved, playerState!, pdf, app, control, 0)
            }, 100)
        },
        onDeinitApp: (): void => {
            // Hard-exit: a headless export has no window keeping the process
            // alive, but parked dispatcher workers would otherwise linger
            // after the app loop unwinds.
            new StdProcess.ProcessManager().exit(0)
        },
    }
    RunApplication((appContext: ApplicationContext): void => {
        ExportApplication(appContext, deck, playerState!, resolved.theme, resolved.strings)
    }, applicationOptions)
}

/** Captures each slide via `getFrameDataThen` and replays it synchronously — the pooled frame is recycled after the callback, so a later hop would race "not active". */
function exportLoop(
    deck: PresoDeck,
    path: string,
    options: ExportPdfOptions,
    playerState: PresoPlayerState,
    pdf: PdfDocument,
    app: ApplicationContext,
    control: ApplicationControl,
    index: int,
): void {
    if (index >= deck.slideCount) {
        finishExport(path, pdf, control)
        return
    }
    const slide = deck.slideAt(index)
    // One page = the slide's final state (every fragment revealed).
    playerState.navigate(new SlideCursor(index, slide.fragmentCount))
    const settleMs = options.settleMs ?? 900
    const dispatcher = app.getDispatcher()
    dispatcher.setTimeout(() => {
        // Burn one frame on the navigation boundary, then capture the settled
        // one — the same two-capture discipline the shared slide loop uses. A
        // slide's images decode off the app thread, and a capture taken too
        // soon after the navigate composes their boxes empty. Delay alone does
        // not fix it: the team portraits appeared at 800ms in one run and were
        // gone again at 900ms in the next, because the race is against the
        // decode, not against a budget. Waking the loop an extra time and
        // capturing the frame after it is what makes the texture arrive.
        control.getFrameDataThen((discarded: FrameData | undefined): void => {
        control.getFrameDataThen((frame: FrameData | undefined): void => {
            if (frame === undefined) {
                console.error(`[preso-export] no frame data for slide ${index + 1} ("${slide.title}")`)
                dispatcher.setTimeout(() => { finishExport(path, pdf, control) }, 0)
                return
            }
            // Replay inside the callback: the frame is still valid here.
            try {
                const canvas = pdf.beginPage(deck.design.width.toFloat(), deck.design.height.toFloat())
                frame.playback(canvas)
                pdf.endPage()
            } catch (e) {
                const message = e.message
                console.error(`[preso-export] render failed on slide ${index + 1}: ${message}`)
                pdf.close()
                control.requestExit()
                return
            }
            console.log(`[preso-export] slide ${index + 1}/${deck.slideCount} ("${slide.title}")`)
            // Defer the next navigation out of the draw callback.
            dispatcher.setTimeout(() => {
                exportLoop(deck, path, options, playerState, pdf, app, control, index + 1)
            }, 0)
        })
        }, { captureSemantics: false } as FrameDataOptions)
    }, settleMs)
}

/**
 * Flushes the PDF, writes the bytes to `path`, and requests app exit.
 */
function finishExport(path: string, pdf: PdfDocument, control: ApplicationControl): void {
    const data = pdf.finish()
    const size = data.size
    // Non-owning view over the PDF bytes — writeBinarySync loops the partial
    // writes; the view and data stay alive until the write completes.
    const view = new DirectBuffer(data.writableData(), size)
    try {
        writeBinarySync(path, view, size)
        console.log(`[preso-export] wrote ${size} bytes to ${path}`)
    } catch (e) {
        const message = e.message
        console.error(`[preso-export] ${message}`)
    }
    view.close()
    data.close()
    pdf.close()
    control.requestExit()
}
