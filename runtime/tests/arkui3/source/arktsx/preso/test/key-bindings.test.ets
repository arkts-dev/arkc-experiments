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
import { WindowMonitor } from "arktsx.ui"
import { BlankScreen, handlePresoKey, PresoPlayerState } from "../lib/player"
import { parseWindowMonitor } from "../lib/fullscreen"
import { PresoDeck } from "../lib/deck"
import { deckWithFragments } from "./navigation.test"

function keyDown(key: Key): KeyboardEvent {
    return new KeyboardEvent(key, KeyboardModifiers.Empty, KeyboardEventType.Down, 0)
}

function press(key: Key, deck: PresoDeck, state: PresoPlayerState): KeyboardEvent {
    const event = keyDown(key)
    handlePresoKey(event, deck, state)
    return event
}

function freshState(): PresoPlayerState {
    // PresoPlayerState creates mutable states — needs a state manager on this worker
    initCurrentStateManager(true)
    return new PresoPlayerState(false)
}

export function testPresenterKeys(): void {
    suite("preso presenter keys", () => {
        test("right/left navigate slides only", () => {
            const deck = deckWithFragments([0, 2, 0])
            const state = freshState()
            const event = press(Key.Right, deck, state)
            Assert.isTrue(event.consumed)
            Assert.equal(state.cursor.value.slideIndex, 1)
            Assert.equal(state.cursor.value.fragment, 0)
            press(Key.Right, deck, state)
            Assert.equal(state.cursor.value.slideIndex, 2)
            const leftEvent = press(Key.Left, deck, state)
            Assert.isTrue(leftEvent.consumed)
            // Previous slide lands fully shown
            Assert.equal(state.cursor.value.slideIndex, 1)
            Assert.equal(state.cursor.value.fragment, 2)
        })

        test("S toggles the Chinese speaker notes, off by default", () => {
            const deck = deckWithFragments([0])
            const state = freshState()
            Assert.isFalse(state.presenter.chineseNotes.value, "off until asked for")
            const event = press(Key.S, deck, state)
            Assert.isTrue(event.consumed, "S is a presenter binding")
            Assert.isTrue(state.presenter.chineseNotes.value)
            press(Key.S, deck, state)
            Assert.isFalse(state.presenter.chineseNotes.value)
        })

        test("down/space walk build steps, then flow to the next slide", () => {
            const deck = deckWithFragments([2, 0])
            const state = freshState()
            press(Key.Down, deck, state)
            Assert.equal(state.cursor.value.slideIndex, 0)
            Assert.equal(state.cursor.value.fragment, 1)
            press(Key.Space, deck, state)
            Assert.equal(state.cursor.value.fragment, 2)
            press(Key.Down, deck, state)
            Assert.equal(state.cursor.value.slideIndex, 1)
            Assert.equal(state.cursor.value.fragment, 0)
        })

        test("up unwinds build steps, then previous slide", () => {
            const deck = deckWithFragments([2, 0])
            const state = freshState()
            state.cursor.value = state.cursor.value.atSlide(1, deck)
            const event = press(Key.Up, deck, state)
            Assert.isTrue(event.consumed)
            Assert.equal(state.cursor.value.slideIndex, 0)
            Assert.equal(state.cursor.value.fragment, 2)
            press(Key.Up, deck, state)
            Assert.equal(state.cursor.value.fragment, 1)
        })

        test("blank screen keys: B/Period black, W/Comma white", () => {
            const deck = deckWithFragments([0])
            const state = freshState()
            press(Key.B, deck, state)
            Assert.equal(state.blank.value, BlankScreen.Black)
            press(Key.Period, deck, state)
            Assert.equal(state.blank.value, BlankScreen.None)
            press(Key.Comma, deck, state)
            Assert.equal(state.blank.value, BlankScreen.White)
            press(Key.W, deck, state)
            Assert.equal(state.blank.value, BlankScreen.None)
        })

        test("fullscreen keys: F toggles, F5 enters, Escape leaves", () => {
            const deck = deckWithFragments([0])
            const state = freshState()
            press(Key.F5, deck, state)
            Assert.isTrue(state.fullscreen.requested.value)
            press(Key.Escape, deck, state)
            Assert.isFalse(state.fullscreen.requested.value)
            press(Key.F, deck, state)
            Assert.isTrue(state.fullscreen.requested.value)
            press(Key.F, deck, state)
            Assert.isFalse(state.fullscreen.requested.value)
        })

        test("fullscreen requests carry the deck's screen", () => {
            const deck = deckWithFragments([0])
            const state = new PresoPlayerState(false, 1, undefined, undefined, WindowMonitor.Secondary.valueOf())
            let calls: Array<string> = []
            state.fullscreen.attachApplier((on: boolean, monitor: int): void => {
                calls.push(`${on}:${monitor}`)
            })
            press(Key.F, deck, state)
            press(Key.Escape, deck, state)
            // Every transition re-states the screen: an Escape then F round trip
            // must not drift back to the monitor Auto would have guessed.
            Assert.equal(calls.join(","), "true:1,false:1")
        })

        test("digits followed by Enter jump to a slide", () => {
            const deck = deckWithFragments([0, 0, 0, 0])
            const state = freshState()
            press(Key.Number3, deck, state)
            press(Key.Enter, deck, state)
            Assert.equal(state.cursor.value.slideIndex, 2)
        })
    })
}

/** Whether `--screen` turns this value down (it throws, the harness has no throws assertion). */
function rejectedByScreen(value: string): boolean {
    try {
        parseWindowMonitor(value)
        return false
    } catch (e) {
        return true
    }
}

export function testScreenSelection(): void {
    suite("preso screen selection", () => {
        test("--screen values map to monitor selectors", () => {
            Assert.equal(parseWindowMonitor("auto"), WindowMonitor.Auto.valueOf())
            Assert.equal(parseWindowMonitor("primary"), WindowMonitor.Primary.valueOf())
            Assert.equal(parseWindowMonitor("secondary"), WindowMonitor.Secondary.valueOf())
            Assert.equal(parseWindowMonitor("3"), 3)
        })

        test("--screen rejects values that are not a screen", () => {
            Assert.isTrue(rejectedByScreen("tv"))
            Assert.isTrue(rejectedByScreen("-1"))
            Assert.isTrue(rejectedByScreen("1st"))
        })
    })
}

export function main(): void {
    testPresenterKeys()
    testScreenSelection()
}
