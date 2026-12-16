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

import { Coroutine } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";

import { wrapCallback, disposeCallback, CallbackType } from "@koalaui/interop"
import { Libc } from "arktsx.libc"

export interface DispatcherOwner {
    onError(error: Error): void
}

export enum WaitResult {
    TIMEOUT,  // No external event, just timed out
    WORK,     // External event/data arrived
    DONE      // Should stop
}

export interface DispatcherWaiter {
    /** Wait for up to timeout_ms milliseconds, returning the wake reason */
    wait(timeout_ms: int): WaitResult
    /** Wake up the waiter if it's currently waiting */
    wakeup(): void
    /** Clean up resources */
    cleanup(): void
    /** Mark/check whether this wakeup came from the hub (to prevent cascade) */
    markWoken(value: boolean): void
    isWoken(): boolean
}

export interface WakeupHub {
    /** Called before the dispatcher goes to sleep */
    registerSleeping(waiter: DispatcherWaiter): void
    /** Called after the dispatcher wakes up */
    unregisterSleeping(waiter: DispatcherWaiter): void
    /** Wake all currently sleeping dispatchers */
    wakeupAll(): void
}

interface TimerEntry {
    id: int
    callback: () => void
    expiration: long  // microseconds since epoch
    interval: long    // microseconds, 0 for one-shot
    // @SuppressWarnings("optional-interface-property")
    resolve?: (value: undefined) => void
    // @SuppressWarnings("optional-interface-property")
    reject?: (error: Error) => void
}

export class Dispatcher {
    static readonly debug: boolean = false
    private worker: EAWorker
    private job: Promise<void> | undefined = undefined
    private stop = false
    private waiter: DispatcherWaiter
    private pending = new Set<int>()
    private owner: DispatcherOwner | undefined = undefined
    private nextTimerId: int = 0
    private timers: Map<int, TimerEntry> = new Map<int, TimerEntry>()
    private mutex: Mutex = new Mutex()
    private hub: WakeupHub | undefined
    private nextTimeout: int = -1

    constructor(waiter: DispatcherWaiter, owner: DispatcherOwner | undefined, hub: WakeupHub | undefined) {
        this.waiter = waiter
        this.owner = owner
        this.hub = hub
        this.worker = new EAWorker("Dispatcher")
        this.worker.start()
        this.job = this.worker.run<void>(() => this.run())
    }

    wakeup(): void {
        this.waiter.wakeup()
    }

    shutdown(): void {
        if (Dispatcher.debug) {
            console.error(`[DISPATCHER] shutdown() called, stop=${this.stop}, pending=${this.pending.size}`)
        }
        let alreadyStopped = false
        let pendingIds: int[] = []
        let timers: TimerEntry[] = []
        this.mutex.lock()
        try {
            if (this.stop) {
                alreadyStopped = true
            } else {
                this.stop = true
                this.waiter.wakeup()
                pendingIds = Array.from(this.pending)
                this.pending.clear()
                timers = Array.from(this.timers.values())
                this.timers.clear()
            }
        } finally {
            this.mutex.unlock()
        }
        if (alreadyStopped) {
            this.join(false)
            return
        }
        for (const id of pendingIds) {
            disposeCallback(id)
        }
        for (const timer of timers) {
            if (timer.reject !== undefined) {
                timer.reject!(new Error("Dispatcher shutdown"))
            }
        }
        this.join(false)
        // TODO: this.worker.terminate()
    }

    join(waitFinish: boolean = true): void {
        if (this.job === undefined) {
            return
        }
        // @SuppressWarnings("await-sync")
        if (waitFinish) this.job!.awaitSync();
        this.job = undefined;
        if (waitFinish) this.worker.quit();
    }

    register(callback: CallbackType): int {
        this.mutex.lock()
        try {
            const result = wrapCallback(callback, false)
            this.pending.add(result)
            return result
        } finally {
            this.mutex.unlock()
        }
    }

    unregister(id: int): void {
        this.mutex.lock()
        try {
            if (!this.pending.has(id)) {
                // Already removed (maybe by shutdown)
                return
            }
            disposeCallback(id)
            this.pending.delete(id)
        } finally {
            this.mutex.unlock()
        }
    }

    setTimeout(callback: () => void, delay_ms: int): int {
        return this.addTimer(callback, delay_ms, 0)
    }

    setTimeoutAsync(callback: () => Promise<void>, delay_ms: int): int {
        const wrapped = () => {
            try {
                callback().catch((e: Error) => {
                    if (Dispatcher.debug) console.error(`[DISPATCHER] async timer callback error ${e}: ${e.stack}`)
                    this.owner?.onError(e)
                })
            } catch (e) {
                if (Dispatcher.debug) console.error(`[DISPATCHER] sync timer callback error ${e}: ${e.stack}`)
                this.owner?.onError(e)
            }
        }
        return this.addTimer(wrapped, delay_ms, 0)
    }

    setInterval(callback: () => void, interval_ms: int): int {
        return this.addTimer(callback, interval_ms, interval_ms)
    }

    setIntervalAsync(callback: () => Promise<void>, interval_ms: int): int {
        const wrapped = () => {
            try {
                callback().catch((e: Error) => {
                    if (Dispatcher.debug) console.error(`[DISPATCHER] async timer callback error ${e}: ${e.stack}`)
                    this.owner?.onError(e)
                })
            } catch (e) {
                if (Dispatcher.debug) console.error(`[DISPATCHER] sync timer callback error ${e}: ${e.stack}`)
                this.owner?.onError(e)
            }
        }
        return this.addTimer(wrapped, interval_ms, interval_ms)
    }

    clearInterval(id: int): void {
        this.clearTimeout(id)
    }

    clearTimeout(id: int): void {
        let timer: TimerEntry | undefined = undefined
        this.mutex.lock()
        try {
            timer = this.timers.get(id)
            // @SuppressWarnings("implicit-truthiness")
            if (timer) {
                if (Dispatcher.debug) console.log(`[DISPATCHER] clearTimeout id=${id}`)
                this.timers.delete(id)
            }
        } finally {
            this.mutex.unlock()
        }
        // @SuppressWarnings("implicit-truthiness")
        if (timer && timer.reject !== undefined) {
            // If this is a delay timer with reject function, reject the promise
            timer.reject!(new Error("Timer cancelled"))
        }
    }

    delay(ms: int): Promise<void> {
        return new Promise<void>((resolve: (value: undefined) => void, reject) => {
            this.addTimer(() => {}, ms, 0, () => resolve(undefined), reject)
        })
    }

    private addTimer(
        callback: () => void,
        delay_ms: int,
        interval_ms: int = 0,
        resolve?: (value: undefined) => void,
        reject?: (error: Error) => void
    ): int {
        this.mutex.lock()
        try {
            const id = ++this.nextTimerId
            const now = Libc.gettimeofday_us()
            const delay = delay_ms.toLong() * 1000
            const expiration = now + delay
            const interval = interval_ms.toLong() * 1000
            this.timers.set(id, { id, callback, expiration, interval, resolve, reject })
            if (Dispatcher.debug) console.log(`[DISPATCHER] addTimer id=${id} delay=${delay_ms}ms expiration=${expiration} now=${now}`)
            this.waiter.wakeup()
            return id
        } finally {
            this.mutex.unlock()
        }
    }

    private processTimers(): boolean {
        let unlocked = false
        this.mutex.lock()
        try {
            if (this.timers.size === 0) {
                this.nextTimeout = -1
                this.mutex.unlock()
                unlocked = true
                return false
            }
            const now = Libc.gettimeofday_us()
            this.nextTimeout = -1
            const expiredCallbacks: (() => void)[] = []
            const expiredResolves: ((value: undefined) => void)[] = []
            for (const timer of this.timers.values()) {
                if (timer.expiration <= now) {
                    if (timer.resolve !== undefined) {
                        expiredResolves.push(timer.resolve!)
                    } else {
                        expiredCallbacks.push(timer.callback)
                    }
                    if (timer.interval > 0) {
                        timer.expiration = now + timer.interval
                    } else {
                        this.timers.delete(timer.id)
                        continue
                    }
                }
                // A rescheduled interval also limits the next blocking wait.
                const timeout = ((timer.expiration - now + 999) / 1000).toInt()
                if (this.nextTimeout === -1 || timeout < this.nextTimeout) {
                    this.nextTimeout = timeout
                }
            }
            this.mutex.unlock()
            unlocked = true

            if (expiredCallbacks.length > 0) {
                if (Dispatcher.debug) console.log(`[DISPATCHER] firing ${expiredCallbacks.length} timer callbacks, now=${now}`)
            }
            for (const resolve of expiredResolves) {
                try {
                    resolve(undefined)
                } catch (e) {
                    if (Dispatcher.debug) console.error(`[DISPATCHER] timer resolve error ${e}: ${e.stack}`)
                    this.owner?.onError(e)
                }
            }
            for (const callback of expiredCallbacks) {
                try {
                    callback()
                } catch (e) {
                    if (Dispatcher.debug) console.error(`[DISPATCHER] timer callback error ${e}: ${e.stack}`)
                    this.owner?.onError(e)
                }
            }

            return expiredCallbacks.length > 0 || expiredResolves.length > 0
        } finally {
            if (!unlocked) {
                this.mutex.unlock()
            }
        }
    }

    run(): void {
        if (Dispatcher.debug) console.log(`[DISPATCHER] starting on worker ${CoroutineExtras.getWorkerId()}`)
        try {
            let iterCount = 0
            while (!this.stop) {
                const timersFired = this.processTimers()
                const nextTs = this.nextTimeout
                // Yield before blocking: a delay() timer resolved above made its
                // awaiting coroutine runnable (and that coroutine may enqueue the
                // next timer + wakeup). Without this yield the loop would fall
                // straight into waiter.wait(-1) → poll(1000), stalling delay()
                // resumes by a full second — observed as ~1 frame/s playback.
                Coroutine.Schedule()
                this.hub?.registerSleeping(this.waiter)
                if (timersFired) {
                    if (Dispatcher.debug) console.error(`[DISPATCHER] firing ${timersFired} timer callbacks, now=${nextTs}`)
                }
                const waitResult = this.waiter.wait(this.nextTimeout >= 0 ? this.nextTimeout : -1)
                this.hub?.unregisterSleeping(this.waiter)
                const wasHubWoken = this.waiter.isWoken()
                this.waiter.markWoken(false)
                Coroutine.Schedule()
                // Don't re-broadcast if this was a hub-induced wakeup with no timer work.
                // If timers fired (real work like encoding+send callbacks), always broadcast
                // so other Dispatchers can process the resulting I/O.
                if (timersFired || (!wasHubWoken && waitResult !== WaitResult.TIMEOUT)) {
                    this.hub?.wakeupAll()
                }
                this.stop |= waitResult === WaitResult.DONE
                iterCount++
            }
        } catch (e) {
            if (Dispatcher.debug) console.error(`[DISPATCHER] error ${e}: ${e.stack}`)
            this.owner?.onError(e)
        }
    }
}
