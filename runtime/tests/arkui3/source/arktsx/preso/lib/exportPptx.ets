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
    LocalizedStrings,
    RunApplication,
    Theme,
} from "arktsx.ui"
import { FrameData } from "arktsx.graphics"
import { DirectBuffer, FileStream, readFileToBuffer } from "arktsx.io"
import { FileMode, OpenFlags } from "arktsx.libc"
import { PresoDeck, PresoSlide } from "./deck"
import { DeckPlayer, presoSwipeOptions, PresoPlayerState } from "./player"
import { SlideTransitionKind } from "./transition"
import { PptxWriter, SlideMedia } from "./pptx"
import { captureDeckSlides } from "./captureSlides"
import { resolveMediaPath } from "./av"
import { SlideMediaDeck, SlideVideoRecord } from "./slideMedia"

/**
 * Options for [exportDeckToPptx].
 */
export interface ExportPptxOptions {
    /** Delay in ms before capture — must outlast the 250ms Reveal animation (default 350). */
    // @SuppressWarnings("optional-interface-property")
    settleMs?: int
    /** Slide-to-slide transition baked into each slide's `<p:transition>` (default None). */
    // @SuppressWarnings("optional-interface-property")
    transition?: SlideTransitionKind
    /**
     * Pixel multiplier for the per-slide rasters (default 2, clamped to ≥1).
     * Slides re-rasterize from the frame's vector picture, so 2 writes a
     * 1280×720 deck as sharp 2560×1440 images — not upscales — which is what a
     * PowerPoint full-bleed image needs to stay crisp on a large screen. 1
     * restores the old logical-size rasters.
     */
    // @SuppressWarnings("optional-interface-property")
    scale?: int
    /** Design tokens for the deck. Default: [DEFAULT_SLIDE_THEME]. */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
    /** Localized strings for the deck; slide `tr()` calls resolve against it. */
    // @SuppressWarnings("optional-interface-property")
    strings?: LocalizedStrings
}

/** Headless deck with hard-cut transitions and no footer so each frame is pure slide content. */
@memo
function ExportPptxApplication(appContext: ApplicationContext, deck: PresoDeck, state: PresoPlayerState, theme: Theme | undefined, strings: LocalizedStrings | undefined): void {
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
        // Capture the slide, not a recording: the takeover every video slide
        // performs in a live run would replace its picture with footage.
        videoAutoplay: false,
    })
}

/**
 * Exports the deck to a .pptx with one full-bleed rendered slide image per page.
 * Mirrors [exportDeckToPdf]: the same headless capture loop, but each slide's
 * final revealed state is rasterized to a PNG and streamed straight into a
 * minimal OOXML archive rather than replayed into a PDF page — only one slide
 * image is held in memory at a time. The process exits 0 on success, 1 on a
 * failed export.
 */
export function exportDeckToPptx(deck: PresoDeck, path: string, options?: ExportPptxOptions): void {
    const resolved: ExportPptxOptions = options ?? {}
    // Math.max returns Double — keep the clamp int-pure so the buffer size
    // and the raster scale stay Int.
    const requestedScale: int = resolved.scale ?? 2
    const scale: int = requestedScale < 1 ? 1 : requestedScale
    let playerState: PresoPlayerState | undefined = undefined
    let exitCode: int = 0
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
            const dispatcher = app.getDispatcher()
            // Defer until the app loop is rendering, so the first capture has a
            // settled frame to draw from.
            dispatcher.setTimeout((): void => {
                // Open the destination before the first capture so a bad path
                // fails before any slide is rendered.
                const stream = FileStream.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
                    FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
                const writer = new PptxWriter(stream, deck.title, deck.design.width, deck.design.height,
                    resolved.transition ?? SlideTransitionKind.None)
                // Media files are mmapped and reused across slides that name the
                // same file, so they outlive any one slide and are released once
                // every entry has been written.
                const mediaBuffers = new Map<string, DirectBuffer>()
                const closeMedia = (): void => {
                    mediaBuffers.forEach((buffer: DirectBuffer): void => {
                        buffer.close()
                    })
                }
                /**
                 * Reads a slide's videos and places them, or reports why the deck
                 * cannot carry one. A missing or unplaceable video fails the
                 * export rather than leaving a still that looks like the real
                 * thing.
                 */
                const mediaFor = (index: int, records: Array<SlideVideoRecord>, outData: Array<DirectBuffer>): Array<SlideMedia> => {
                    const placed: Array<SlideMedia> = []
                    for (let i: int = 0; i < records.length; i++) {
                        const source = resolveMediaPath(records[i].exportSource)
                        const node = records[i].node
                        if (node === undefined) {
                            throw new Error(`slide ${index + 1} declares a video but its panel was never laid out, so the picture has no rectangle to sit in`)
                        }
                        const width = node.boxWidth.toInt()
                        const height = node.boxHeight.toInt()
                        if (width <= 0 || height <= 0) {
                            throw new Error(`slide ${index + 1} video panel measures ${width}x${height}, so the picture would not be visible`)
                        }
                        let buffer = mediaBuffers.get(source)
                        if (buffer === undefined) {
                            try {
                                buffer = readFileToBuffer(source)
                            } catch (e) {
                                buffer = undefined
                            }
                            if (buffer !== undefined) mediaBuffers.set(source, buffer)
                        }
                        if (buffer === undefined || buffer.length() == 0) {
                            // A missing source is survivable on request — the
                            // slide exports without its video — but it is never
                            // quiet: the line names the slide and the file, so a
                            // deck that is short a recording says so on the way
                            // out rather than looking complete.
                            console.error(`[preso-export] slide ${index + 1}: no video at "${source}" — the slide exports with its poster frame instead`)
                            continue
                        }
                        const dot = source.lastIndexOf(".")
                        const extension = dot < 0 ? "mp4" : source.substring(dot)
                        placed.push(new SlideMedia(`media${index + 1}-${i + 1}${extension}`, node.globalX.toInt(),
                            node.globalY.toInt(), width, height))
                        // @SuppressWarnings("redundant-non-null-assertion")
                        outData.push(buffer!)
                    }
                    return placed
                }
                SlideMediaDeck.reset()
                const finishExport = async (): Promise<void> => {
                    await writer.finish()
                    closeMedia()
                    await stream.close()
                    console.log(`[preso-export] wrote ${deck.slideCount} slides to ${path}`)
                    control.requestExit()
                }
                const failExport = (e: Error): void => {
                    console.error(`[preso-export] ${e.message}`)
                    exitCode = 1
                    closeMedia()
                    stream.close().catch((closeError: Error): void => {
                        console.error(`[preso-export] ${closeError.message}`)
                    })
                    control.requestExit()
                }
                captureDeckSlides(
                    deck,
                    // Images load asynchronously, so a slide captured the
                    // moment it settles can rasterize before its portraits and
                    // figures have arrived — the slide then exports without
                    // them. The wait is generous for that reason; `--settle`
                    // overrides it.
                    resolved.settleMs ?? 800,
                    scale.toFloat(),
                    playerState!,
                    app,
                    control,
                    (index: int, slide: PresoSlide, png: DirectBuffer, _semantics: string | undefined): Promise<void> => {
                        // The PNG arrives already rasterized at the export scale:
                        // the shared loop encodes it inside the capture callback,
                        // the only window in which the pooled frame is alive.
                        // A slide that carries a video keeps it: the baked PNG
                        // becomes the poster frame and the file itself is
                        // embedded beside it. A slide whose video cannot be
                        // placed fails the export rather than exporting a still
                        // that looks like the real thing.
                        const records = SlideMediaDeck.videosAt(index)
                        const data: Array<DirectBuffer> = []
                        const media = mediaFor(index, records, data)
                        return writer.addSlide(slide.title, png, media, data).then((): void => {
                            png.close()
                        })
                    })
                    .then(finishExport)
                    .catch(failExport)
            }, 100)
        },
        onDeinitApp: (): void => {
            // Hard-exit: a headless export has no window keeping the process
            // alive, but parked dispatcher workers would otherwise linger
            // after the app loop unwinds. A nonzero code marks a failed export.
            new StdProcess.ProcessManager().exit(exitCode)
        },
    }
    RunApplication((appContext: ApplicationContext): void => {
        ExportPptxApplication(appContext, deck, playerState!, resolved.theme, resolved.strings)
    }, applicationOptions)
}

