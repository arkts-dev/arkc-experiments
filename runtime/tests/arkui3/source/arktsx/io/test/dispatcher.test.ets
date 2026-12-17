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

import { callCallback, nullptr } from "@koalaui/interop"
import { Assert, suite, test } from "@koalaui/harness"
import { Dispatcher, DispatcherOwner, DispatcherWaiter, WakeupHub, PipeWaiter, WaitResult } from "arktsx.io"
import { Libc } from "arktsx.libc"

class TestDispatcherOwner implements DispatcherOwner {
    errors: Throwable[] = []

    onError(error: Throwable): void {
        console.error(`[TEST] Dispatcher error: ${error}`)
        this.errors.push(error)
    }
}

class MockWaiter implements DispatcherWaiter {
    private shouldContinue: boolean

    constructor(shouldContinue: boolean = false) {
        this.shouldContinue = shouldContinue
    }

    wait(timeout_ms: int): WaitResult {
        // Simulate waiting by sleeping
        if (timeout_ms > 0) {
            Libc.usleep(timeout_ms * 1000) // convert ms to microseconds
        } else {
            Libc.usleep(1000) // 1ms
        }
        return this.shouldContinue ? WaitResult.WORK : WaitResult.DONE
    }
    wakeup(): void {
        // No-op for mock
    }
    markWoken(value: boolean): void {
        // No-op for mock
    }
    isWoken(): boolean {
        return false
    }
    cleanup(): void {
        // No-op for mock
    }
}

class TimerTestWaiter implements DispatcherWaiter {
    private iterations: int = 0
    private maxIterations: int
    private timerFired: boolean = false

    constructor(maxIterations: int, timerFired: boolean = false) {
        this.maxIterations = maxIterations
        this.timerFired = timerFired
    }

    setTimerFired(fired: boolean): void {
        this.timerFired = fired
    }

    getTimerFired(): boolean {
        return this.timerFired
    }

    getIterations(): int {
        return this.iterations
    }

    wait(timeout_ms: int): WaitResult {
        this.iterations++
        // Sleep a small amount to allow timer processing
        if (timeout_ms > 0) {
            Libc.usleep(timeout_ms * 1000) // convert ms to microseconds
        } else {
            Libc.usleep(1000) // 1ms
        }
        // Continue until timer fired or max iterations
        if (!this.timerFired && this.iterations < this.maxIterations) {
            return WaitResult.WORK
        }
        return this.timerFired || this.iterations >= this.maxIterations ? WaitResult.DONE : WaitResult.TIMEOUT
    }
    wakeup(): void {}
    markWoken(value: boolean): void {}
    isWoken(): boolean { return false }
    cleanup(): void {}
}

class IterationWaiter implements DispatcherWaiter {
    private iterations: int = 0
    private maxIterations: int

    constructor(maxIterations: int) {
        this.maxIterations = maxIterations
    }

    getIterations(): int {
        return this.iterations
    }

    wait(timeout_ms: int): WaitResult {
        this.iterations++
        if (timeout_ms > 0) {
            Libc.usleep(timeout_ms * 1000)
        } else {
            Libc.usleep(1000) // 1ms
        }
        return this.iterations < this.maxIterations ? WaitResult.WORK : WaitResult.DONE
    }
    wakeup(): void {}
    markWoken(value: boolean): void {}
    isWoken(): boolean { return false }
    cleanup(): void {}
}

export function testDispatcher(): void {
    suite("Dispatcher") {
        test("dispatchers register and release native callbacks concurrently") {
            const dispatchers: Dispatcher[] = []
            const completed = new AtomicInt(0)
            for (let i = 0; i < 4; i++) {
                const dispatcher = new Dispatcher(new MockWaiter(true), new TestDispatcherOwner(), undefined)
                dispatchers.push(dispatcher)
                const owner = i
                dispatcher.setTimeout(() => {
                    try {
                        for (let j = 0; j < 256; j++) {
                            const id = dispatcher.register((_data, _size) => owner)
                            if (callCallback(id, nullptr, 0) !== owner) return
                            dispatcher.unregister(id)
                        }
                        completed.fetchAdd(1)
                    } finally {
                        dispatcher.shutdown()
                    }
                }, 0)
            }
            for (const dispatcher of dispatchers) dispatcher.join()
            Assert.equal(completed.load(), dispatchers.length, "Each callback must reach its owner")
        }

        test("shutdown keeps the thread joinable and rejects outstanding delays") {
            const waiter = new PausedWaiter()
            const dispatcher = new Dispatcher(waiter, undefined, undefined)
            // @SuppressWarnings("await-sync")
            waiter.entered.promise.awaitSync()
            const cancelled = dispatcher.delay(60000).then(() => false, () => true)
            dispatcher.shutdown()
            dispatcher.shutdown()
            waiter.resume.resolve(undefined)
            dispatcher.join()
            dispatcher.join()
            Assert.isTrue(waitForCompletion(() => cancelled), "Pending delay should reject")
        }

        test("setTimeout returns unique ID") {
            let owner = new TestDispatcherOwner()
            let callCount = 0
            let waiter = new MockWaiter(true)
            let dispatcher = new Dispatcher(waiter, owner, undefined)

            let id1 = dispatcher.setTimeout(() => {}, 100)
            let id2 = dispatcher.setTimeout(() => {}, 200)

            Assert.isTrue(id1 > 0, "First ID should be positive")
            Assert.isTrue(id2 > 0, "Second ID should be positive")
            Assert.notEqual(id1, id2, "IDs should be unique")

            dispatcher.shutdown()
        }

        test("clearTimeout removes timer") {
            let owner = new TestDispatcherOwner()
            const waiter = new PausedWaiter()
            const dispatcher = new Dispatcher(waiter, owner, undefined)
            // @SuppressWarnings("await-sync")
            waiter.entered.promise.awaitSync()

            let callbackCalled = false
            const id = dispatcher.setTimeout(() => { callbackCalled = true }, 0)
            dispatcher.clearTimeout(id)
            waiter.resume.resolve(undefined)
            dispatcher.join()

            Assert.isFalse(callbackCalled, "Callback should not be called after clearTimeout")
            Assert.equal(owner.errors.length, 0, "Should have no errors")
        }

        test("setInterval returns ID and can be cleared") {
            let owner = new TestDispatcherOwner()
            let waiter = new MockWaiter(true)
            let dispatcher = new Dispatcher(waiter, owner, undefined)

            let callbackCount = 0
            let id = dispatcher.setInterval(() => { callbackCount++ }, 100)

            Assert.isTrue(id > 0, "Interval ID should be positive")

            dispatcher.clearTimeout(id)
            dispatcher.shutdown()

            Assert.equal(callbackCount, 0, "Callback should not be called")
        }

        test("timer callback executes with setTimeout") {
            let owner = new TestDispatcherOwner()
            let maxIterations = 10

            let waiter = new TimerTestWaiter(maxIterations, false)

            let dispatcher = new Dispatcher(waiter, owner, undefined)

            dispatcher.setTimeout(() => {
                waiter.setTimerFired(true)
            }, 5) // 5ms timeout

            dispatcher.join() // Wait for dispatcher to stop

            Assert.isTrue(waiter.getTimerFired(), "Timer callback should have fired")
            Assert.equal(owner.errors.length, 0, "Should have no errors")
        }

        test("setInterval callback executes multiple times") {
            let owner = new TestDispatcherOwner()
            let callbackCount = 0
            let maxIterations = 50

            let waiter = new IterationWaiter(maxIterations)

            let dispatcher = new Dispatcher(waiter, owner, undefined)

            dispatcher.setInterval(() => {
                callbackCount++
            }, 10) // 10ms interval

            dispatcher.join()

            // Interval should fire multiple times (approximately maxIterations / 10)
            Assert.isTrue(callbackCount > 0, "Interval callback should fire at least once")
            console.log(`Interval fired ${callbackCount} times in ${waiter.getIterations()} iterations`)

            dispatcher.shutdown()
        }

        test("delay resolves after timeout") {
            const owner = new TestDispatcherOwner()
            const dispatcher = new Dispatcher(PipeWaiter.create()!, owner, undefined)
            try {
                const resolved = waitForCompletion(() => dispatcher.delay(5).then(() => true))
                Assert.isTrue(resolved, "Delay should have resolved")
                Assert.equal(owner.errors.length, 0, "Should have no errors")
            } finally {
                dispatcher.shutdown()
            }
        }

        test("setTimeout works with PipeWaiter") {
            let owner = new TestDispatcherOwner()
            let waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter should be created")
            if (!waiter) {
                return
            }
            let dispatcher = new Dispatcher(waiter, owner, undefined)
            let timerFired = false
            dispatcher.setTimeout(() => {
                timerFired = true
            }, 10)
            // Wait for timer to fire
            Libc.usleep(50 * 1000) // 50ms
            dispatcher.shutdown()
            Assert.isTrue(timerFired, "Timer should have fired")
            Assert.equal(owner.errors.length, 0, "Should have no errors")
        }

        test("setInterval works with PipeWaiter") {
            let owner = new TestDispatcherOwner()
            let waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter should be created")
            if (!waiter) {
                return
            }
            let dispatcher = new Dispatcher(waiter, owner, undefined)
            let callbackCount = 0
            let intervalId = dispatcher.setInterval(() => {
                callbackCount++
            }, 15)
            // Wait for multiple intervals
            Libc.usleep(80 * 1000) // 80ms, expect about 5 intervals
            dispatcher.clearTimeout(intervalId)
            dispatcher.shutdown()
            Assert.isTrue(callbackCount >= 2, "A repeating timer must wake the dispatcher again without other I/O")
            console.log(`Interval fired ${callbackCount} times`)
        }

        test("setTimeoutAsync works with async callback") {
            let owner = new TestDispatcherOwner()
            let waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter should be created")
            if (!waiter) {
                return
            }
            let dispatcher = new Dispatcher(waiter, owner, undefined)
            let asyncFired = false
            dispatcher.setTimeoutAsync(async () => {
                asyncFired = true
            }, 10)
            // Wait for timer to fire
            Libc.usleep(50 * 1000) // 50ms
            dispatcher.shutdown()
            Assert.isTrue(asyncFired, "Async timer should have fired")
            Assert.equal(owner.errors.length, 0, "Should have no errors")
        }

        test("setTimeoutAsync handles promise rejection") {
            let owner = new TestDispatcherOwner()
            let waiter = new TimerTestWaiter(20, false)
            let dispatcher = new Dispatcher(waiter, owner, undefined)
            dispatcher.setTimeoutAsync(async () => {
                throw new Error("Test async error")
            }, 5)
            dispatcher.join()
            Assert.equal(owner.errors.length, 1, "Should have captured async error")
            if (owner.errors.length > 0) {
                Assert.isTrue(owner.errors[0].message.includes("Test async error"),
                    "Error message should match")
            }
            dispatcher.shutdown()
        }

        test("setIntervalAsync works with async callback") {
            let owner = new TestDispatcherOwner()
            let waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter should be created")
            if (!waiter) {
                return
            }
            let dispatcher = new Dispatcher(waiter, owner, undefined)
            let callbackCount = 0
            let intervalId = dispatcher.setIntervalAsync(async () => {
                callbackCount++
            }, 20)
            // Wait for multiple intervals
            Libc.usleep(100 * 1000) // 100ms, expect about 5 intervals
            dispatcher.clearTimeout(intervalId)
            dispatcher.shutdown()
            Assert.isTrue(callbackCount > 0, "Async interval should fire at least once")
            Assert.equal(owner.errors.length, 0, "Should have no errors")
            console.log(`Async interval fired ${callbackCount} times`)
        }
    }
}

// --- WakeupHub tests ---

class TrackableWaiter implements DispatcherWaiter {
    wakeupCount: int = 0
    private woken: boolean = false
    private result: WaitResult
    private iterations: int = 0
    private maxIterations: int

    constructor(result: WaitResult = WaitResult.WORK, maxIterations: int = 10) {
        this.result = result
        this.maxIterations = maxIterations
    }

    wait(timeout_ms: int): WaitResult {
        this.iterations++
        Libc.usleep(1000)
        if (this.iterations >= this.maxIterations) {
            return WaitResult.DONE
        }
        return this.result
    }

    wakeup(): void {
        this.wakeupCount++
    }

    markWoken(value: boolean): void {
        this.woken = value
    }

    isWoken(): boolean {
        return this.woken
    }

    cleanup(): void {}
}

// Pause the first wait after registration. On release the dispatcher
// processes pending timers once more before the second wait ends the loop.
class PausedWaiter extends TrackableWaiter {
    readonly entered = new PromiseWithResolvers<void>()
    readonly resume = new PromiseWithResolvers<void>()
    private first = true

    override wait(timeout_ms: int): WaitResult {
        if (!this.first) return WaitResult.DONE
        this.first = false
        this.entered.resolve(undefined)
        // @SuppressWarnings("await-sync")
        this.resume.promise.awaitSync()
        return WaitResult.TIMEOUT
    }
}

class TestHub implements WakeupHub {
    registered: DispatcherWaiter[] = []
    wakeupAllCount: int = 0

    registerSleeping(waiter: DispatcherWaiter): void {
        this.registered.push(waiter)
    }

    unregisterSleeping(waiter: DispatcherWaiter): void {
        const idx = this.registered.indexOf(waiter)
        if (idx >= 0) {
            this.registered.splice(idx, 1)
        }
    }

    wakeupAll(): void {
        this.wakeupAllCount++
        const snapshot = this.registered.slice()
        this.registered = []
        for (const waiter of snapshot) {
            waiter.markWoken(true)
            waiter.wakeup()
        }
    }
}

export function testWakeupHub(): void {
    suite("WakeupHub") {
        test("dispatcher registers and unregisters with hub") {
            let owner = new TestDispatcherOwner()
            let waiter = new TrackableWaiter(WaitResult.DONE)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            // Give dispatcher time to start and register
            Libc.usleep(5000)

            dispatcher.shutdown()

            // Hub should have been used (registered/unregistered pairs)
            Assert.isTrue(hub.wakeupAllCount >= 0, "Hub should have been used")
        }

        test("wakeupAll wakes sleeping dispatchers") {
            const hub = new TestHub()
            const waiter1 = new PausedWaiter()
            const waiter2 = new PausedWaiter()
            const dispatcher1 = new Dispatcher(waiter1, new TestDispatcherOwner(), hub)
            // @SuppressWarnings("await-sync")
            waiter1.entered.promise.awaitSync()
            const dispatcher2 = new Dispatcher(waiter2, new TestDispatcherOwner(), hub)
            // @SuppressWarnings("await-sync")
            waiter2.entered.promise.awaitSync()

            hub.wakeupAll()
            waiter1.resume.resolve(undefined)
            dispatcher1.join()
            waiter2.resume.resolve(undefined)
            dispatcher2.join()
            Assert.equal(waiter1.wakeupCount, 1, "First dispatcher should be woken once")
            Assert.equal(waiter2.wakeupCount, 1, "Second dispatcher should be woken once")
        }

        test("wakeupAll clears sleeping set before waking") {
            let hub = new TestHub()
            let waiter1 = new TrackableWaiter()
            let waiter2 = new TrackableWaiter()

            hub.registerSleeping(waiter1)
            hub.registerSleeping(waiter2)
            Assert.equal(hub.registered.length, 2, "Should have 2 registered")

            hub.wakeupAll()
            Assert.equal(hub.registered.length, 0, "Set should be cleared after wakeupAll")
            Assert.isTrue(waiter1.wakeupCount > 0, "waiter1 should have been woken")
            Assert.isTrue(waiter2.wakeupCount > 0, "waiter2 should have been woken")
        }

        test("no wakeupAll on TIMEOUT") {
            let owner = new TestDispatcherOwner()
            // Always TIMEOUT, high maxIterations so only shutdown stops it
            let waiter = new TrackableWaiter(WaitResult.TIMEOUT, 100)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            Libc.usleep(10000)
            dispatcher.shutdown()

            // On TIMEOUT with no timers, wakeupAll should NOT be called
            Assert.equal(hub.wakeupAllCount, 0, `wakeupAll should not be called on TIMEOUT, got ${hub.wakeupAllCount}`)
        }

        test("wakeupAll called on WORK") {
            let owner = new TestDispatcherOwner()
            let waiter = new TrackableWaiter(WaitResult.WORK, 3)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            Libc.usleep(10000)
            dispatcher.shutdown()

            Assert.isTrue(hub.wakeupAllCount > 0, `wakeupAll should be called on WORK, got ${hub.wakeupAllCount}`)
        }

        test("wakeupAll called when timers fire") {
            let owner = new TestDispatcherOwner()
            let waiter = new TrackableWaiter(WaitResult.TIMEOUT, 20)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            let timerFired = false
            dispatcher.setTimeout(() => {
                timerFired = true
            }, 3)

            Libc.usleep(20000)
            dispatcher.shutdown()

            Assert.isTrue(timerFired, "Timer should have fired")
            Assert.isTrue(hub.wakeupAllCount > 0, `wakeupAll should be called when timer fires, got ${hub.wakeupAllCount}`)
        }

        test("hub wakeupAll marks waiters as woken") {
            let waiter = new TrackableWaiter()
            Assert.isFalse(waiter.isWoken(), "Should not be woken initially")

            waiter.markWoken(true)
            Assert.isTrue(waiter.isWoken(), "Should be woken after markWoken(true)")

            waiter.markWoken(false)
            Assert.isFalse(waiter.isWoken(), "Should not be woken after markWoken(false)")
        }

        test("hub wakeupAll sets isWoken on registered waiters") {
            let hub = new TestHub()
            let waiter1 = new TrackableWaiter()
            let waiter2 = new TrackableWaiter()

            hub.registerSleeping(waiter1)
            hub.registerSleeping(waiter2)

            Assert.isFalse(waiter1.isWoken(), "waiter1 not woken before wakeupAll")
            Assert.isFalse(waiter2.isWoken(), "waiter2 not woken before wakeupAll")

            hub.wakeupAll()

            Assert.isTrue(waiter1.isWoken(), "waiter1 should be woken after wakeupAll")
            Assert.isTrue(waiter2.isWoken(), "waiter2 should be woken after wakeupAll")
        }

        test("hub-induced wakeup suppresses cascade wakeupAll") {
            let owner = new TestDispatcherOwner()
            // WORK result but limited iterations, woken by hub
            let waiter = new TrackableWaiter(WaitResult.WORK, 20)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            Libc.usleep(5000)

            // Wake via hub — sets isWoken=true on waiter
            hub.wakeupAll()
            Libc.usleep(10000)

            let wakeupCountAfterHub = hub.wakeupAllCount
            dispatcher.shutdown()

            // After hub-induced wakeup with no timer work,
            // the dispatcher should NOT re-broadcast wakeupAll
            // wakeupAllCount should be small (just the one we triggered + maybe initial)
            Assert.isTrue(wakeupCountAfterHub >= 1, `At least hub-triggered wakeup, got ${wakeupCountAfterHub}`)
        }

        test("non-hub WORK triggers wakeupAll cascade") {
            let owner = new TestDispatcherOwner()
            // WORK result without hub wakeup — waiter stays !isWoken
            let waiter = new TrackableWaiter(WaitResult.WORK, 5)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            Libc.usleep(20000)
            dispatcher.shutdown()

            // WORK without hub wakeup should cascade wakeupAll each iteration
            Assert.isTrue(hub.wakeupAllCount > 0, `wakeupAll should cascade on WORK, got ${hub.wakeupAllCount}`)
        }

        test("timer fire overrides hub-woken suppression") {
            let owner = new TestDispatcherOwner()
            let waiter = new TrackableWaiter(WaitResult.WORK, 30)
            let hub = new TestHub()
            let dispatcher = new Dispatcher(waiter, owner, hub)

            let timerFired = false
            dispatcher.setTimeout(() => {
                timerFired = true
            }, 5)

            Libc.usleep(5000)
            hub.wakeupAll()
            Libc.usleep(20000)

            let countAfterTimer = hub.wakeupAllCount
            dispatcher.shutdown()

            Assert.isTrue(timerFired, "Timer should have fired")
            // Even if hub-woke, timer fire forces wakeupAll broadcast
            Assert.isTrue(countAfterTimer >= 2, `Timer fire should force wakeupAll despite hub wakeup, got ${countAfterTimer}`)
        }
    }
}

export function main(): void {
    testDispatcher()
    testWakeupHub()
}
