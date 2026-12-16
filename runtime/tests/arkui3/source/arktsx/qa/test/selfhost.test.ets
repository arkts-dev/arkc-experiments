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

import { memo } from 'arkui.incremental.runtime.annotations'
import { remember, rememberMutableState } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    Button,
    Column,
    RunApplication,
    Text,
    UseTestId,
    indents,
} from "arktsx.ui"
import { Assert } from "@koalaui/harness"
import {
    QaExpectError,
    QaSession,
    QaWaitError,
    Locator,
    byTestId,
    expect,
    waitFor,
} from "arktsx.qa"
import { WaitOutcome } from "../lib/wait"

/**
 * Self-hosting: a real headless app driven entirely through the qa API —
 * expect() matchers, Locator interactions, waitFor with frame budgets.
 * The success path, a deliberate expectation failure and a wait timeout
 * all run inside one app session.
 *
 * Like the framework headless tests, this takes over the process event
 * loop via RunApplication (it therefore cannot share a suite with
 * waitForCompletion-based tests); results are verified with Assert after the
 * app exits and a failed check throws so the generated suite fails.
 */

@memo
export function QaSelfhostApp(_context: ApplicationContext): void {
    const count = rememberMutableState(0)

    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 8,
        padding: indents(20, 20),
    }) {
        Text(`Count: ${count.value}`, undefined, () => {
            UseTestId("counter-label")
        })
        Button({ text: "Inc", onClick: () => { count.value = count.value + 1 } }, () => {
            UseTestId("inc-button")
        })
    }
}

/** Fields captured by the driver, verified after the app exits. */
class SelfhostOutcome {
    finished: boolean = false
    error: string = ""
    stepsFailed: int = 0
    // deliberate toHaveText("Count: 999") failure
    wrongErrorType: boolean = false
    failedExpectation: string = ""
    failedActual: string = ""
    failedExpected: string = ""
    failedSelector: string = ""
    failedMatches: string = ""
    // deliberate waitFor(byTestId("nope")) timeout
    waitErrorSeen: boolean = false
    timeoutOutcome: WaitOutcome = WaitOutcome.Satisfied
    timeoutFramesUsed: int = -1
    // wait feed
    recordCount: int = 0
    framesWaited: int = 0
    // perf self-introspection (the observer must have recorded this run)
    perfFrameCount: long = 0
    perfFps: double = -1.0
    perfFramesLen: int = 0
    perfReportLen: int = 0
    perfBuildMaxUs: long = 0
    perfLayoutMaxUs: long = 0
    perfDrawMaxUs: long = 0
    /** verification failures, one line each */
    failures: string[] = []
}

class SelfhostDriver {
    private readonly session: QaSession
    private readonly outcome: SelfhostOutcome

    constructor(session: QaSession, outcome: SelfhostOutcome) {
        this.session = session
        this.outcome = outcome
    }

    start(): void {
        this.flow()
            .then((): void => {
                this.outcome.finished = true
            })
            .catch((e: Error): void => {
                this.outcome.error = e.stack ?? e.message
                this.outcome.finished = true
            })
            .finally((): void => {
                this.session.requestExit()
            })
    }

    private async flow(): Promise<void> {
        const session = this.session
        const outcome = this.outcome

        // 1. initial state through the expect API
        await expect(session, byTestId("counter-label")).toHaveText("Count: 0")

        // 2. locator-driven click at the dump-resolved center
        const inc = new Locator(session, byTestId("inc-button"))
        await inc.click()

        // 3. state changed after the click
        await expect(session, byTestId("counter-label")).toHaveText("Count: 1")

        // 4. deliberate failure — the record must carry machine-readable
        //    actual/expected plus a matches excerpt of the real node.
        try {
            await expect(session, byTestId("counter-label"), 3).toHaveText("Count: 999")
            outcome.stepsFailed++
        } catch (e) {
            if (e instanceof QaExpectError) {
                outcome.failedExpectation = e.failure.expectation
                outcome.failedActual = e.failure.actual ?? "<missing>"
                outcome.failedExpected = e.failure.expected ?? "<missing>"
                outcome.failedSelector = e.failure.selector
                outcome.failedMatches = e.failure.matches ?? "<missing>"
            } else {
                outcome.wrongErrorType = true
            }
        }

        // 5. deliberate wait timeout — QaWaitError carries the timeout record.
        try {
            await waitFor(session, byTestId("nope"), { timeoutFrames: 3, step: "selfhost.timeout" })
            outcome.stepsFailed++
        } catch (e) {
            if (e instanceof QaWaitError) {
                outcome.waitErrorSeen = true
                outcome.timeoutOutcome = e.record.outcome
                outcome.timeoutFramesUsed = e.record.framesUsed
            } else {
                outcome.wrongErrorType = true
            }
        }

        // 6. the wait feed captured everything along the way
        outcome.recordCount = session.waitRecords().length
        outcome.framesWaited = session.framesWaited()

        // 7. perf self-introspection — the observer must have recorded this
        //    run, and with perf:true the inc-rt counters populate too.
        const snap = session.perfSnapshot()
        if (snap !== undefined) {
            outcome.perfFrameCount = snap.frameCount
            outcome.perfFps = snap.fps
            outcome.perfFramesLen = snap.frames.length
            outcome.perfReportLen = snap.runtimeProfilerReport.length
            outcome.perfBuildMaxUs = snap.runtimeProfiler.buildMaxUs
            outcome.perfLayoutMaxUs = snap.runtimeProfiler.layoutMaxUs
            outcome.perfDrawMaxUs = snap.runtimeProfiler.drawMaxUs
        }
    }
}

function verify(outcome: SelfhostOutcome, name: string, body: () => void): void {
    try {
        body()
    } catch (e) {
        outcome.failures.push(`${name}: ${(e as Error).message}`)
    }
}

/**
 * Run the selfhost app and verify the captured results. Run standalone —
 * RunApplication blocks the process until the app exits, so it cannot run
 * inside a waitForCompletion callback.
 */
export function main(): void {
    const outcome = new SelfhostOutcome()

    RunApplication(@memo()(app: ApplicationContext) => {
        QaSelfhostApp(app)
        // The window is attached before its content is composed. A timer in
        // onInitApp can fire before there is a window to capture.
        remember(() => {
            const dispatcher = app.getDispatcher()
            const driver = new SelfhostDriver(new QaSession(app.getApplicationControl(), dispatcher), outcome)
            dispatcher.setTimeout(() => driver.start(), 0)
        })
    }, {
        appTitle: "qa-selfhost",
        frameWidth: 300,
        frameHeight: 200,
        headless: true,
        perf: true,
        // Bound the run: a wedged driver ends the app here instead of
        // hanging the suite; a healthy flow needs ~20 frames.
        maxIterations: 5000,
        onInitApp: (app: ApplicationContext): void => {
            app.getApplicationControl().setTestMode(true)
        },
    })

    // RunApplication returned — the app exited; verify the captured flow.
    verify(outcome, "driver flow completed", (): void => {
        Assert.isTrue(outcome.finished, "driver should finish before app exit")
        Assert.equal(outcome.error, "")
        Assert.equal(outcome.stepsFailed, 0, "deliberate-failure steps must throw, not pass")
        Assert.isFalse(outcome.wrongErrorType, "failures must be QaExpectError/QaWaitError")
    })
    verify(outcome, "expectation failure record", (): void => {
        Assert.equal(outcome.failedExpectation, "toHaveText")
        Assert.equal(outcome.failedActual, "Count: 1")
        Assert.equal(outcome.failedExpected, "Count: 999")
        Assert.equal(outcome.failedSelector, '{"kind":"testId","value":"counter-label"}')
        Assert.isTrue(outcome.failedMatches.indexOf("counter-label") >= 0,
            `matches excerpt should fingerprint the node, got '${outcome.failedMatches}'`)
    })
    verify(outcome, "wait timeout record", (): void => {
        Assert.isTrue(outcome.waitErrorSeen, "waitFor on missing id must throw QaWaitError")
        Assert.isTrue(outcome.timeoutOutcome === WaitOutcome.Timeout)
        Assert.equal(outcome.timeoutFramesUsed, 3)
    })
    verify(outcome, "wait feed", (): void => {
        // 2 satisfied + 1 timed-out expectations, 1 timed-out waitFor and
        // the locator.first behind the click — at least.
        Assert.isTrue(outcome.recordCount >= 5,
            `expected >= 5 wait records, got ${outcome.recordCount}`)
        Assert.isTrue(outcome.framesWaited >= 6,
            `expected >= 6 frames waited, got ${outcome.framesWaited}`)
    })
    verify(outcome, "perf self-introspection", (): void => {
        Assert.isTrue(outcome.perfFrameCount > 0, "observer should record frames")
        Assert.isTrue(outcome.perfFramesLen > 0, "snapshot should carry the frame series")
        Assert.isTrue(outcome.perfFps >= 0, "fps should be computed")
        Assert.isTrue(outcome.perfReportLen > 0, "inc-rt report should be non-empty with perf:true")
        Assert.isTrue(outcome.perfBuildMaxUs > 0, "inc-rt build phase time should populate")
        Assert.isTrue(outcome.perfLayoutMaxUs > 0, "inc-rt layout phase time should populate")
    })

    if (outcome.failures.length > 0) {
        for (let i: int = 0; i < outcome.failures.length; i++) {
            console.error(`[SELFHOST FAIL] ${outcome.failures[i]}`)
        }
        // The generated `arkts test` runner fails the suite on a throw;
        // exiting here would kill the later-discovered spec-parse file.
        throw new Error(`selfhost failed: ${outcome.failures.length} check(s)`)
    }
    console.log("[SELFHOST] all selfhost checks passed")
}
