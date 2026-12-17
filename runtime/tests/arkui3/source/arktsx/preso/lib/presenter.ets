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
    countAnimation,
    MutableState,
    mutableState,
    rememberAnimatedState,
    RepeatByArray,
    RunEffect,
} from "arkui.incremental.runtime"
import {
    Color,
    Column,
    Container,
    HorizontalAlignment,
    indents,
    RoundedCorners,
    Row,
    ScrollableColumn,
    SizePolicy,
    stroke,
    Text,
    VerticalAlignment,
} from "arktsx.ui"
import { PresoDeck, PresoSlide } from "./deck"
import { SlideCursor } from "./presentation"
import { currentSlideTheme, SlideTheme } from "./theme"

// Presenter console (speaker view): a full-window overlay toggled with `G` that
// shows what the presenter needs while the audience sees the slide — the
// current slide's speaker notes, a next-slide preview, and a running talk
// timer. Multi-window speaker/presenter views are framework-gated, so this is
// an in-window overlay in the spirit of [SlideOverview] rather than a second
// surface.

/**
 * Wall-clock talk timer. Elapsed time is derived from an injectable clock
 * (`nowMs`) so the unit tests can drive it with a fake time source; the UI
 * ticks it with a 1s count animation but the value it reads is the real
 * wall-clock delta, so it stays accurate across console open/close cycles.
 */
export class PresenterTimer {
    /** Whole elapsed seconds, reactive — the header renders this live. */
    readonly elapsedSeconds: MutableState<int>
    private readonly nowMs: () => long
    /** Wall-clock ms the current run started (0 = not running). */
    private startedAtMs: long = 0
    /** Elapsed ms already banked from previous runs. */
    private accumulatedMs: long = 0
    private running: boolean = false
    private startedOnce: boolean = false

    constructor(nowMs?: () => long) {
        this.elapsedSeconds = mutableState<int>(0)
        this.nowMs = nowMs ?? ((): long => Date.now())
    }

    get isRunning(): boolean {
        return this.running
    }

    /** Whether the timer has ever been started (the console auto-starts it on first open). */
    get hasStarted(): boolean {
        return this.startedOnce
    }

    /** Starts (or resumes) counting; a no-op while already running. */
    start(): void {
        if (this.running) return
        this.startedAtMs = this.nowMs()
        this.running = true
        this.startedOnce = true
        this.tick()
    }

    /** Pauses, banking the elapsed portion so a later start() resumes. */
    pause(): void {
        if (!this.running) return
        this.accumulatedMs = this.accumulatedMs + (this.nowMs() - this.startedAtMs)
        this.running = false
        this.tick()
    }

    /** Stops and banks elapsed time without clearing it. */
    stop(): void {
        if (this.running) {
            this.accumulatedMs = this.accumulatedMs + (this.nowMs() - this.startedAtMs)
        }
        this.running = false
        this.startedAtMs = 0
        this.tick()
    }

    toggle(): void {
        if (this.running) {
            this.pause()
        } else {
            this.start()
        }
    }

    /** Resets to 00:00, stopped. */
    reset(): void {
        this.running = false
        this.startedAtMs = 0
        this.accumulatedMs = 0
        this.tick()
    }

    /** Recomputes [elapsedSeconds] from the wall clock; idempotent per second. */
    tick(): void {
        let total: long = this.accumulatedMs
        if (this.running) {
            total = total + (this.nowMs() - this.startedAtMs)
        }
        const seconds = Long.toInt(total / Int.toLong(1000))
        if (seconds != this.elapsedSeconds.value) {
            this.elapsedSeconds.value = seconds
        }
    }
}

/** The presenter console's own state, one instance per presentation. */
export class PresenterConsoleState {
    readonly open: MutableState<boolean>
    readonly timer: PresenterTimer
    /**
     * Whether the notes panel reads the Chinese line. **Off by default**: a
     * bilingual deck opens on its default-language notes, and the Chinese
     * entry stays one keypress away (`S`, see `handlePresoKey`). Only the
     * notes panel follows this — narration language is the deck's `--language`.
     */
    readonly chineseNotes: MutableState<boolean>

    constructor() {
        this.open = mutableState<boolean>(false)
        this.timer = new PresenterTimer()
        this.chineseNotes = mutableState<boolean>(false)
    }

    /** `S` — switches the notes panel between the Chinese line and the default one. */
    toggleNotesLanguage(): void {
        this.chineseNotes.value = !this.chineseNotes.value
    }

    /** Toggles the overlay; the first open auto-starts the talk timer. */
    toggle(): void {
        if (this.open.value) {
            this.open.value = false
        } else {
            this.open.value = true
            if (!this.timer.hasStarted) {
                this.timer.start()
            }
        }
    }

    close(): void {
        this.open.value = false
    }
}

/** Formats whole seconds as `mm:ss` (or `h:mm:ss` past an hour). */
export function formatElapsed(totalSeconds: int): string {
    const s = Math.max(0, totalSeconds).toInt()
    const hours = s / 3600
    const minutes = (s % 3600) / 60
    const seconds = s % 60
    const mm = minutes < 10 ? `0${minutes}` : `${minutes}`
    const ss = seconds < 10 ? `0${seconds}` : `${seconds}`
    return hours > 0 ? `${hours}:${mm}:${ss}` : `${mm}:${ss}`
}

/** The index of the slide after [slideIndex], or -1 when there is none. */
export function nextSlideIndex(slideIndex: int, slideCount: int): int {
    return slideIndex < slideCount - 1 ? slideIndex + 1 : -1
}

/**
 * The language the presenter's notes panel should read.
 *
 * Chinese only when the operator has toggled it on; otherwise whatever
 * language the deck was started in, and English when it was started in none.
 * A deck that narrates in Chinese (`--language zh`) therefore still opens its
 * notes panel on the other language — the toggle, not the flag, owns this
 * panel.
 */
export function presenterNotesLanguage(chineseNotes: boolean, language?: string): string {
    if (chineseNotes) return "zh"
    if (language !== undefined && language !== "" && !language.toLowerCase().startsWith("zh")) {
        return language
    }
    return "en"
}

/** Speaker notes for a slide, preferring the localized entry for [language]. */
export function presenterNotes(slide: PresoSlide, language?: string): string {
    if (language !== undefined && language !== "") {
        const localized = slide.notesByLanguage?.get(language)
        if (localized !== undefined && localized !== "") return localized
    }
    return slide.notes
}

/** How many upcoming slide titles to list in the "next" panel. */
const UP_NEXT_COUNT: int = 3

/**
 * The presenter console overlay. Rendered full-window (screen space) over the
 * stage, like [SlideOverview], and driven by the player's [PresenterConsoleState].
 * The 1s count animation only ticks [PresenterTimer.tick] — the elapsed value
 * stays wall-clock-accurate regardless of how often the animation fires.
 */
@memo
export function PresenterConsole(
    deck: PresoDeck,
    state: PresenterConsoleState,
    cursor: MutableState<SlideCursor>,
    language?: string,
): void {
    const theme = currentSlideTheme()
    const tick = rememberAnimatedState<long>(() => countAnimation(1000), true)
    RunEffect(tick.value, (_count: long): void => { state.timer.tick() })
    // Read the toggle here, with its consumer, so the panel re-renders on `S`.
    const notesLanguage = presenterNotesLanguage(state.chineseNotes.value, language)
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        zOrder: 350,
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            padding: indents(40, 28, 40, 24),
            contentGap: theme.gap,
        }) {
            PresenterHeader(deck, cursor, state.timer, theme)
            Row({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentGap: theme.gap,
            }) {
                // .value is read here, with its consumers, rather than
                // snapshotted in the outer scope: the outer scope subscribes
                // via the `cursor` parameter, but a local captured from an
                // outer `.value` read invites the frozen-snapshot bug on
                // refactor.
                const currentIndex = cursor.value.slideIndex
                PresenterNotesPanel(deck.slideAt(currentIndex), notesLanguage, theme)
                PresenterNextPanel(deck, currentIndex, theme)
            }
            PresenterFooterHint(theme)
        }
    }
}

@memo
function PresenterHeader(deck: PresoDeck, cursor: MutableState<SlideCursor>, timer: PresenterTimer, theme: SlideTheme): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        Column({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
        }) {
            Text("PRESENTER", { fontSize: 13, color: theme.textMuted, letterSpacing: 2 })
            Text(deck.title, { fontSize: 20, color: theme.textPrimary, oneline: true })
        }
        Container({ widthPolicy: SizePolicy.Stretched, height: 1 })
        Column({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Center,
        }) {
            Text("ELAPSED", { fontSize: 13, color: theme.textMuted, letterSpacing: 2 })
            Text(formatElapsed(timer.elapsedSeconds.value), { fontSize: 44, color: theme.accent })
        }
        Container({ widthPolicy: SizePolicy.Stretched, height: 1 })
        Text(`${cursor.value.slideNumber.toString()} / ${deck.slideCount.toString()}`, {
            fontSize: 18,
            color: theme.textSecondary,
        })
    }
}

@memo
function PresenterNotesPanel(slide: PresoSlide, language: string | undefined, theme: SlideTheme): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        corners: RoundedCorners.dp(theme.radius),
        stroke: stroke(1, theme.surfaceBorder),
        clippable: true,
        padding: indents(24, 20, 24, 20),
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
            contentGap: 12,
        }) {
            Text("NOW", { fontSize: 13, color: theme.textMuted, letterSpacing: 2 })
            Text(slide.title, { fontSize: 28, color: theme.textPrimary, oneline: true })
            Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
            ScrollableColumn({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                contentHorizontalAlignment: HorizontalAlignment.Start,
                contentGap: 8,
            }) {
                const notes = presenterNotes(slide, language)
                if (notes === "") {
                    Text("No speaker notes for this slide.", { fontSize: 20, color: theme.textMuted })
                } else {
                    Text(notes, { fontSize: 20, color: theme.textSecondary })
                }
            }
        }
    }
}

@memo
function PresenterNextPanel(deck: PresoDeck, currentIndex: int, theme: SlideTheme): void {
    const nextIndex = nextSlideIndex(currentIndex, deck.slideCount)
    const upNext: Array<int> = []
    for (let i = 0; i < UP_NEXT_COUNT; i++) {
        const idx = currentIndex + 1 + i
        if (idx >= deck.slideCount) break
        upNext.push(idx)
    }
    Container({
        width: 420,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.surface,
        corners: RoundedCorners.dp(theme.radius),
        stroke: stroke(1, theme.surfaceBorder),
        clippable: true,
        padding: indents(24, 20, 24, 20),
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Start,
            contentGap: 16,
        }) {
            Text("NEXT", { fontSize: 13, color: theme.textMuted, letterSpacing: 2 })
            if (nextIndex < 0) {
                Text("You're on the last slide.", { fontSize: 20, color: theme.textMuted })
            } else {
                Text(deck.slideAt(nextIndex).title, { fontSize: 26, color: theme.textPrimary, oneline: true })
                NextThumbnail(theme)
                Container({ widthPolicy: SizePolicy.Stretched, height: 1, backgroundColor: theme.surfaceBorder })
                Text("UP NEXT", { fontSize: 13, color: theme.textMuted, letterSpacing: 2 })
                RepeatByArray(upNext, (index: int): int => index,
                    (index: int): void => {
                        UpNextRow(deck.slideAt(index), index)
                    })
            }
        }
    }
}

/** A skeleton mini-slide; real previews need offscreen rendering (see navigator). */
@memo
function NextThumbnail(theme: SlideTheme): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        height: 200,
        backgroundColor: theme.background,
        corners: RoundedCorners.dp(6),
        stroke: stroke(1, theme.surfaceBorder),
        clippable: true,
        padding: indents(18, 14, 18, 14),
    }) {
        Column({
            contentGap: 10,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, height: 10, backgroundColor: theme.accent, corners: RoundedCorners.dp(3) })
            Container({ widthPolicy: SizePolicy.Stretched, height: 6, backgroundColor: theme.surfaceBorder, corners: RoundedCorners.dp(2) })
            Container({ widthPolicy: SizePolicy.Stretched, height: 6, backgroundColor: theme.surfaceBorder, corners: RoundedCorners.dp(2) })
            Container({ width: 220, height: 6, backgroundColor: theme.surfaceBorder, corners: RoundedCorners.dp(2) })
        }
    }
}

@memo
function UpNextRow(slide: PresoSlide, index: int): void {
    const theme = currentSlideTheme()
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 12,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        Text(`${(index + 1).toString()}.`, { fontSize: 16, color: theme.textMuted })
        Text(slide.title, { fontSize: 16, color: theme.textSecondary, oneline: true })
    }
}

@memo
function PresenterFooterHint(theme: SlideTheme): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        Text("G / Esc — close  ·  the talk timer keeps running", { fontSize: 14, color: theme.textMuted })
    }
}
