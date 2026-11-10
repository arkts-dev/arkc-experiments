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

import { Assert, suite, test } from "@koalaui/harness"
import { initCurrentStateManager } from "arkui.incremental.runtime"
import { Key, KeyboardEvent, KeyboardEventType, KeyboardModifiers } from "arktsx.graphics"
import {
    ConsoleHost,
    handleConsoleKey,
    keyToConsoleChar,
    parseSlideNumber,
    PresoConsole,
    splitCommandLine,
} from "../lib/console"

/** Records the calls a command makes against its host. */
class RecordingHost implements ConsoleHost {
    autoplayValue: boolean = false
    billboardValue: boolean = false
    billboardDwellMs: int = -1
    advanceCount: int = 0
    backCount: int = 0
    gotoIndex: int = -1
    blankCount: int = 0

    setAutoplay(on: boolean, delayMs?: int): void { this.autoplayValue = on }
    setBillboard(on: boolean, dwellMs?: int): void {
        this.billboardValue = on
        this.billboardDwellMs = dwellMs ?? -1
    }
    advance(): void { this.advanceCount++ }
    back(): void { this.backCount++ }
    gotoSlide(index: int): void { this.gotoIndex = index }
    toggleBlank(): void { this.blankCount++ }
    aestheticsOverlayVisible(): boolean { return false }
    setAestheticsOverlay(on: boolean): string { return on ? "on" : "off" }
}

function freshConsole(): PresoConsole {
    initCurrentStateManager(true)
    return new PresoConsole()
}

function keyDown(key: Key): KeyboardEvent {
    return new KeyboardEvent(key, KeyboardModifiers.Empty, KeyboardEventType.Down, 0)
}

function contains(lines: Array<string>, needle: string): boolean {
    for (let i: int = 0; i < lines.length; i++) {
        if (lines[i].indexOf(needle) >= 0) return true
    }
    return false
}

export function main(): void {
    suite("preso console", () => {
        test("keyToConsoleChar maps letters, digits, and symbols", () => {
            Assert.equal(keyToConsoleChar(Key.P), "p")
            Assert.equal(keyToConsoleChar(Key.L), "l")
            Assert.equal(keyToConsoleChar(Key.Z), "z")
            Assert.equal(keyToConsoleChar(Key.Number5), "5")
            Assert.equal(keyToConsoleChar(Key.Numpad9), "9")
            Assert.equal(keyToConsoleChar(Key.Space), " ")
            Assert.equal(keyToConsoleChar(Key.Minus), "-")
            Assert.equal(keyToConsoleChar(Key.Escape), "")
            Assert.equal(keyToConsoleChar(Key.Enter), "")
        })

        test("splitCommandLine splits on whitespace runs", () => {
            const tokens = splitCommandLine("goto   5")
            Assert.equal(tokens.length, 2)
            Assert.equal(tokens[0], "goto")
            Assert.equal(tokens[1], "5")
            Assert.equal(splitCommandLine("  play  ").length, 1)
            Assert.equal(splitCommandLine("").length, 0)
        })

        test("parseSlideNumber reads a leading integer", () => {
            Assert.equal(parseSlideNumber("42"), 42)
            Assert.equal(parseSlideNumber("7abc"), 7)
            Assert.equal(parseSlideNumber("abc"), -1)
            Assert.equal(parseSlideNumber(""), -1)
        })

        test("submit dispatches play / stop / goto / unknown / clear", () => {
            const console = freshConsole()
            const host = new RecordingHost()
            console.line.value = "play"
            console.submit(host)
            Assert.isTrue(host.autoplayValue)
            console.line.value = "stop"
            console.submit(host)
            Assert.isFalse(host.autoplayValue)
            console.line.value = "goto 3"
            console.submit(host)
            Assert.equal(host.gotoIndex, 2)
            console.line.value = "bogus"
            console.submit(host)
            Assert.isTrue(contains(console.log.value, "unknown command"))
            console.line.value = "clear"
            console.submit(host)
            Assert.equal(console.log.value.length, 0)
        })

        test("submit dispatches billboard with and without a dwell", () => {
            const console = freshConsole()
            const host = new RecordingHost()
            console.line.value = "billboard 5"
            console.submit(host)
            Assert.isTrue(host.billboardValue)
            Assert.equal(host.billboardDwellMs, 5000)
            console.line.value = "billboard"
            console.submit(host)
            Assert.isTrue(host.billboardValue)
            Assert.equal(host.billboardDwellMs, -1)
            console.line.value = "billboard abc"
            console.submit(host)
            Assert.isTrue(contains(console.log.value, "usage: billboard"))
        })

        test("help lists every command", () => {
            const console = freshConsole()
            const host = new RecordingHost()
            console.line.value = "help"
            console.submit(host)
            Assert.isTrue(contains(console.log.value, "commands:"))
            Assert.isTrue(contains(console.log.value, "play"))
            Assert.isTrue(contains(console.log.value, "goto"))
        })

        test("handleConsoleKey appends, backspaces, submits, and escapes", () => {
            const console = freshConsole()
            const host = new RecordingHost()
            handleConsoleKey(keyDown(Key.P), console, host)
            handleConsoleKey(keyDown(Key.L), console, host)
            Assert.equal(console.line.value, "pl")
            handleConsoleKey(keyDown(Key.Backspace), console, host)
            Assert.equal(console.line.value, "p")
            handleConsoleKey(keyDown(Key.Enter), console, host)
            Assert.isTrue(contains(console.log.value, "unknown command"))
            handleConsoleKey(keyDown(Key.Escape), console, host)
            Assert.isFalse(console.open.value)
        })
    })
}
