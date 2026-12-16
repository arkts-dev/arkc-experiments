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
 * Aesthetics corpus export: rasterize every slide of a deck to `slide-NN.png`
 * plus its hierarchy-dump `slide-NN.json`, so the aesthetics convergence runner
 * (arktsx.aesthetics) can consume a full presentation as a set of real cases.
 * Shares the headless capture loop with the other exporters (captureSlides.ets).
 */

import { memo } from "arkui.incremental.runtime.annotations"
import {
    ApplicationContext,
    ApplicationControl,
    ApplicationOptions,
    RunApplication,
    Theme,
} from "arktsx.ui"
import { DirectBuffer, ensureDirSync, writeBinarySync, writeFileSync } from "arktsx.io"
import { PresoDeck, PresoSlide } from "./deck"
import { DeckPlayer, presoSwipeOptions, PresoPlayerState } from "./player"
import { SlideTransitionKind } from "./transition"
import { captureDeckSlides } from "./captureSlides"

export interface ExportAestheticsOptions {
    /** Delay before capture — must outlast the 250ms Reveal animation (default 350). */
    // @SuppressWarnings("optional-interface-property")
    settleMs?: int
    /** Design tokens for the deck. */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
}

@memo
function ExportAestheticsApplication(
    appContext: ApplicationContext,
    deck: PresoDeck,
    state: PresoPlayerState,
    theme: Theme | undefined
): void {
    DeckPlayer({
        deck: deck,
        transition: SlideTransitionKind.None,
        transitionDurationMs: 0,
        state: state,
        tapToAdvance: false,
        showSlideNumber: false,
        // A clean raster — no navigator strip down the left edge — so the PNG
        // and its JSON dump describe the slide itself, not the player chrome.
        showNavigator: false,
        theme: theme,
        // Capture the slide, not a recording: the takeover every video slide
        // performs in a live run would replace its picture with footage.
        videoAutoplay: false,
    })
}

/**
 * Export every slide to `dir/slide-NN.{png,json}`. Headless; exits 0 on
 * success, 1 on failure.
 */
export function exportDeckToAesthetics(deck: PresoDeck, dir: string, options?: ExportAestheticsOptions): void {
    const resolved: ExportAestheticsOptions = options ?? {}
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
            dispatcher.setTimeout(() => {
                ensureDirSync(dir)
                captureDeckSlides(
                    deck,
                    resolved.settleMs ?? 350,
                    1.0f,
                    playerState!,
                    app,
                    control,
                    (index: int, _slide: PresoSlide, png: DirectBuffer, semantics: string | undefined): Promise<void> => {
                        const stem = `slide-${pad2(index)}`
                        writeBinarySync(`${dir}/${stem}.png`, png)
                        png.close()
                        if (semantics !== undefined && semantics.length > 0) {
                            writeFileSync(`${dir}/${stem}.json`, semantics)
                        }
                        return Promise.resolve()
                    })
                    .then((): void => {
                        console.log(`[preso-aesthetics] wrote ${deck.slideCount} slides to ${dir}`)
                        control.requestExit()
                    })
                    .catch((e: Error): void => {
                        console.error(`[preso-aesthetics] ${e.message}`)
                        exitCode = 1
                        control.requestExit()
                    })
            }, 100)
        },
        onDeinitApp: (): void => {
            new StdProcess.ProcessManager().exit(exitCode)
        },
    }
    RunApplication((appContext: ApplicationContext): void => {
        ExportAestheticsApplication(appContext, deck, playerState!, resolved.theme)
    }, applicationOptions)
}

function pad2(n: int): string {
    return n < 10 ? `0${n}` : `${n}`
}
