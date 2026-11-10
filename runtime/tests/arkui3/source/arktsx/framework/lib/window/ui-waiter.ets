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

import { pointer } from "@koalaui/interop"
import { DispatcherWaiter, WakeupHub, WaitResult } from "arktsx.io"
import { Graphics } from "arktsx.graphics"

export class UIWaiter implements DispatcherWaiter, WakeupHub {
    private peer: pointer
    private sleepingPokers: Set<DispatcherWaiter> = new Set<DispatcherWaiter>()
    private lock: Mutex = new Mutex()
    private woken: boolean = false
    static {
        Graphics.setPlatformAPI()
    }
    constructor(headless?: boolean) {
        this.peer = Graphics.createRedrawerPeer(headless != undefined ? headless : false)
    }

    wait(timeoutUs: int): WaitResult {
        Graphics.checkEvents(this.peer, timeoutUs)
        return WaitResult.WORK
    }

    wakeup(): void {
        Graphics.pokeEvents(this.peer)
    }

    wakeupAll(): void {
        this.wakeAllSleeping()
    }

    markWoken(value: boolean): void {
        this.woken = value
    }

    isWoken(): boolean {
        return this.woken
    }

    private wakeAllSleeping(): void {
        let snapshot: DispatcherWaiter[] = []
        this.lock.lock()
        try {
            snapshot = Array.from(this.sleepingPokers)
            this.sleepingPokers.clear()
        } finally {
            this.lock.unlock()
        }
        for (const poker of snapshot) {
            try {
                poker.markWoken(true)
                poker.wakeup()
            } catch (e) {
                console.error(`[UIWaiter] Failed to wake poker — ${e}`)
            }
        }
    }

    registerSleeping(poker: DispatcherWaiter): void {
        this.lock.lock()
        try {
            this.sleepingPokers.add(poker)
        } finally {
            this.lock.unlock()
        }
    }

    unregisterSleeping(poker: DispatcherWaiter): void {
        this.lock.lock()
        try {
            this.sleepingPokers.delete(poker)
        } finally {
            this.lock.unlock()
        }
    }

    cleanup(): void {
        this.wakeAllSleeping()
    }
}
