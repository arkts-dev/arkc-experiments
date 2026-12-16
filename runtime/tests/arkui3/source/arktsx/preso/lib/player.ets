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
    Easing,
    EasingCurve,
    mutableState,
    MutableState,
    remember,
    rememberDisposable,
    RunEffect,
    scheduleCallback,
} from "arkui.incremental.runtime"
import {
    Alignment,
    AmbientContext,
    Color,
    Column,
    Container,
    indents,
    LocalizedStrings,
    Orientation,
    Row,
    SizePolicy,
    Swipe,
    SwipeController,
    SwipeOptions,
    Text,
    Theme,
    VerticalAlignment,
    WindowMonitor,
} from "arktsx.ui"
import { Dispatcher } from "arktsx.io"
import { Key, KeyboardEvent, KeyboardEventType, PointerEvent } from "arktsx.graphics"
import { PresoDeck } from "./deck"
import { SlideCursor } from "./presentation"
import { FullscreenController, FullscreenMode } from "./fullscreen"
import { ProvidePresoCursor, ProvidePresoSlideIndex, ProvidePresoVideoAutoplay } from "./fragment"
import { ProvideDeckStrings } from "./i18n"
import { currentSlideTheme, DEFAULT_SLIDE_THEME, ProvideSlideTheme } from "./theme"
import { SlideTransitionKind } from "./transition"
import { SlideViewport } from "./viewport"
import { SlideNavigator } from "./navigator"
import { SlideOverview } from "./overview"
import { ConsoleHost, ConsoleOverlay, handleConsoleKey, PresoConsole } from "./console"
import { SlideSubtitle } from "./subtitle"
import { PresenterConsole, PresenterConsoleState } from "./presenter"

export enum BlankScreen {
    None = 0,
    Black = 1,
    White = 2,
}

/** Reactive player state — one instance per running presentation. */
export class PresoPlayerState {
    readonly cursor: MutableState<SlideCursor>
    readonly blank: MutableState<BlankScreen>
    readonly overviewOpen: MutableState<boolean>
    /** Accumulated digits for number+Enter jumps; -1 = none. */
    readonly jumpNumber: MutableState<int>
    /**
     * Animated slide host (the same machinery Tabs uses). The cursor owns
     * navigation; swipe selection follows the cursor, and gesture-driven
     * selection flows back into the cursor via onSelect.
     */
    readonly swipe: SwipeController<int>
    readonly fullscreen: FullscreenController
    /** True while slides auto-advance on a timer (toggled with the A key). */
    readonly autoplay: MutableState<boolean>
    /**
     * Kiosk mode: autoplay advances whole slides and wraps the last slide
     * back to the first, forever. Set at startup (BillboardOptions / the
     * `--billboard` flag), not key-toggled; A still pauses/resumes it.
     */
    readonly billboard: MutableState<boolean>
    /** Slide index the swipe has actually settled on (updated when a transition finishes, not when it starts). */
    readonly settledIndex: MutableState<int>
    /** Autoplay cadence in ms; the `play [seconds]` console command changes it. */
    readonly autoplayMs: MutableState<int>
    /** Quake-style command console, toggled with `~` (BackQuote). */
    readonly console: PresoConsole
    /**
     * Whether the console may be opened at all. Set from
     * [DeckPlayerOptions.showConsole] at construction time; a host that owns
     * the keyboard (a web preview) turns it off so a stray BackQuote cannot
     * cover the slide with a console its viewer cannot dismiss.
     */
    consoleEnabled: boolean = true
    /**
     * Whether F / F5 may change the window mode. Set from the deck's
     * [FullscreenMode] at construction: [FullscreenMode.Windowed] pins the deck
     * windowed, so the fullscreen keys are ignored rather than swallowed — the
     * key. A host that streams the deck to a browser needs this, because the
     * frame it captures is the window: going fullscreen would resize the deck
     * out from under the viewer and break the "a frame is exactly `deck.design`"
     * contract the host sized its surface to.
     */
    readonly fullscreenAllowed: boolean
    /**
     * The score-card aesthetics overlay visibility in score mode — owned by
     * the scoring app so the `aestetics` console command toggles it. Off by
     * default. Undefined in plain presentation mode.
     */
    readonly aestheticsOverlay: MutableState<boolean> | undefined
    /** Presenter console (speaker view), toggled with `G`. */
    readonly presenter: PresenterConsoleState

    constructor(fullscreenInitial: boolean, slideCount: int = 1, swipeOptions?: SwipeOptions, aestheticsOverlay?: MutableState<boolean>, monitor: int = WindowMonitor.Auto.valueOf(), fullscreenMode: FullscreenMode = FullscreenMode.Toggleable) {
        this.cursor = mutableState<SlideCursor>(new SlideCursor())
        this.blank = mutableState<BlankScreen>(BlankScreen.None)
        this.overviewOpen = mutableState<boolean>(false)
        this.jumpNumber = mutableState<int>(-1)
        this.autoplay = mutableState<boolean>(false)
        this.billboard = mutableState<boolean>(false)
        this.settledIndex = mutableState<int>(0)
        this.autoplayMs = mutableState<int>(AUTOPLAY_INTERVAL_MS)
        const slideIndices = new Array<int>()
        for (let i = 0; i < slideCount; i++) {
            slideIndices.push(i)
        }
        this.swipe = new SwipeController<int>(slideIndices, {
            duration: swipeOptions?.duration ?? 300,
            easing: swipeOptions?.easing,
            fadeTo: swipeOptions?.fadeTo,
            zoomTo: swipeOptions?.zoomTo,
            slide: swipeOptions?.slide,
            onSelect: (index: int): void => {
                // select() is idempotent per index and skips onSelect when the
                // index is unchanged, so cursor-driven navigation never
                // re-enters here; gestures do, and land on the slide's first
                // fragment.
                if (index != this.cursor.value.slideIndex) {
                    this.cursor.value = new SlideCursor(index, 0)
                }
            },
            onTransitionEnd: (index: int): void => {
                this.settledIndex.value = index
            },
        })
        this.fullscreen = new FullscreenController(fullscreenInitial, monitor)
        this.fullscreenAllowed = fullscreenMode != FullscreenMode.Windowed
        this.console = new PresoConsole()
        this.aestheticsOverlay = aestheticsOverlay
        this.presenter = new PresenterConsoleState()
    }

    navigate(next: SlideCursor): void {
        // An equal-valued cursor still invalidates every memo that reads the
        // cursor state (the video exporter re-navigates at the export fps
        // through fragment holds), so skip the assignment when nothing moved.
        const current = this.cursor.value
        if (current.slideIndex == next.slideIndex && current.fragment == next.fragment) {
            // The stage does not always take the move: `select` refuses while a
            // drag is in flight and for an index beyond its view list, but the
            // cursor was already committed by the time it answered. That leaves
            // the deck naming a slide the stage never showed — after which this
            // branch, which exists to skip redundant work, swallows every later
            // attempt to reach the same slide: a navigator click that does
            // nothing at all. Re-assert the selection so the next attempt heals
            // the drift instead of being absorbed by it.
            this.swipe.select(next.slideIndex)
            return
        }
        this.cursor.value = next
        this.swipe.select(next.slideIndex)
        // No transition (duration 0): the swipe never animates, so settledIndex
        // is updated here instead of by SyncSettledSlide's transition watch.
        if ((this.swipe.options?.duration ?? 0) <= 0) {
            this.settledIndex.value = next.slideIndex
        }
    }
}

/** Maps a slide transition kind onto Swipe's transition options. */
export function presoSwipeOptions(kind: SlideTransitionKind, durationMs: int = 300): SwipeOptions {
    // Sinusoidal ease-in-out is flatter at both ends than the cubic default,
    // so the first frame moves barely at all — a crossfade reads as a smooth
    // dissolve rather than a near-instant jump.
    const easing: EasingCurve = Easing.EaseInOutSine
    switch (kind) {
        case SlideTransitionKind.None:
            return { duration: 0 }
        case SlideTransitionKind.Fade:
            return { duration: durationMs, easing: easing, fadeTo: 0 }
        case SlideTransitionKind.SlideUp:
            return { duration: durationMs, easing: easing, slide: Orientation.Vertical }
        case SlideTransitionKind.Slide:
            return { duration: durationMs, easing: easing, slide: Orientation.Horizontal }
        case SlideTransitionKind.Zoom:
            return { duration: durationMs, easing: easing, zoomTo: 0 }
        default:
            return { duration: durationMs, easing: easing, fadeTo: 0 }
    }
}

/** Fixed cadence for auto-advance while autoplay is on. */
/** Default autoplay advance cadence; tune per deck so narration is not cut off. */
const AUTOPLAY_INTERVAL_MS: int = 5000
/** Default billboard dwell when neither the slide nor the options name one. */
export const BILLBOARD_DWELL_MS: int = 8000

/**
 * The slide billboard mode advances to from `slideIndex`: the next slide,
 * wrapping the last one back to the first so the deck loops forever.
 */
export function nextBillboardSlide(slideIndex: int, slideCount: int): int {
    return slideIndex >= slideCount - 1 ? 0 : slideIndex + 1
}

/**
 * Drives the A-key autoplay loop: advances the cursor on a dispatcher timer.
 * A self-re-arming setTimeout chain (not setInterval) so each leg can use the
 * upcoming slide's own dwell — billboard mode lingers on slides that ask for
 * it; plain autoplay falls back to the fixed cadence for every leg.
 */
class AutoplayController {
    private dispatcher: Dispatcher
    private deck: PresoDeck
    private state: PresoPlayerState
    private cadenceMs: MutableState<int>
    private timeoutId: int = -1

    constructor(dispatcher: Dispatcher, deck: PresoDeck, state: PresoPlayerState, cadenceMs: MutableState<int>) {
        this.dispatcher = dispatcher
        this.deck = deck
        this.state = state
        this.cadenceMs = cadenceMs
    }

    setEnabled(on: boolean): void {
        if (on) {
            if (this.timeoutId < 0) {
                this.armNextLeg()
            }
        } else {
            if (this.timeoutId >= 0) {
                this.dispatcher.clearTimeout(this.timeoutId)
                this.timeoutId = -1
            }
        }
    }

    /** Delay until the next advance: the upcoming slide's dwell in billboard mode, the fixed cadence otherwise. */
    private nextLegDelayMs(): int {
        if (!this.state.billboard.value) return this.cadenceMs.value
        const cursor = this.state.cursor.value
        const next = nextBillboardSlide(cursor.slideIndex, this.deck.slideCount)
        return this.deck.slideAt(next).dwellMs ?? this.cadenceMs.value
    }

    private armNextLeg(): void {
        this.timeoutId = this.dispatcher.setTimeout((): void => { this.tick() }, this.nextLegDelayMs())
    }

    private tick(): void {
        this.timeoutId = -1
        // The timer fires on the dispatcher thread; hop back to the main
        // context so cursor writes land on the render thread, in order.
        scheduleCallback((): void => {
            // The timer may have been disabled while this hop was in flight
            // (A key or console `stop`) — do not advance or re-arm.
            if (!this.state.autoplay.value) return
            const cursor = this.state.cursor.value
            if (this.state.billboard.value) {
                // Billboard: whole slides only (fragments are talk-oriented
                // reveals), wrapping the last slide back to the first.
                const next = nextBillboardSlide(cursor.slideIndex, this.deck.slideCount)
                this.state.navigate(cursor.atSlide(next, this.deck))
                this.armNextLeg()
            } else if (cursor.slideIndex >= this.deck.slideCount - 1) {
                this.state.autoplay.value = false
            } else {
                this.state.navigate(cursor.advance(this.deck))
                this.armNextLeg()
            }
        })
    }

    dispose(): void {
        this.setEnabled(false)
    }
}

@memo
function AutoplayDriver(deck: PresoDeck, state: PresoPlayerState): void {
    // Resolve the dispatcher outside rememberDisposable's compute lambda:
    // AmbientContext() is itself @memo, and calling it inside a remember scope
    // throws "prohibited to create scope within the remember scope".
    const dispatcher = AmbientContext().getDispatcher()
    const controller = rememberDisposable(
        (): AutoplayController => new AutoplayController(dispatcher, deck, state, state.autoplayMs),
        (c?: AutoplayController): void => { c?.dispose() })
    RunEffect(state.autoplay.value, (on: boolean): void => { controller.setEnabled(on) })
    // A cadence change while playing restarts the interval at the new delay.
    RunEffect(state.autoplayMs.value, (ms: int): void => {
        if (state.autoplay.value) {
            controller.setEnabled(false)
            controller.setEnabled(true)
        }
    })
}

export interface DeckPlayerOptions {
    deck: PresoDeck
    // @SuppressWarnings("optional-interface-property")
    transition?: SlideTransitionKind
    /** Transition duration in ms. Default: 300. */
    // @SuppressWarnings("optional-interface-property")
    transitionDurationMs?: int
    // @SuppressWarnings("optional-interface-property")
    fullscreen?: FullscreenMode
    /**
     * External player state. Pass the instance RunPresentation created so
     * app-global key handling (installed at the window level) and the player
     * share one cursor. When omitted the player owns its state.
     */
    // @SuppressWarnings("optional-interface-property")
    state?: PresoPlayerState
    /** Click/tap anywhere advances. Disable for interactive slides. Default: true. */
    // @SuppressWarnings("optional-interface-property")
    tapToAdvance?: boolean
    /** Bottom-right "n / total" footer. Default: true. */
    // @SuppressWarnings("optional-interface-property")
    showSlideNumber?: boolean
    /** Letterbox bar color. Default: black. */
    // @SuppressWarnings("optional-interface-property")
    backgroundColor?: Color
    /** Design tokens for the deck. Default: [DEFAULT_SLIDE_THEME]. */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
    /** Localized strings for the deck; when set, slide `tr()` calls resolve against it. */
    // @SuppressWarnings("optional-interface-property")
    strings?: LocalizedStrings
    /** Show the windowed slide navigator rail (300px). Default: true; headless exports set false. External embedders that size their own window to `deck.design` must widen it by `NAVIGATOR_WIDTH` or the rail will shrink the slide. */
    // @SuppressWarnings("optional-interface-property")
    showNavigator?: boolean
    /**
     * Offer the Quake-style command console (`~`). Default: true — a deck
     * driven from a keyboard wants it. A host that streams the deck to a
     * browser sets false: the console covers half the design space, and a
     * viewer who hits BackQuote in a web page has no obvious way to dismiss it.
     */
    // @SuppressWarnings("optional-interface-property")
    showConsole?: boolean
    /** Language code for the presenter console's localized speaker notes (e.g. "zh", "en"). */
    // @SuppressWarnings("optional-interface-property")
    language?: string
    /**
     * Let a slide's demo recordings take the screen when it is reached, playing
     * them in turn before the layout returns. Default true; an exporter passes
     * false, because it captures the layout the slide is built around.
     */
    // @SuppressWarnings("optional-interface-property")
    videoAutoplay?: boolean
}

/**
 * The presentation player: renders slides in the deck's design space,
 * animates slide transitions, and drives navigation from the long-established
 * slide-show key conventions — horizontal arrows navigate slides (Right /
 * PageDown next, Left / PageUp previous); vertical arrows, Space, Enter and N
 * walk build steps and flow on to the next slide (Up / Backspace / P unwind
 * them); Home/End jump to the first/last slide; B or Period blanks black, W
 * or Comma blanks white; F toggles fullscreen, F5 enters it, Escape dismisses
 * overlays (or leaves fullscreen — and exits the app entirely in billboard
 * mode, which has no window chrome to close); O opens the slide overview; G opens the
 * presenter console (speaker notes, next-slide preview, talk timer); Q quits the
 * presentation; digits followed by Enter jump to a slide number.
 */
@memo
export function DeckPlayer(options: DeckPlayerOptions): void {
    const deck = options.deck
    const ownState = remember((): PresoPlayerState =>
        new PresoPlayerState(
            options.fullscreen == FullscreenMode.Always,
            deck.slideCount,
            presoSwipeOptions(
                options.transition ?? SlideTransitionKind.Fade,
                options.transitionDurationMs ?? 300)))
    const state = options.state ?? ownState
    AutoplayDriver(deck, state)
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: options.backgroundColor ?? Color.Black,
        // Focusable so a standalone player (outside RunPresentation's
        // window-level key handler) receives keys once clicked.
        focusable: true,
        onKeyDown: (event: KeyboardEvent): void => {
            handlePresoKey(event, deck, state)
        },
        onClick: (event: PointerEvent): void => {
            if (options.tapToAdvance == false) return
            if (state.blank.value != BlankScreen.None) {
                state.blank.value = BlankScreen.None
                return
            }
            if (state.overviewOpen.value || state.console.open.value) return
            state.navigate(state.cursor.value.advance(deck))
        },
    }) {
        ProvidePresoCursor(state.cursor) {
            ProvidePresoVideoAutoplay(options.videoAutoplay != false) {
            ProvideSlideTheme(options.theme ?? DEFAULT_SLIDE_THEME) {
                ProvideDeckStrings(options.strings) {
                    Row({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                    }) {
                        if (options.showNavigator != false) {
                            SlideNavigator(deck, state.settledIndex, state.fullscreen.requested, (index: int): void => {
                                state.navigate(state.cursor.value.atSlideFull(index, deck))
                            })
                        }
                        SlideStage(deck, state, deck.footer !== undefined || options.showSlideNumber != false)
                    }
                    BlankOverlay(state.blank)
                    if (state.overviewOpen.value) {
                        SlideOverview(deck, state.cursor)
                    }
                }
                if (options.showConsole != false) {
                    ConsoleOverlay(state.console)
                }
                if (state.presenter.open.value) {
                    PresenterConsole(deck, state.presenter, state.cursor, options.language)
                }
            }
            }
        }
    }
}

/**
 * Slide-show key bindings (the de-facto presenter conventions), separated
 * for unit testing. See DeckPlayer for the full list.
 */
export function handlePresoKey(event: KeyboardEvent, deck: PresoDeck, state: PresoPlayerState): void {
    // Key releases reach root handlers too — act on presses only, or every
    // toggle-style binding (F, B/W, O) fires twice per keypress.
    if (event.type != KeyboardEventType.Down) return
    // `~` (BackQuote) toggles the Quake-style console; while it is open every
    // other key goes to the console input instead of the presenter bindings.
    // A host that disabled the console (see DeckPlayerOptions.showConsole)
    // leaves the key alone rather than swallowing it.
    if (event.key == Key.BackQuote) {
        if (!state.consoleEnabled) {
            return
        }
        state.console.toggle()
        event.consume()
        return
    }
    if (state.console.open.value) {
        handleConsoleKey(event, state.console, consoleHostFor(state, deck))
        return
    }
    const digit = digitKeyValue(event.key)
    if (digit >= 0) {
        const current = state.jumpNumber.value
        state.jumpNumber.value = current < 0 ? digit : current * 10 + digit
        event.consume()
        return
    }
    switch (event.key) {
        case Key.Enter:
        case Key.NumpadEnter: {
            const target = state.jumpNumber.value
            if (target >= 0) {
                state.jumpNumber.value = -1
                state.navigate(state.cursor.value.atSlide(target - 1, deck))
            } else {
                advanceFromKey(deck, state)
            }
            event.consume()
            break
        }
        // Horizontal arrows navigate slides only; vertical arrows and Space
        // walk build steps (and flow on to the next slide when exhausted).
        case Key.Right:
        case Key.PageDown:
            advanceFromKey(deck, state, true)
            event.consume()
            break
        case Key.Left:
        case Key.PageUp:
            state.blank.value = BlankScreen.None
            state.navigate(state.cursor.value.previousSlide(deck))
            event.consume()
            break
        case Key.Down:
        case Key.Space:
        case Key.N:
            advanceFromKey(deck, state, false)
            event.consume()
            break
        case Key.Up:
        case Key.Backspace:
        case Key.P:
            state.blank.value = BlankScreen.None
            state.navigate(state.cursor.value.back(deck))
            event.consume()
            break
        case Key.Home:
            state.navigate(state.cursor.value.atSlide(0, deck))
            event.consume()
            break
        case Key.End:
            state.navigate(state.cursor.value.atSlide(deck.slideCount - 1, deck))
            event.consume()
            break
        case Key.B:
        case Key.Period:
            state.blank.value = state.blank.value == BlankScreen.Black ? BlankScreen.None : BlankScreen.Black
            event.consume()
            break
        case Key.W:
        case Key.Comma:
            state.blank.value = state.blank.value == BlankScreen.White ? BlankScreen.None : BlankScreen.White
            event.consume()
            break
        case Key.F:
            // A deck pinned windowed (a host streaming a fixed-size frame) does
            // not act on the fullscreen keys. Left unconsumed, matching the
            // disabled-console path, so an embedding host can still use them.
            if (!state.fullscreenAllowed) break
            state.fullscreen.toggle()
            event.consume()
            break
        case Key.F5:
            if (!state.fullscreenAllowed) break
            state.fullscreen.set(true)
            event.consume()
            break
        case Key.A:
            state.autoplay.value = !state.autoplay.value
            event.consume()
            break
        case Key.O:
            state.overviewOpen.value = !state.overviewOpen.value
            event.consume()
            break
        case Key.G:
            state.presenter.toggle()
            event.consume()
            break
        case Key.S:
            // Speaker notes in Chinese, off by default — only the notes panel
            // reads this; narration language stays the deck's `--language`.
            state.presenter.toggleNotesLanguage()
            event.consume()
            break
        case Key.Q:
            // Quit the presentation — the one key that always works, even in
            // billboard/fullscreen where there is no window chrome to close.
            new StdProcess.ProcessManager().exit(0)
            event.consume()
            break
        case Key.Escape:
            if (state.presenter.open.value) {
                state.presenter.close()
            } else if (state.overviewOpen.value) {
                state.overviewOpen.value = false
            } else if (state.blank.value != BlankScreen.None) {
                state.blank.value = BlankScreen.None
            } else if (state.billboard.value) {
                // A billboard has no window chrome to close, so Escape is the
                // operator's way out: hard-exit like a closed window would
                // (the same onDeinitApp path that must not outlive the window).
                new StdProcess.ProcessManager().exit(0)
            } else if (state.fullscreen.requested.value) {
                state.fullscreen.set(false)
            }
            event.consume()
            break
        default:
            state.jumpNumber.value = -1
            break
    }
}

function advanceFromKey(deck: PresoDeck, state: PresoPlayerState, slideLevel: boolean = false): void {
    if (state.overviewOpen.value) {
        state.overviewOpen.value = false
        return
    }
    state.blank.value = BlankScreen.None
    const cursor = state.cursor.value
    state.navigate(slideLevel ? cursor.nextSlide(deck) : cursor.advance(deck))
}

function digitKeyValue(key: Key): int {
    switch (key) {
        case Key.Number0:
        case Key.Numpad0:
            return 0
        case Key.Number1:
        case Key.Numpad1:
            return 1
        case Key.Number2:
        case Key.Numpad2:
            return 2
        case Key.Number3:
        case Key.Numpad3:
            return 3
        case Key.Number4:
        case Key.Numpad4:
            return 4
        case Key.Number5:
        case Key.Numpad5:
            return 5
        case Key.Number6:
        case Key.Numpad6:
            return 6
        case Key.Number7:
        case Key.Numpad7:
            return 7
        case Key.Number8:
        case Key.Numpad8:
            return 8
        case Key.Number9:
        case Key.Numpad9:
            return 9
        default:
            return -1
    }
}

/** Bridges the player's state + deck to the console command host. */
class PlayerConsoleHost implements ConsoleHost {
    private state: PresoPlayerState
    private deck: PresoDeck

    constructor(state: PresoPlayerState, deck: PresoDeck) {
        this.state = state
        this.deck = deck
    }

    setAutoplay(on: boolean, delayMs?: int): void {
        if (delayMs !== undefined && delayMs > 0) {
            this.state.autoplayMs.value = delayMs
        }
        this.state.autoplay.value = on
    }

    setBillboard(on: boolean, dwellMs?: int): void {
        this.state.billboard.value = on
        if (on) {
            this.setAutoplay(true, dwellMs)
        }
    }

    advance(): void {
        this.state.blank.value = BlankScreen.None
        this.state.navigate(this.state.cursor.value.advance(this.deck))
    }

    back(): void {
        this.state.blank.value = BlankScreen.None
        this.state.navigate(this.state.cursor.value.back(this.deck))
    }

    gotoSlide(index: int): void {
        this.state.blank.value = BlankScreen.None
        this.state.navigate(this.state.cursor.value.atSlide(index, this.deck))
    }

    toggleBlank(): void {
        this.state.blank.value = this.state.blank.value == BlankScreen.Black ? BlankScreen.None : BlankScreen.Black
    }

    aestheticsOverlayVisible(): boolean {
        const overlay = this.state.aestheticsOverlay
        // @SuppressWarnings("redundant-non-null-assertion")
        return overlay !== undefined ? overlay!.value : false
    }

    setAestheticsOverlay(on: boolean): string {
        const overlay = this.state.aestheticsOverlay
        if (overlay === undefined) {
            return "aesthetics overlay: not available (run with --score-aesthetics)"
        }
        // @SuppressWarnings("redundant-non-null-assertion")
        overlay!.value = on
        return on ? "aesthetics overlay on" : "aesthetics overlay off"
    }
}

function consoleHostFor(state: PresoPlayerState, deck: PresoDeck): ConsoleHost {
    return new PlayerConsoleHost(state, deck)
}

@memo
function SlideStage(deck: PresoDeck, state: PresoPlayerState, showFooter: boolean): void {
    SlideViewport(deck.design) {
        // Swipe is the same animated page host Tabs uses — its selection
        // state drives which slide is visible; Reveal still reads the cursor.
        Swipe(state.swipe, (index: int, current: boolean): void => {
            // The slide learns its own index so Reveal can tell fragment
            // steps (animate) from page enter/leave (snap).
            ProvidePresoSlideIndex(index) {
                deck.slideAt(index).content()
            }
        })
        // The footer lives in the slide's design space, not the window: it
        // spans exactly the slide, so it never runs across the docked
        // navigator rail and it letterboxes/scales with the slide.
        if (showFooter) {
            SlideNumberFooter(deck, state.cursor)
        }
        // `S` puts the speaker notes on the screen in Chinese. It used to only
        // flip the *notes panel's* language, which is invisible from the front
        // of the room, so the key now shows a subtitle over the slide — inside
        // the viewport, so it letterboxes and scales with the slide exactly as
        // the footer does rather than tracking the window.
        if (state.presenter.chineseNotes.value) {
            SlideSubtitle(deck, state.cursor, "zh", state.fullscreen.requested.value)
        }
    }
}

@memo
function SlideNumberFooter(deck: PresoDeck, cursor: MutableState<SlideCursor>): void {
    const footer = deck.footer
    const theme = currentSlideTheme()
    // A slide that supplies its own chrome gets none of the deck's: when the
    // slide is one full-bleed rendered page, that page already carries its
    // source deck's footer in this very band, and ours would land on top of it
    // — two brands and two page numbers stacked in the same corner. The deck
    // leaves such a slide bare, so nothing is drawn here at all.
    if (deck.slideAt(cursor.value.slideIndex).bare) {
        return
    }
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        zOrder: 100,
    }) {
        if (footer === undefined) {
            // Bare fallback for footer-less decks: "n / total" bottom-right.
            // alignment on a Box positions the node itself, not its children — the
            // Text carries it so the number sits bottom-right instead of centered.
            Text(`${cursor.value.slideNumber.toString()} / ${deck.slideCount.toString()}`, {
                fontSize: 18,
                color: theme.textMuted,
                fontFamily: theme.fontFamily,
                alignment: Alignment.RightBottom,
            })
        } else {
            // Corporate footer (Huawei convention): a hairline rule above a left
            // brand mark and a right label + page number.
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentVerticalAlignment: VerticalAlignment.Bottom,
            }) {
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    height: 1,
                    backgroundColor: theme.surfaceBorder,
                })
                Row({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    // 3px vertical padding keeps the whole footer (1px hairline +
                    // 22px text + 2×3px) at 29px, well inside the 40px dense
                    // gutter — leaving ~11px of clear space so a slide that fills
                    // its content box never runs into the footer hairline.
                    padding: indents(theme.gutter, 3, theme.gutter, 3),
                    verticalAlignment: VerticalAlignment.Center,
                }) {
                    Row({
                        contentGap: 10,
                        widthPolicy: SizePolicy.Wrapped,
                        heightPolicy: SizePolicy.Wrapped,
                        verticalAlignment: VerticalAlignment.Center,
                    }) {
                        Container({
                            width: 10,
                            height: 10,
                            backgroundColor: theme.accent,
                        })
                        Text(footer.brand, { fontSize: 16, color: theme.textMuted, letterSpacing: 1, fontFamily: theme.fontFamily })
                    }
                    Container({ widthPolicy: SizePolicy.Stretched, height: 1 })
                    Row({
                        contentGap: 16,
                        widthPolicy: SizePolicy.Wrapped,
                        heightPolicy: SizePolicy.Wrapped,
                        verticalAlignment: VerticalAlignment.Center,
                    }) {
                        if ((footer.label ?? "") != "") {
                            Text(footer.label ?? "", { fontSize: 16, color: theme.textMuted, fontFamily: theme.fontFamily })
                        }
                        if (footer.showNumber != false) {
                            Text(`${cursor.value.slideNumber.toString()} / ${deck.slideCount.toString()}`, {
                                fontSize: 16,
                                color: theme.textMuted,
                                fontFamily: theme.fontFamily,
                            })
                        }
                    }
                }
            }
        }
    }
}

@memo
function BlankOverlay(blank: MutableState<BlankScreen>): void {
    const mode = blank.value
    if (mode != BlankScreen.None) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: mode == BlankScreen.Black ? Color.Black : Color.White,
            zOrder: 200,
        }) {
        }
    }
}
