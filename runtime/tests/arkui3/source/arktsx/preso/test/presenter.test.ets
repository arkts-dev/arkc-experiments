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
import { memo } from "arkui.incremental.runtime.annotations"
import { initCurrentStateManager } from "arkui.incremental.runtime"
import { PresoSlide, slideOf } from "../lib/deck"
import {
    formatElapsed,
    nextSlideIndex,
    presenterNotes,
    presenterNotesLanguage,
    PresenterConsoleState,
    PresenterTimer,
} from "../lib/presenter"

@memo
function EmptyContent(): void {
}

/** A clock the timer reads instead of the wall clock, so elapsed time is deterministic. */
class FakeClock {
    now: long = 0

    read(): long {
        return this.now
    }

    advance(ms: long): void {
        this.now = this.now + ms
    }
}

function freshTimer(clock: FakeClock): PresenterTimer {
    initCurrentStateManager(true)
    return new PresenterTimer((): long => clock.read())
}

function slideWithNotes(notes: string, notesByLanguage?: Record<string, string>): PresoSlide {
    return slideOf("s", "Slide", EmptyContent, 0, notes, notesByLanguage)
}

export function main(): void {
    suite("preso presenter console", () => {
        test("formatElapsed renders mm:ss and h:mm:ss", () => {
            Assert.equal(formatElapsed(0), "00:00")
            Assert.equal(formatElapsed(59), "00:59")
            Assert.equal(formatElapsed(60), "01:00")
            Assert.equal(formatElapsed(65), "01:05")
            Assert.equal(formatElapsed(600), "10:00")
            Assert.equal(formatElapsed(3600), "1:00:00")
            Assert.equal(formatElapsed(3661), "1:01:01")
            Assert.equal(formatElapsed(-5), "00:00")
        })

        test("the notes-language toggle starts off, and S flips it", () => {
            initCurrentStateManager(true)
            const state = new PresenterConsoleState()
            Assert.isFalse(state.chineseNotes.value, "Chinese notes are off by default")
            state.toggleNotesLanguage()
            Assert.isTrue(state.chineseNotes.value)
            state.toggleNotesLanguage()
            Assert.isFalse(state.chineseNotes.value, "and the toggle is symmetric")
        })

        test("presenterNotesLanguage is Chinese only when toggled on", () => {
            // Off: English, or the deck's own non-Chinese language.
            Assert.equal(presenterNotesLanguage(false), "en")
            Assert.equal(presenterNotesLanguage(false, ""), "en")
            Assert.equal(presenterNotesLanguage(false, "en"), "en")
            Assert.equal(presenterNotesLanguage(false, "fr"), "fr")
            // A Chinese deck still opens on the other language — the flag drives
            // narration, the toggle drives this panel.
            Assert.equal(presenterNotesLanguage(false, "zh"), "en")
            // On: Chinese, whatever the deck was started in.
            Assert.equal(presenterNotesLanguage(true), "zh")
            Assert.equal(presenterNotesLanguage(true, "en"), "zh")
            Assert.equal(presenterNotesLanguage(true, "ru"), "zh")
        })

        test("nextSlideIndex returns the successor or -1 at the last slide", () => {
            Assert.equal(nextSlideIndex(0, 5), 1)
            Assert.equal(nextSlideIndex(3, 5), 4)
            Assert.equal(nextSlideIndex(4, 5), -1)
            Assert.equal(nextSlideIndex(0, 1), -1)
        })

        test("presenterNotes prefers the localized entry and falls back to notes", () => {
            const plain = slideWithNotes("hello")
            Assert.equal(presenterNotes(plain), "hello")
            Assert.equal(presenterNotes(plain, "zh"), "hello")

            const localizedNotes: Record<string, string> = { "zh": "你好", "en": "hello" }
            const localized = slideWithNotes("default", localizedNotes)
            Assert.equal(presenterNotes(localized, "zh"), "你好")
            Assert.equal(presenterNotes(localized, "en"), "hello")
            Assert.equal(presenterNotes(localized, "ru"), "default")

            const empty = slideWithNotes("")
            Assert.equal(presenterNotes(empty), "")
        })

        test("timer counts elapsed whole seconds from the injected clock", () => {
            const clock = new FakeClock()
            const timer = freshTimer(clock)
            Assert.equal(timer.elapsedSeconds.value, 0)
            Assert.isFalse(timer.hasStarted)
            Assert.isFalse(timer.isRunning)

            timer.start()
            Assert.isTrue(timer.hasStarted)
            Assert.isTrue(timer.isRunning)
            // Sub-second progress floors to zero.
            clock.advance(500)
            timer.tick()
            Assert.equal(timer.elapsedSeconds.value, 0)
            clock.advance(500)
            timer.tick()
            Assert.equal(timer.elapsedSeconds.value, 1)
            clock.advance(4000)
            timer.tick()
            Assert.equal(timer.elapsedSeconds.value, 5)
        })

        test("pause banks elapsed time and resume continues from it", () => {
            const clock = new FakeClock()
            const timer = freshTimer(clock)
            timer.start()
            clock.advance(3000)
            timer.pause()
            Assert.equal(timer.elapsedSeconds.value, 3)
            Assert.isFalse(timer.isRunning)
            // Time passing while paused does not accrue.
            clock.advance(10000)
            timer.tick()
            Assert.equal(timer.elapsedSeconds.value, 3)
            timer.start()
            clock.advance(2000)
            timer.tick()
            Assert.equal(timer.elapsedSeconds.value, 5)
        })

        test("stop banks without clearing; reset clears to zero", () => {
            const clock = new FakeClock()
            const timer = freshTimer(clock)
            timer.start()
            clock.advance(4000)
            timer.stop()
            Assert.equal(timer.elapsedSeconds.value, 4)
            Assert.isFalse(timer.isRunning)
            timer.reset()
            Assert.equal(timer.elapsedSeconds.value, 0)
            Assert.isTrue(timer.hasStarted)
        })

        test("toggle flips running state and start is a no-op while running", () => {
            const clock = new FakeClock()
            const timer = freshTimer(clock)
            timer.toggle()
            Assert.isTrue(timer.isRunning)
            timer.start() // no-op — must not re-zero the wall-clock anchor
            clock.advance(1000)
            timer.toggle()
            Assert.equal(timer.elapsedSeconds.value, 1)
            Assert.isFalse(timer.isRunning)
        })

        test("console auto-starts the timer on first open and close does not stop it", () => {
            initCurrentStateManager(true)
            const console = new PresenterConsoleState()
            Assert.isFalse(console.timer.hasStarted)
            console.toggle()
            Assert.isTrue(console.open.value)
            Assert.isTrue(console.timer.hasStarted)
            Assert.isTrue(console.timer.isRunning)
            console.close()
            Assert.isFalse(console.open.value)
            Assert.isTrue(console.timer.isRunning)
        })
    })
}
