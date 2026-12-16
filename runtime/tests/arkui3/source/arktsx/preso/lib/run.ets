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
    ApplicationContext,
    ApplicationControl,
    ApplicationOptions,
    Color,
    FontFamily,
    getGraspProxyEnv,
    getStfProxyEnv,
    LocalizedStrings,
    RunApplication,
    Theme,
    UrlProvider,
    WindowMode,
    WindowMonitor,
} from "arktsx.ui"
import { KeyboardEvent } from "arktsx.graphics"
import { Process } from "arktsx.io"
import { PresoDeck } from "./deck"
import { FullscreenMode } from "./fullscreen"
import { NarrationSource, Narrator, SlideNarration } from "./narration"
import { NAVIGATOR_WIDTH } from "./navigator"
import { SlideTransitionKind } from "./transition"
import { BILLBOARD_DWELL_MS, DeckPlayer, handlePresoKey, presoSwipeOptions, PresoPlayerState } from "./player"
import { DEFAULT_SLIDE_THEME, registerHuaweiFonts, themeWithFont, usesHuaweiFont } from "./theme"
import { registerPresoFonts } from "./slides"

/**
 * Kiosk (billboard) mode: auto-advance whole slides on a dwell timer and loop
 * the last slide back to the first, forever — for decks left running on a
 * shared screen (e.g. an office TV). Starts fullscreen and chrome-free.
 */
export interface BillboardOptions {
    /** Default dwell per slide in ms; a slide's own `dwellMs` overrides it. Default: 8000. */
    // @SuppressWarnings("optional-interface-property")
    dwellMs?: int
}

export interface PresentationOptions {
    /** Kiosk signage loop — see [BillboardOptions]. Default: off. */
    // @SuppressWarnings("optional-interface-property")
    billboard?: BillboardOptions
    // @SuppressWarnings("optional-interface-property")
    fullscreen?: FullscreenMode
    /**
     * Screen the deck goes fullscreen on — a [WindowMonitor] value, or any
     * 0-based monitor index for 3+ screen setups. Default:
     * [WindowMonitor.Secondary] — the deck opens on a second display (a
     * projector or TV) whenever one is attached, and falls back to the
     * monitor its window already occupies on single-screen machines. Pass
     * [WindowMonitor.Primary] or [WindowMonitor.Auto] to keep it on the
     * screen the operator is working on.
     */
    // @SuppressWarnings("optional-interface-property")
    screen?: int
    // @SuppressWarnings("optional-interface-property")
    transition?: SlideTransitionKind
    /** Transition duration in ms. Default: 300. */
    // @SuppressWarnings("optional-interface-property")
    transitionDurationMs?: int
    /**
     * Grasp/MCP endpoint for remote control. Defaults to the GRASP_PROXY env
     * variable; a deck may pin its own device (e.g. "mydeck@localhost:4001").
     */
    // @SuppressWarnings("optional-interface-property")
    graspUrl?: UrlProvider
    /**
     * STF (Smart Testing Framework) endpoint for remote viewing — the binary
     * frame channel a web host streams a deck through. Defaults to the
     * STF_PROXY env variable, exactly as [graspUrl] defaults to GRASP_PROXY.
     * `ApplicationControl.getServiceUrl()` resolves `stfUrl ?? graspUrl`, so a
     * deck that sets neither stays grasp-only.
     */
    // @SuppressWarnings("optional-interface-property")
    stfUrl?: UrlProvider
    // @SuppressWarnings("optional-interface-property")
    tapToAdvance?: boolean
    // @SuppressWarnings("optional-interface-property")
    showSlideNumber?: boolean
    /**
     * Show the windowed slide navigator rail (300px). Default: true; a host
     * that renders the deck into a fixed-size surface (a headless preview, an
     * embedded view) sets false to get the bare design-space slide — the frame
     * is then `deck.design` exactly, with no rail to widen it for.
     */
    // @SuppressWarnings("optional-interface-property")
    showNavigator?: boolean
    /**
     * Offer the Quake-style command console (`~`). Default: true. A host that
     * streams the deck to a browser sets false — the console covers half the
     * design space and a web viewer has no obvious way to dismiss it.
     */
    // @SuppressWarnings("optional-interface-property")
    showConsole?: boolean
    // @SuppressWarnings("optional-interface-property")
    backgroundColor?: Color
    /** Design tokens for the deck. Default: [DEFAULT_SLIDE_THEME]. */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
    /** Localized strings for the deck; slide `tr()` calls resolve against it. */
    // @SuppressWarnings("optional-interface-property")
    strings?: LocalizedStrings
    /**
     * Face for all slide text, overriding the theme's typography face. A deck
     * that embeds a CJK font selects it here (or via `--font`); the default
     * leaves the theme (and system fallback) untouched, so no font is bundled.
     */
    // @SuppressWarnings("optional-interface-property")
    fontFamily?: FontFamily
    /**
     * Narrate each slide's notes with edge-tts and play it aloud on slide
     * change. Default: [NarrationSource.None] (no narration).
     */
    // @SuppressWarnings("optional-interface-property")
    narrate?: NarrationSource
    /** edge-tts voice name (default "en-US-AvaNeural"). */
    // @SuppressWarnings("optional-interface-property")
    voice?: string
    /** Narration language (e.g. "zh", "en", "ru") — picks localized notes and a default voice. */
    // @SuppressWarnings("optional-interface-property")
    language?: string
    /** edge-tts executable (default "edge-tts"). */
    // @SuppressWarnings("optional-interface-property")
    narrationCommand?: string
    /** Directory for synthesized MP3s (default: /tmp/preso-narration-<pid>). */
    // @SuppressWarnings("optional-interface-property")
    narrationWorkDir?: string
    // @SuppressWarnings("optional-interface-property")
    headless?: boolean
    // @SuppressWarnings("optional-interface-property")
    undecorated?: boolean
    /** Called once after app init, after the player state and fullscreen wiring are in place. */
    // @SuppressWarnings("optional-interface-property")
    onInitApp?: (app: ApplicationContext, control: ApplicationControl) => void
    /** Called once just before the deck process exits. */
    // @SuppressWarnings("optional-interface-property")
    onDeinitApp?: (app: ApplicationContext) => void
    /**
     * Hard-exit the process when the deck window closes (default true).
     * A deck shown from a self-extracting executable must not outlive its
     * window — parked dispatchers keep the process alive after the app loop
     * unwinds. Embedders running decks inside a larger process (tests,
     * multi-deck hosts) should set this to false.
     */
    // @SuppressWarnings("optional-interface-property")
    exitProcess?: boolean
}

/**
 * Whether the navigator rail is shown: billboard is always chrome-free, and an
 * explicit [PresentationOptions.showNavigator] decides otherwise (unset means
 * shown, matching [DeckPlayerOptions.showNavigator]'s default).
 */
function showsNavigator(options: PresentationOptions): boolean {
    return options.billboard !== undefined ? false : options.showNavigator != false
}

function defaultPresentationOptions(): PresentationOptions {
    const result: PresentationOptions = {
        fullscreen: FullscreenMode.Toggleable,
        transition: SlideTransitionKind.Fade,
        tapToAdvance: true,
        showSlideNumber: true,
    }
    return result
}

@memo
function PresentationApplication(
    appContext: ApplicationContext,
    deck: PresoDeck,
    options: PresentationOptions,
    state: PresoPlayerState,
    narrator: Narrator | undefined,
    theme: Theme | undefined,
    fullscreenMode: FullscreenMode,
): void {
    DeckPlayer({
        deck: deck,
        transition: options.transition,
        transitionDurationMs: options.transitionDurationMs,
        fullscreen: fullscreenMode,
        state: state,
        tapToAdvance: options.tapToAdvance,
        // Billboard is chrome-free: no navigator rail, no number footer.
        showNavigator: options.billboard !== undefined ? false : options.showNavigator,
        showConsole: options.showConsole,
        showSlideNumber: options.billboard !== undefined ? false : options.showSlideNumber,
        backgroundColor: options.backgroundColor,
        theme: theme,
        strings: options.strings,
        language: options.language,
    })
    if (narrator !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        SlideNarration(state.cursor, narrator!)
    }
}

/**
 * Turnkey entry for a presentation app: window titled after the deck, frame
 * sized to the deck's design space, presenter keys installed at the window
 * level (so they work regardless of focus), and [DeckPlayer] as the root UI
 * sharing that same player state.
 */
export function RunPresentation(deck: PresoDeck, options?: PresentationOptions): void {
    registerPresoFonts()
    const resolved: PresentationOptions = options ?? defaultPresentationOptions()
    // Compose the font re-facing into a separate value instead of writing
    // `resolved.theme` — resolved may be the caller's options object, which
    // this function must treat as read-only.
    const theme: Theme | undefined = resolved.fontFamily === undefined
        ? resolved.theme
        // Property reads don't narrow — the guard above makes this non-undefined.
        : themeWithFont(resolved.theme ?? DEFAULT_SLIDE_THEME, resolved.fontFamily!)
    // HarmonyOS Sans SC is 17 MB of eager font I/O — register it only when the
    // deck actually sets its type in the family (see registerHuaweiFonts).
    if (theme !== undefined && usesHuaweiFont(theme)) {
        registerHuaweiFonts()
    }
    // PresoPlayerState allocates mutableState()s. That is legal in a plain
    // context once the app initialized the state manager (AppImpl does so in
    // its constructor, before onInitApp) but crashes inside the memo UI
    // lambda — so the state is constructed once at app init.
    let playerState: PresoPlayerState | undefined = undefined
    let narrator: Narrator | undefined = undefined
    // Billboard defaults to fullscreen; a deck that pinned a window mode
    // (e.g. Windowed for testing) keeps it.
    const fullscreenMode: FullscreenMode = resolved.fullscreen
        ?? (resolved.billboard !== undefined ? FullscreenMode.Always : FullscreenMode.Toggleable)
    // A deck goes fullscreen on the secondary display when there is one: a
    // plugged-in projector or TV is the secondary display, so both the F5 key
    // and billboard startup land the audience view there and leave the
    // operator's own screen free. `Secondary` is a role, not a hardcoded index
    // — the backend resolves it to the first monitor that is not the primary
    // one (see resolve_monitor) — and, on a single-screen machine, that monitor
    // does not exist, so the request falls back to the monitor the window
    // already occupies. A deck-level `screen` (or --screen) always wins.
    const monitor: int = resolved.screen ?? WindowMonitor.Secondary.valueOf()
    const applicationOptions: ApplicationOptions = {
        appTitle: deck.title,
        // The windowed navigator rail docks beside the slide, so widen the
        // window so the design-space slide is never covered or scaled down.
        // A chrome-free deck (billboard, or a host that hid the rail) has no
        // rail to make room for, so it gets the bare design-space frame —
        // which is what a fixed-size embedder streams frames from.
        frameWidth: deck.design.width + (showsNavigator(resolved) ? NAVIGATOR_WIDTH : 0),
        frameHeight: deck.design.height,
        // Presentations stay grasp-drivable for QA: the env variable when
        // set, otherwise an explicitly pinned device, if the deck gave one.
        graspUrl: resolved.graspUrl ?? getGraspProxyEnv(),
        // The live-view channel is separate from grasp: a host that streams
        // frames (a web preview) sets STF_PROXY, and the frame channel wins
        // over grasp in ApplicationControl.getServiceUrl().
        stfUrl: resolved.stfUrl ?? getStfProxyEnv(),
        headless: resolved.headless,
        undecorated: resolved.undecorated,
        windowMode: fullscreenMode == FullscreenMode.Always ? WindowMode.Fullscreen : undefined,
        monitor: monitor,
        onKeyDown: (event: KeyboardEvent): void => {
            if (playerState !== undefined) {
                handlePresoKey(event, deck, playerState!)
            }
        },
        onInitApp: (app: ApplicationContext, control: ApplicationControl): void => {
            playerState = new PresoPlayerState(
                fullscreenMode == FullscreenMode.Always,
                deck.slideCount,
                presoSwipeOptions(
                    resolved.transition ?? SlideTransitionKind.Fade,
                    resolved.transitionDurationMs ?? 300),
                undefined,
                monitor,
                fullscreenMode)
            // The console is a presenter's tool; a deck streamed to a browser
            // turns it off (showConsole: false) so a stray `~` cannot cover
            // half the slide for a viewer who cannot dismiss it.
            playerState!.consoleEnabled = resolved.showConsole != false
            const billboard = resolved.billboard
            if (billboard !== undefined) {
                playerState!.billboard.value = true
                playerState!.autoplayMs.value = billboard.dwellMs ?? BILLBOARD_DWELL_MS
                // AutoplayDriver's RunEffect picks this up when the UI first
                // composes, so the loop starts with the first slide's dwell.
                playerState!.autoplay.value = true
            }
            // The controller carries the screen, so F, F5 and a re-entry after
            // Escape all target the same monitor.
            playerState!.fullscreen.attachApplier((on: boolean, screen: int): void => {
                control.requestWindowMode(on ? WindowMode.Fullscreen : WindowMode.Floating, undefined, screen)
            })
            const narrate = resolved.narrate
            if (narrate !== undefined && narrate != NarrationSource.None) {
                // The Narrator synthesizes notes on a dispatcher thread, so slide
                // navigation never pays the blocking edge-tts round-trip.
                const voice = resolved.voice ?? "en-US-AvaNeural"
                const command = resolved.narrationCommand ?? "edge-tts"
                const workDir = resolved.narrationWorkDir
                    ?? `/tmp/preso-narration-${Process.current().getPID().toString()}`
                narrator = new Narrator(deck, workDir, voice, narrate, command, app.getDispatcher(), resolved.language)
            }
            if (resolved.onInitApp) resolved.onInitApp!(app, control)
        },
        onDeinitApp: (app: ApplicationContext): void => {
            if (narrator !== undefined) narrator!.close()
            if (resolved.onDeinitApp) resolved.onDeinitApp!(app)
            if (resolved.exitProcess != false) {
                new StdProcess.ProcessManager().exit(0)
            }
        },
    }
    RunApplication((appContext: ApplicationContext): void => {
        // onInitApp runs before the UI is composed, so the state exists here.
        PresentationApplication(appContext, deck, resolved, playerState!, narrator, theme, fullscreenMode)
    }, applicationOptions)
}
