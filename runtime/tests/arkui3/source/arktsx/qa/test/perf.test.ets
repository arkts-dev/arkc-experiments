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
import { Libc } from "arktsx.libc"
import {
    FrameTimingObserver,
    parseRuntimeProfilerReport,
    percentileUs,
    perfSnapshotToJson,
    perfSnapshotToJsonElement,
} from "arktsx.ui"
import { checkPerfBudget, PerfBudget } from "arktsx.qa"

export function main(): void {
    suite("qa perf", () => {
        test("percentileUs handles empty, single and sorted sets", () => {
            const empty: long[] = []
            const zero: long = 0
            Assert.equal(percentileUs(empty, 0.5.toDouble()), zero)

            const single: long[] = [42]
            const fortyTwo: long = 42
            Assert.equal(percentileUs(single, 0.5.toDouble()), fortyTwo)

            const spread: long[] = [1, 2, 3, 4, 5]
            const three: long = 3
            const five: long = 5
            Assert.equal(percentileUs(spread, 0.5.toDouble()), three)
            Assert.equal(percentileUs(spread, 0.99.toDouble()), five)
        })

        test("observer aggregates fps, phase stats and the raw series", () => {
            const observer = new FrameTimingObserver(64, 16667)
            const base = Libc.gettimeofday_us()
            for (let i: int = 1; i <= 10; i++) {
                observer.recordFrame(base + i * 1000, 100, 200, 300)
            }
            const snapshot = observer.snapshot()

            const ten: long = 10
            Assert.equal(snapshot.frameCount, ten, "records 10 frames")
            Assert.isTrue(Math.abs(snapshot.fps - 1000.0) < 0.01, "fps ~1000 for 1ms frames")

            const frameMs: long = 1000
            const updateMs: long = 100
            const recomputeMs: long = 200
            const drawMs: long = 300
            const zero: long = 0
            Assert.equal(snapshot.frameTimeUs.p50Us, frameMs, "p50 frame time is the 1ms interval")
            Assert.equal(snapshot.frameTimeUs.maxUs, frameMs, "worst frame is the 1ms interval")
            Assert.equal(snapshot.updateUs.p50Us, updateMs, "update phase")
            Assert.equal(snapshot.recomputeUs.p50Us, recomputeMs, "recompute phase")
            Assert.equal(snapshot.drawUs.maxUs, drawMs, "draw phase worst")
            Assert.isTrue(snapshot.coldStartUs >= 0, "cold start is non-negative after first frame")

            // the frame series is the timeline for localizing a jank
            Assert.equal(snapshot.frames.length, 10, "series exposes all recorded frames")
            Assert.equal(snapshot.frames[0].totalUs, zero, "first frame total is 0")
            Assert.equal(snapshot.frames[9].recomputeUs, recomputeMs, "series carries per-frame phases")
        })

        test("jank counts frames over the budget", () => {
            const observer = new FrameTimingObserver(64, 16667)
            const base = Libc.gettimeofday_us()
            observer.recordFrame(base, 100, 100, 100)
            observer.recordFrame(base + 50000, 100, 100, 100)

            const one: long = 1
            Assert.equal(observer.snapshot().jankCount, one, "a 50ms gap is one jank frame")
        })

        test("cold start is zero until the first frame", () => {
            const observer = new FrameTimingObserver(64, 16667)
            const zero: long = 0
            Assert.equal(observer.snapshot().coldStartUs, zero)

            const base = Libc.gettimeofday_us()
            observer.recordFrame(base + 1000, 100, 100, 100)
            Assert.isTrue(observer.snapshot().coldStartUs >= 0)
        })

        test("parseRuntimeProfilerReport reads counters and phase max times", () => {
            const report = "0; scopes: 1/1; states: 3/4/5\n" +
                "invalidations: 7\n" +
                "modified states: 3/10 + 2\n" +
                "update states (mks): 100 / 200\n" +
                "build root node (mks): 150 / 300\n" +
                "layout view (mks): 80 / 160\n" +
                "draw view (mks): 40 / 80\n" +
                "computes: 9\n" +
                "builds: 10\n" +
                "nodes: 20\n" +
                "realDraws: 11\n" +
                "cachedDraws: 2\n" +
                "measures: 12\n" +
                "layouts: 13\n" +
                "FPS: 60\n"
            const stats = parseRuntimeProfilerReport(report)
            const seven: long = 7
            const nine: long = 9
            const ten: long = 10
            const twenty: long = 20
            const eleven: long = 11
            const two: long = 2
            const twelve: long = 12
            const thirteen: long = 13
            Assert.equal(stats.invalidations, seven)
            Assert.equal(stats.computes, nine)
            Assert.equal(stats.builds, ten)
            Assert.equal(stats.nodes, twenty)
            Assert.equal(stats.realDraws, eleven)
            Assert.equal(stats.cachedDraws, two)
            Assert.equal(stats.measures, twelve)
            Assert.equal(stats.layouts, thirteen)
            Assert.isTrue(Math.abs(stats.profilerFps - 60.0) < 0.001)

            const hundred: long = 100
            const hundredFifty: long = 150
            const eighty: long = 80
            const forty: long = 40
            Assert.equal(stats.updateMaxUs, hundred)
            Assert.equal(stats.buildMaxUs, hundredFifty)
            Assert.equal(stats.layoutMaxUs, eighty)
            Assert.equal(stats.drawMaxUs, forty)
        })

        test("perfSnapshotToJson serializes phases and the frame series", () => {
            const observer = new FrameTimingObserver(16, 16667)
            const base = Libc.gettimeofday_us()
            observer.recordFrame(base, 100, 200, 300)
            observer.recordFrame(base + 1000, 100, 200, 300)

            const el = JSON.parseJsonElement(perfSnapshotToJson(observer.snapshot()))
            Assert.isTrue(el.tryGetElement("frameCount") !== undefined)
            Assert.isTrue(el.tryGetElement("fps") !== undefined)
            Assert.isTrue(el.tryGetElement("frameTimeUs") !== undefined)
            Assert.isTrue(el.tryGetElement("recomputeUs") !== undefined)
            Assert.isTrue(el.tryGetElement("runtimeProfiler") !== undefined)
            Assert.isTrue(el.tryGetElement("frames") !== undefined)
        })

        test("perfSnapshotToJsonElement can drop the frame series", () => {
            const observer = new FrameTimingObserver(16, 16667)
            const base = Libc.gettimeofday_us()
            observer.recordFrame(base, 100, 200, 300)

            const withoutFrames = perfSnapshotToJsonElement(observer.snapshot(), false)
            Assert.isTrue(withoutFrames.tryGetElement("frames") === undefined, "frames dropped on request")
            Assert.isTrue(withoutFrames.tryGetElement("frameTimeUs") !== undefined, "aggregates stay")

            const withFrames = perfSnapshotToJsonElement(observer.snapshot(), true)
            Assert.isTrue(withFrames.tryGetElement("frames") !== undefined, "frames present by default")
        })

        test("enable(false) stops recording and reset clears the ring", () => {
            const observer = new FrameTimingObserver(16, 16667)
            const base = Libc.gettimeofday_us()
            observer.recordFrame(base, 100, 100, 100)
            observer.enable(false)
            observer.recordFrame(base + 1000, 100, 100, 100)
            const one: long = 1
            Assert.equal(observer.snapshot().frameCount, one, "a disabled observer records nothing")

            observer.enable(true)
            observer.reset()
            const zero: long = 0
            Assert.equal(observer.snapshot().frameCount, zero, "reset clears the recorded series")
            Assert.equal(observer.snapshot().frames.length, 0, "reset empties the ring")
        })

        test("checkPerfBudget reports only violated limits", () => {
            const observer = new FrameTimingObserver(16, 16667)
            const base = Libc.gettimeofday_us()
            observer.recordFrame(base, 100, 100, 100)
            observer.recordFrame(base + 50000, 100, 100, 100)
            const snapshot = observer.snapshot()

            const passing: PerfBudget = { maxJankCount: 100, minFps: 0.0 }
            Assert.equal(checkPerfBudget(snapshot, passing).length, 0)

            const zero: long = 0
            const jankBudget: PerfBudget = { maxJankCount: zero }
            const jankViolation = checkPerfBudget(snapshot, jankBudget)
            Assert.equal(jankViolation.length, 1)
            Assert.isTrue(jankViolation[0].indexOf("jank") >= 0)

            const fpsBudget: PerfBudget = { minFps: 100000.0 }
            const fpsViolation = checkPerfBudget(snapshot, fpsBudget)
            Assert.equal(fpsViolation.length, 1)
            Assert.isTrue(fpsViolation[0].indexOf("fps") >= 0)
        })
    })
}
