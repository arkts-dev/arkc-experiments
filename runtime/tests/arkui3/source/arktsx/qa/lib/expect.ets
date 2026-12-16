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
 * expect() — UI-aware assertions on top of @koalaui/harness.
 *
 * Each matcher is frame-driven auto-wait: it polls one dump per frame
 * until the condition holds or the frame budget runs out, then delegates
 * the comparison to Assert (harness — qa ships no parallel assertion
 * vocabulary). On mismatch the failure is captured as an ExpectFailure
 * JSON record and thrown as QaExpectError, so a harness test() block
 * sees one error while CI gets machine-readable actual/expected plus a
 * matches excerpt. renderFailure() renders the human line FROM the
 * record, never the reverse.
 */

import { Assert } from "@koalaui/harness"
import { SelectorFilter, SelectorRect, selectorToJson } from "arktsx.ui"
import { QaSession, WaitRecord } from "./session"
import { DumpHandle, nodeRef } from "./dump"
import { DEFAULT_WAIT_FRAMES, WaitOutcome } from "./wait"

/** Machine-readable expectation failure — all fields JSON-safe. */
export interface ExpectFailure {
    expectation: string
    selector: string
    message: string
    // @SuppressWarnings("optional-interface-property")
    actual?: string
    // @SuppressWarnings("optional-interface-property")
    expected?: string
    /** nodeRef fingerprints of the matches at failure time (max 5). */
    // @SuppressWarnings("optional-interface-property")
    matches?: string
    // @SuppressWarnings("optional-interface-property")
    framesUsed?: int
}

export class QaExpectError extends Error {
    readonly failure: ExpectFailure

    constructor(failure: ExpectFailure) {
        super(renderFailure(failure))
        this.failure = failure
    }
}

/** Render the human line from the failure record. */
export function renderFailure(failure: ExpectFailure): string {
    let line = `expect(...).${failure.expectation}: ${failure.message}`
    if (failure.selector.length > 0) {
        line += ` [selector ${failure.selector}]`
    }
    const matches = failure.matches
    if (matches !== undefined) {
        if (matches.length > 0) {
            line += ` [matches ${matches}]`
        }
    }
    const framesUsed = failure.framesUsed
    if (framesUsed !== undefined) {
        line += ` [${framesUsed} frames]`
    }
    return line
}

interface ProbeResult {
    ok: boolean
    actual: string
}

interface PollOutcome {
    last: ProbeResult
    framesUsed: int
}

type Probe = (dump: DumpHandle) => ProbeResult

function iabs(v: int): int {
    return v < 0 ? -v : v
}

export class Expectation {
    private readonly session: QaSession
    private readonly filter: SelectorFilter
    private readonly timeoutFrames: int

    constructor(session: QaSession, filter: SelectorFilter, timeoutFrames: int = DEFAULT_WAIT_FRAMES) {
        this.session = session
        this.filter = filter
        this.timeoutFrames = timeoutFrames
    }

    /** Poll one dump per frame until the probe holds or the budget runs out. */
    private async poll(expectation: string, probe: Probe): Promise<PollOutcome> {
        const startMs = Date.now().toDouble()
        let framesUsed: int = 0
        let last: ProbeResult = { ok: false, actual: "<no frame>" }
        while (framesUsed < this.timeoutFrames) {
            const dump = await this.session.dumpNow()
            framesUsed++
            if (dump !== undefined) {
                last = probe(dump)
                if (last.ok) {
                    this.record(expectation, framesUsed, startMs, WaitOutcome.Satisfied)
                    const done: PollOutcome = { last: last, framesUsed: framesUsed }
                    return done
                }
            }
        }
        this.record(expectation, framesUsed, startMs, WaitOutcome.Timeout)
        const timedOut: PollOutcome = { last: last, framesUsed: framesUsed }
        return timedOut
    }

    private record(expectation: string, framesUsed: int, startMs: double, outcome: WaitOutcome): void {
        const record: WaitRecord = {
            step: expectation,
            selector: selectorToJson(this.filter),
            state: "expect",
            framesUsed: framesUsed,
            ms: (Date.now().toDouble() - startMs).toInt(),
            outcome: outcome,
        }
        this.session.recordWait(record)
    }

    /** Fingerprint the current matches (failure path only — costs one frame). */
    private async excerpt(): Promise<string> {
        const dump = await this.session.dumpNow()
        if (dump === undefined) {
            return ""
        }
        const nodes = dump.matches(this.filter)
        const refs: string[] = []
        const limit = nodes.length < 5 ? nodes.length : 5
        for (let i: int = 0; i < limit; i++) {
            refs.push(nodeRef(nodes[i]))
        }
        return refs.join("; ")
    }

    /** Equality semantics — Assert.equal decides; mismatch becomes QaExpectError. */
    private async compareEqual(expectation: string, actual: string, expected: string, framesUsed: int): Promise<void> {
        try {
            Assert.equal(actual, expected)
        } catch (e) {
            throw await this.failure(expectation, e.message, actual, expected, framesUsed)
        }
    }

    /** Predicate semantics (substring, tolerance) — Assert.isTrue decides. */
    private async comparePredicate(
        expectation: string,
        ok: boolean,
        message: string,
        actual: string,
        expected: string,
        framesUsed: int
    ): Promise<void> {
        try {
            Assert.isTrue(ok, message)
        } catch (e) {
            throw await this.failure(expectation, message, actual, expected, framesUsed)
        }
    }

    private async failure(
        expectation: string,
        message: string,
        actual: string,
        expected: string,
        framesUsed: int
    ): Promise<QaExpectError> {
        const refs = await this.excerpt()
        const record: ExpectFailure = {
            expectation: expectation,
            selector: selectorToJson(this.filter),
            message: message,
            actual: actual,
            expected: expected,
            matches: refs,
            framesUsed: framesUsed,
        }
        return new QaExpectError(record)
    }

    async toBeVisible(): Promise<void> {
        const outcome = await this.poll("toBeVisible", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            const visible = nodes.some(m => m.visible)
            return { ok: visible, actual: visible ? "visible" : "not visible" }
        })
        await this.compareEqual("toBeVisible", outcome.last.actual, "visible", outcome.framesUsed)
    }

    async toBeHidden(): Promise<void> {
        const outcome = await this.poll("toBeHidden", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            const visible = nodes.some(m => m.visible)
            return { ok: !visible, actual: visible ? "visible" : "not visible" }
        })
        await this.compareEqual("toBeHidden", outcome.last.actual, "not visible", outcome.framesUsed)
    }

    /** Exact text of the first match (auto-waits across frames). */
    async toHaveText(text: string): Promise<void> {
        const outcome = await this.poll("toHaveText", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            if (nodes.length === 0) {
                return { ok: false, actual: "<no match>" }
            }
            const actual = nodes[0].text
            return { ok: actual === text, actual: actual }
        })
        await this.compareEqual("toHaveText", outcome.last.actual, text, outcome.framesUsed)
    }

    /** First match's text contains the given part. */
    async toContainText(part: string): Promise<void> {
        const outcome = await this.poll("toContainText", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            if (nodes.length === 0) {
                return { ok: false, actual: "<no match>" }
            }
            const actual = nodes[0].text
            return { ok: actual.indexOf(part) >= 0, actual: actual }
        })
        await this.comparePredicate(
            "toContainText",
            outcome.last.ok,
            `expected text containing '${part}', got '${outcome.last.actual}'`,
            outcome.last.actual,
            part,
            outcome.framesUsed
        )
    }

    async toHaveCount(count: int): Promise<void> {
        const outcome = await this.poll("toHaveCount", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            const actual = nodes.length.toString()
            return { ok: nodes.length === count, actual: actual }
        })
        await this.compareEqual("toHaveCount", outcome.last.actual, count.toString(), outcome.framesUsed)
    }

    async toHaveRole(role: string): Promise<void> {
        const outcome = await this.poll("toHaveRole", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            if (nodes.length === 0) {
                return { ok: false, actual: "<no match>" }
            }
            const actual = nodes[0].type
            return { ok: actual === role, actual: actual }
        })
        await this.compareEqual("toHaveRole", outcome.last.actual, role, outcome.framesUsed)
    }

    async toBeEnabled(): Promise<void> {
        const outcome = await this.poll("toBeEnabled", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            if (nodes.length === 0) {
                return { ok: false, actual: "<no match>" }
            }
            const actual = nodes[0].enabled ? "enabled" : "disabled"
            return { ok: nodes[0].enabled, actual: actual }
        })
        await this.compareEqual("toBeEnabled", outcome.last.actual, "enabled", outcome.framesUsed)
    }

    async toBeDisabled(): Promise<void> {
        const outcome = await this.poll("toBeDisabled", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            if (nodes.length === 0) {
                return { ok: false, actual: "<no match>" }
            }
            const actual = nodes[0].enabled ? "enabled" : "disabled"
            return { ok: !nodes[0].enabled, actual: actual }
        })
        await this.compareEqual("toBeDisabled", outcome.last.actual, "disabled", outcome.framesUsed)
    }

    /** First match's bounds within a per-edge pixel tolerance. */
    async toHaveBounds(expected: SelectorRect, tolerance: int = 1): Promise<void> {
        const outcome = await this.poll("toHaveBounds", (dump: DumpHandle): ProbeResult => {
            const nodes = dump.matches(this.filter)
            if (nodes.length === 0) {
                return { ok: false, actual: "<no match>" }
            }
            const b = nodes[0].bounds
            const actual = `${b.x},${b.y},${b.width},${b.height}`
            const ok = iabs(b.x - expected.x) <= tolerance
                && iabs(b.y - expected.y) <= tolerance
                && iabs(b.width - expected.width) <= tolerance
                && iabs(b.height - expected.height) <= tolerance
            return { ok: ok, actual: actual }
        })
        const expectedStr = `${expected.x},${expected.y},${expected.width},${expected.height}`
        await this.comparePredicate(
            "toHaveBounds",
            outcome.last.ok,
            `expected bounds ${expectedStr} ±${tolerance}px, got '${outcome.last.actual}'`,
            outcome.last.actual,
            expectedStr,
            outcome.framesUsed
        )
    }
}

/** Start an expectation chain over a selector on a session. */
export function expect(session: QaSession, filter: SelectorFilter, timeoutFrames: int = DEFAULT_WAIT_FRAMES): Expectation {
    return new Expectation(session, filter, timeoutFrames)
}
