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
import { blinkAnimation, MutableState, mutableState, rememberAnimatedState, RepeatByArray, RunEffect } from "arkui.incremental.runtime"
import {
    Alignment,
    AnimatedVisibility,
    Color,
    Column,
    Container,
    HorizontalAlignment,
    indents,
    Row,
    ScrollableColumn,
    SizePolicy,
    Text,
    VerticalAlignment,
} from "arktsx.ui"
import { Key, KeyboardEvent } from "arktsx.graphics"
import { VisionConfig } from "./visionConfig"

// Quake-style presenter console: a drop-down command line toggled with `~`
// (BackQuote). The player owns a PresoConsole in its state and routes keys to
// it while it is open; commands act on the deck through a ConsoleHost, which
// keeps this module free of a circular dependency on the player.

/** Max log lines kept in the scrollable console history. */
const CONSOLE_MAX_LINES: int = 100
/** Console panel size — full width, half the height of the 1280×720 design space. */
const CONSOLE_WIDTH: int = 1280
const CONSOLE_HEIGHT: int = 360

/**
 * What a console command may do to the presentation. The player builds this
 * from its own state + deck, so the command registry never imports the player.
 */
export interface ConsoleHost {
    setAutoplay(on: boolean, delayMs?: int): void
    /** Kiosk loop: whole-slide advance that wraps at the last slide, forever. */
    setBillboard(on: boolean, dwellMs?: int): void
    /** Next build step / slide — the Space-key advance. */
    advance(): void
    /** Previous build step / slide — the Backspace-key unwind. */
    back(): void
    /** Jump to a 0-based slide index (clamped). */
    gotoSlide(index: int): void
    /** Toggle the black blank screen. */
    toggleBlank(): void
    /** Whether the aesthetics overlay (score mode) is currently visible. */
    aestheticsOverlayVisible(): boolean
    /**
     * Show or hide the aesthetics overlay; returns the status line to log
     * ("... not in scoring mode" when the deck runs without scoring).
     */
    setAestheticsOverlay(on: boolean): string
}

/** One console command: a name, a one-line help summary, and its action. */
export interface ConsoleCommand {
    name: string
    summary: string
    run: (host: ConsoleHost, args: Array<string>) => string
}

export const CONSOLE_COMMANDS: Array<ConsoleCommand> = [
    { name: "play", summary: "start autoplay [seconds]", run: (host: ConsoleHost, args: Array<string>): string => {
        if (args.length >= 1) {
            const seconds = parseSlideNumber(args[0])
            if (seconds <= 0) return "usage: play [seconds]"
            host.setAutoplay(true, seconds * 1000)
            return `autoplay on (${seconds}s)`
        }
        host.setAutoplay(true)
        return "autoplay on"
    } },
    { name: "stop", summary: "stop autoplay", run: (host: ConsoleHost, _args: Array<string>): string => { host.setAutoplay(false); return "autoplay off" } },
    { name: "billboard", summary: "kiosk loop (auto-advance, wrap at end) [seconds]", run: (host: ConsoleHost, args: Array<string>): string => {
        if (args.length >= 1) {
            const seconds = parseSlideNumber(args[0])
            if (seconds <= 0) return "usage: billboard [seconds]"
            host.setBillboard(true, seconds * 1000)
            return `billboard on (${seconds}s dwell)`
        }
        host.setBillboard(true)
        return "billboard on"
    } },
    { name: "next", summary: "next build step / slide", run: (host: ConsoleHost, _args: Array<string>): string => { host.advance(); return "" } },
    { name: "prev", summary: "previous build step / slide", run: (host: ConsoleHost, _args: Array<string>): string => { host.back(); return "" } },
    { name: "goto", summary: "jump to slide N (1-based)", run: (host: ConsoleHost, args: Array<string>): string => {
        if (args.length == 0) return "usage: goto <slide-number>"
        const slideNumber = parseSlideNumber(args[0])
        if (slideNumber <= 0) return `invalid slide "${args[0]}"`
        host.gotoSlide(slideNumber - 1)
        return ""
    } },
    { name: "blank", summary: "toggle the blank screen", run: (host: ConsoleHost, _args: Array<string>): string => { host.toggleBlank(); return "" } },
    { name: "aestetics", summary: "toggle the aesthetics overlay [on|off]", run: (host: ConsoleHost, args: Array<string>): string => runAesthetics(host, args) },
    { name: "vision", summary: "configure the vision judge [model|key|endpoint <value>]", run: (_host: ConsoleHost, args: Array<string>): string => runVision(args) },
    { name: "help", summary: "list commands", run: (_host: ConsoleHost, _args: Array<string>): string => helpText() },
]

/** The console's own state, one instance per presentation. */
export class PresoConsole {
    readonly open: MutableState<boolean>
    readonly line: MutableState<string>
    readonly log: MutableState<Array<string>>
    private readonly history: Array<string>
    private historyIndex: int

    constructor() {
        this.open = mutableState<boolean>(false)
        this.line = mutableState<string>("")
        this.log = mutableState<Array<string>>([])
        this.history = new Array<string>()
        this.historyIndex = -1
    }

    toggle(): void {
        if (this.open.value) {
            this.hide()
        } else {
            this.show()
        }
    }

    show(): void {
        this.open.value = true
        this.line.value = ""
        this.historyIndex = -1
    }

    hide(): void {
        this.open.value = false
        this.line.value = ""
        this.historyIndex = -1
    }

    append(ch: string): void {
        this.line.value = this.line.value + ch
    }

    backspace(): void {
        const text = this.line.value
        if (text.length > 0) {
            this.line.value = text.substring(0, text.length - 1)
        }
    }

    historyUp(): void {
        if (this.history.length == 0) return
        if (this.historyIndex < 0) {
            this.historyIndex = this.history.length - 1
        } else if (this.historyIndex > 0) {
            this.historyIndex--
        }
        this.line.value = this.history[this.historyIndex]
    }

    historyDown(): void {
        if (this.historyIndex < 0) return
        if (this.historyIndex >= this.history.length - 1) {
            this.historyIndex = -1
            this.line.value = ""
        } else {
            this.historyIndex++
            this.line.value = this.history[this.historyIndex]
        }
    }

    clear(): void {
        this.log.value = []
    }

    /**
     * Tab completion over command names: unique match completes (with a
     * trailing space), several matches extend to the longest common prefix,
     * and an ambiguous prefix with no extension lists the candidates.
     */
    complete(): void {
        const line = this.line.value
        if (line.length == 0 || line.substring(line.length - 1) == " ") return
        const tokens = splitCommandLine(line)
        if (tokens.length != 1) return
        const typed = tokens[0]
        const matches: Array<string> = []
        for (const name of completableNames()) {
            if (startsWith(name, typed)) {
                matches.push(name)
            }
        }
        if (matches.length == 0) return
        if (matches.length == 1) {
            this.line.value = matches[0] + " "
            return
        }
        const prefix = commonPrefix(matches)
        if (prefix.length > typed.length) {
            this.line.value = prefix
            return
        }
        this.logLine(matches.join("  "))
    }

    /** Run the current line, echo it, and append any command output. */
    submit(host: ConsoleHost): void {
        const line = this.line.value.trim()
        this.line.value = ""
        this.historyIndex = -1
        if (line.length == 0) return
        this.history.push(line)
        this.logLine(`> ${line}`)
        if (line == "clear") {
            this.clear()
            return
        }
        const tokens = splitCommandLine(line)
        const name = tokens.length > 0 ? tokens[0] : ""
        const args = tokens.slice(1)
        for (const cmd of CONSOLE_COMMANDS) {
            if (cmd.name == name) {
                for (const outLine of cmd.run(host, args).split("\n")) {
                    this.logLine(outLine)
                }
                return
            }
        }
        this.logLine(`unknown command "${name}" — type "help"`)
    }

    private logLine(text: string): void {
        if (text.length == 0) return
        const next = this.log.value.concat([text])
        this.log.value = next.length > CONSOLE_MAX_LINES ? next.slice(next.length - CONSOLE_MAX_LINES) : next
    }
}

const LETTERS: Array<string> = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
    "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"]
const DIGITS_1_TO_9: Array<string> = ["1", "2", "3", "4", "5", "6", "7", "8", "9"]
const DIGITS_0_TO_9: Array<string> = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]

/** Maps a physical key to its unshifted console character; "" if not typable. */
export function keyToConsoleChar(key: Key): string {
    const v = key.valueOf()
    if (v >= Key.A.valueOf() && v <= Key.Z.valueOf()) {
        return LETTERS[v - Key.A.valueOf()]
    }
    // Number row: Number1..Number9 then Number0 — Number0 is the enum's last
    // digit, so a Number0..Number9 range check is empty. Handle 1..9 by offset
    // from Number1, and Number0 explicitly.
    if (v >= Key.Number1.valueOf() && v <= Key.Number9.valueOf()) {
        return DIGITS_1_TO_9[v - Key.Number1.valueOf()]
    }
    if (key == Key.Number0) {
        return "0"
    }
    if (v >= Key.Numpad0.valueOf() && v <= Key.Numpad9.valueOf()) {
        return DIGITS_0_TO_9[v - Key.Numpad0.valueOf()]
    }
    switch (key) {
        case Key.Space: return " "
        case Key.Minus: return "-"
        case Key.Equals: return "="
        case Key.Period: return "."
        case Key.Slash: return "/"
        case Key.Semicolon: return ";"
        case Key.Comma: return ","
        case Key.Quote: return "'"
        case Key.OpenBracket: return "["
        case Key.CloseBracket: return "]"
        case Key.Backslash: return "\\"
        default: return ""
    }
}

/** Splits a command line on runs of whitespace. */
export function splitCommandLine(line: string): Array<string> {
    const tokens: Array<string> = []
    let current: string = ""
    for (let i: int = 0; i < line.length; i++) {
        const ch = line.substring(i, i + 1)
        if (ch == " ") {
            if (current.length > 0) {
                tokens.push(current)
                current = ""
            }
        } else {
            current = current + ch
        }
    }
    if (current.length > 0) {
        tokens.push(current)
    }
    return tokens
}

/** Parses a leading non-negative integer; -1 when the string has none. */
export function parseSlideNumber(text: string): int {
    let value: int = 0
    let hasDigit: boolean = false
    for (let i: int = 0; i < text.length; i++) {
        const code: int = text.charCodeAt(i).toInt()
        if (code >= 0x30 && code <= 0x39) {
            value = value * 10 + (code - 0x30)
            hasDigit = true
        } else {
            break
        }
    }
    return hasDigit ? value : -1
}

function runAesthetics(host: ConsoleHost, args: Array<string>): string {
    if (args.length > 0) {
        if (args[0] == "on") return host.setAestheticsOverlay(true)
        if (args[0] == "off") return host.setAestheticsOverlay(false)
        return "usage: aestetics [on|off]"
    }
    return host.setAestheticsOverlay(!host.aestheticsOverlayVisible())
}

/** Configure the persistent vision-judge settings (model / key / endpoint). */
function runVision(args: Array<string>): string {
    if (args.length === 0) return VisionConfig.status()
    const field = args[0]
    if (field !== "model" && field !== "key" && field !== "endpoint") {
        return `unknown vision field "${field}" — use model|key|endpoint`
    }
    if (args.length < 2) return `usage: vision ${field} <value>`
    const value = args.slice(1).join(" ")
    if (field === "model") VisionConfig.model = value
    else if (field === "key") VisionConfig.apiKey = value
    else VisionConfig.endpoint = value
    VisionConfig.save()
    return `vision ${field} set (takes effect next launch)`
}

/** Every completable first token: the commands plus the built-in clear. */
function completableNames(): Array<string> {
    const names: Array<string> = []
    for (const cmd of CONSOLE_COMMANDS) {
        names.push(cmd.name)
    }
    names.push("clear")
    return names
}

function startsWith(text: string, prefix: string): boolean {
    return prefix.length > 0 && text.indexOf(prefix) == 0
}

function commonPrefix(names: Array<string>): string {
    let prefix = names[0]
    for (let i = 1; i < names.length; i++) {
        const candidate = names[i]
        let length = 0
        const max = Math.min(prefix.length, candidate.length)
        while (length < max && prefix.substring(length, length + 1) == candidate.substring(length, length + 1)) {
            length++
        }
        prefix = prefix.substring(0, length)
    }
    return prefix
}

function helpText(): string {
    let text: string = "commands:"
    for (const cmd of CONSOLE_COMMANDS) {
        text = text + "\n  " + cmd.name + " — " + cmd.summary
    }
    return text + "\n  clear — clear console output"
}

/**
 * Routes a key to the console while it is open. The caller has already
 * established this is a key press (KeyboardEventType.Down).
 */
export function handleConsoleKey(event: KeyboardEvent, presoConsole: PresoConsole, host: ConsoleHost): void {
    switch (event.key) {
        case Key.Escape:
            presoConsole.hide()
            event.consume()
            break
        case Key.Enter:
        case Key.NumpadEnter:
            presoConsole.submit(host)
            event.consume()
            break
        case Key.Backspace:
            presoConsole.backspace()
            event.consume()
            break
        case Key.Up:
            presoConsole.historyUp()
            event.consume()
            break
        case Key.Down:
            presoConsole.historyDown()
            event.consume()
            break
        case Key.Tab:
            presoConsole.complete()
            event.consume()
            break
        default: {
            const ch = keyToConsoleChar(event.key)
            if (ch.length > 0) {
                presoConsole.append(ch)
            }
            event.consume()
            break
        }
    }
}

/** Drop-down console panel: output lines above a `>` prompt. */
@memo
export function ConsoleOverlay(presoConsole: PresoConsole): void {
    const cursorOn = rememberAnimatedState<boolean>(() => blinkAnimation(500, true), true)
    // Pause the blink while the console is closed so the animation clock doesn't
    // re-render the (hidden) panel every period for the whole presentation.
    RunEffect(!presoConsole.open.value, (paused: boolean): void => { cursorOn.paused = paused })
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        zOrder: 400,
        alignment: Alignment.CenterTop,
    }) {
        // Slides down from the top edge like the Quake console, filling the
        // top half of the design space. The outer container is always mounted
        // (and never clickable) so the panel animates on both open and close.
        AnimatedVisibility(presoConsole.open.value, {
            duration: 200,
            slide: Alignment.CenterTop,
            // Composed only while it is open (or animating): a hidden panel that
            // stays in the tree is hidden by an opacity filter, and an export
            // rasterizer that renders the scene without honouring that filter
            // paints the whole panel over the first slide of the deck.
            disposeOnHide: true,
        }, (): void => {
            Container({
                width: CONSOLE_WIDTH,
                height: CONSOLE_HEIGHT,
                clippable: true,
                backgroundColor: Color.rgb(10, 10, 14),
                padding: indents(16, 12, 16, 12),
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    contentHorizontalAlignment: HorizontalAlignment.Start,
                }) {
                    ScrollableColumn({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        autoScrollToEnd: true,
                        contentHorizontalAlignment: HorizontalAlignment.Start,
                        contentGap: 2,
                    }) {
                        RepeatByArray(presoConsole.log.value, (line: string, index: int): int => index,
                            (line: string, index: int): void => {
                                Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentHorizontalAlignment: HorizontalAlignment.Start }) {
                                    Text(line, { fontSize: 14, color: Color.gray(210), oneline: true })
                                }
                            })
                    }
                    Row({ widthPolicy: SizePolicy.Stretched, height: 24, contentHorizontalAlignment: HorizontalAlignment.Start, verticalAlignment: VerticalAlignment.Center }) {
                        Text("> ", { fontSize: 16, color: Color.rgb(0, 200, 120) })
                        Text(presoConsole.line.value, { fontSize: 16, color: Color.White, oneline: true })
                        Text("▌", { fontSize: 16, color: cursorOn.value ? Color.White : Color.Transparent })
                    }
                }
            }
        })
    }
}
