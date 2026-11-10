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

/**
 * QaSession — the bridge between qa and one running application.
 *
 * Threading contract (copied from the headless harness / ClickLatency
 * driver): the session is created in onInitApp on the app's dispatcher;
 * every dump read goes through getFrameDataThen with captureSemantics,
 * because reading the semantics tree requires a rendered (validated)
 * memo frame — calling getScreenSemantics() outside a frame callback
 * returns undefined. dumpNow() resolves inside that frame callback's
 * continuation, which is the only zone where the dump is current.
 *
 * There are no wall-clock sleeps anywhere: one dumpNow() = one frame.
 */

import { ApplicationControl, FrameDataOptions, PerfSnapshot } from "arktsx.ui"
import { DirectBuffer, Dispatcher } from "arktsx.io"
import { DumpHandle } from "./dump"
import { WaitOutcome } from "./wait"

/** One auto-wait outcome — recorded by waitFor and by every matcher; the qa/perf feed. */
export interface WaitRecord {
    /** What was waited for — step name or expectation name. */
    step: string
    /** Selector wire JSON. */
    selector: string
    /** Wait state wire string ("attached", "visible", ...). */
    state: string
    framesUsed: int
    ms: int
    outcome: WaitOutcome
}

export class QaSession {
    private readonly control: ApplicationControl
    private readonly dispatcher: Dispatcher
    private readonly waits: WaitRecord[]

    constructor(control: ApplicationControl, dispatcher: Dispatcher) {
        this.control = control
        this.dispatcher = dispatcher
        this.waits = []
    }

    /**
     * Dump of the next rendered frame. Resolves undefined when the frame
     * carries no semantics; rejects never. One call = one frame advance.
     */
    dumpNow(): Promise<DumpHandle | undefined> {
        return new Promise<DumpHandle | undefined>((resolve) => {
            const options: FrameDataOptions = { captureSemantics: true }
            this.control.getFrameDataThen((_frame, semantics) => {
                if (semantics === undefined) {
                    resolve(undefined)
                    return
                }
                resolve(DumpHandle.parse(semantics))
            }, options)
        })
    }

    click(x: int, y: int): void {
        this.control.injectClick(x, y)
    }

    /**
     * PNG of the next rendered frame (same one-call-one-frame contract as
     * dumpNow). toPNG() encodes a fresh buffer per call — it is not a pooled
     * frame buffer — so the resolved value stays valid after the frame ends.
     */
    screenshotPng(): Promise<DirectBuffer> {
        return new Promise<DirectBuffer>((resolve) => {
            const options: FrameDataOptions = { captureSemantics: false }
            this.control.getFrameDataThen((frame, _semantics) => {
                if (frame === undefined) {
                    resolve(new DirectBuffer(0))
                    return
                }
                resolve(frame.toPNG())
            }, options)
        })
    }

    typeText(text: string): void {
        this.control.injectText(text)
    }

    pressKey(key: int, modifiers: int = 0): void {
        this.control.pressKey(key, modifiers)
    }

    scroll(x: int, y: int, deltaX: int, deltaY: int): void {
        this.control.injectScroll(x, y, deltaX, deltaY)
    }

    swipe(x1: int, y1: int, x2: int, y2: int, durationMs: int): void {
        // Fire-and-forget: the follow-up dumpNow() calls observe the frames
        // the swipe produces, which is the synchronization.
        this.control.injectSwipe(x1, y1, x2, y2, durationMs)
    }

    recordWait(record: WaitRecord): void {
        this.waits.push(record)
    }

    /** All wait records so far, oldest first. */
    waitRecords(): WaitRecord[] {
        return this.waits
    }

    /** Total frames spent waiting — the headline qa/perf number. */
    framesWaited(): int {
        let total: int = 0
        for (let i: int = 0; i < this.waits.length; i++) {
            total += this.waits[i].framesUsed
        }
        return total
    }

    /**
     * Current frame-timing snapshot (FPS, phase times, jank, RSS, cold-start,
     * and inc-rt counters when the app was launched with `perf: true`).
     * undefined only when the running app has no perf observer.
     */
    perfSnapshot(): PerfSnapshot | undefined {
        return this.control.getPerfSnapshot()
    }

    /** Request app exit — the only safe exit from a dispatcher callback. */
    requestExit(): void {
        this.control.requestExit()
    }
}
