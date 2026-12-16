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
 * Frame-driven auto-wait — no wall-clock sleeps.
 *
 * Each iteration awaits one rendered frame (session.dumpNow), so a wait
 * that succeeds on the first frame costs exactly one frame, and the
 * timeout unit is frames, not milliseconds. Every wait appends a
 * WaitRecord (frames used, wall time, outcome) — the qa/perf feed.
 */

import { NodeSummary, SelectorFilter, selectorToJson } from "arktsx.ui"
import { QaSession, WaitRecord } from "./session"
import { DumpHandle } from "./dump"

export enum WaitState {
    Attached,
    Visible,
    Detached,
    Hidden,
}

/** Sealed two-case outcome of one auto-wait — a raw string here is exactly
 *  the sealed-set-a-as-strings shape the Coding Standards enum rule bans. */
export enum WaitOutcome {
    Satisfied,
    Timeout,
}

export function waitOutcomeToString(outcome: WaitOutcome): string {
    return outcome === WaitOutcome.Satisfied ? "satisfied" : "timeout"
}

export function parseWaitOutcome(value: string): WaitOutcome {
    if (value === "satisfied") {
        return WaitOutcome.Satisfied
    }
    if (value === "timeout") {
        return WaitOutcome.Timeout
    }
    throw new Error(`unknown wait outcome '${value}'`)
}

export function waitStateToString(state: WaitState): string {
    switch (state) {
        case WaitState.Attached:
            return "attached"
        case WaitState.Visible:
            return "visible"
        case WaitState.Detached:
            return "detached"
        case WaitState.Hidden:
            return "hidden"
        default:
            return "unknown"
    }
}

export function parseWaitState(value: string): WaitState {
    if (value === "attached") {
        return WaitState.Attached
    }
    if (value === "visible") {
        return WaitState.Visible
    }
    if (value === "detached") {
        return WaitState.Detached
    }
    if (value === "hidden") {
        return WaitState.Hidden
    }
    throw new Error(`unknown wait state '${value}'`)
}

export interface WaitOptions {
    // @SuppressWarnings("optional-interface-property")
    state?: WaitState
    // @SuppressWarnings("optional-interface-property")
    timeoutFrames?: int
    /** Label carried into the WaitRecord (step or expectation name). */
    // @SuppressWarnings("optional-interface-property")
    step?: string
}

/** Default auto-wait budget: 60 frames (~1s at 60fps). */
export const DEFAULT_WAIT_FRAMES: int = 60

export class QaWaitError extends Error {
    readonly record: WaitRecord

    constructor(record: WaitRecord) {
        super(waitErrorMessage(record))
        this.record = record
    }
}

function waitErrorMessage(record: WaitRecord): string {
    return `waitFor ${record.selector} (${record.state}) timed out after ` +
        `${record.framesUsed} frames (${record.ms} ms)`
}

function satisfied(state: WaitState, matched: NodeSummary[]): boolean {
    if (state === WaitState.Attached) {
        return matched.length > 0
    }
    if (state === WaitState.Visible) {
        return matched.some(m => m.visible)
    }
    if (state === WaitState.Detached) {
        return matched.length === 0
    }
    // Hidden
    return !matched.some(m => m.visible)
}

/**
 * Wait until the selector reaches the requested state.
 * Resolves with the (last observed) matching nodes; throws QaWaitError
 * (carrying the timeout WaitRecord) when the frame budget runs out.
 */
export async function waitFor(
    session: QaSession,
    filter: SelectorFilter,
    options?: WaitOptions
): Promise<NodeSummary[]> {
    const state = options?.state ?? WaitState.Attached
    const timeoutFrames = options?.timeoutFrames ?? DEFAULT_WAIT_FRAMES
    const step = options?.step ?? "waitFor"
    const selector = selectorToJson(filter)
    const stateName = waitStateToString(state)
    const startMs = Date.now()

    let framesUsed: int = 0
    let last: NodeSummary[] = []
    while (framesUsed < timeoutFrames) {
        const dump: DumpHandle | undefined = await session.dumpNow()
        framesUsed++
        if (dump !== undefined) {
            last = dump.matches(filter)
            if (satisfied(state, last)) {
                session.recordWait({
                    step: step,
                    selector: selector,
                    state: stateName,
                    framesUsed: framesUsed,
                    ms: (Date.now() - startMs).toInt(),
                    outcome: WaitOutcome.Satisfied,
                })
                return last
            }
        }
    }
    const record: WaitRecord = {
        step: step,
        selector: selector,
        state: stateName,
        framesUsed: framesUsed,
        ms: (Date.now() - startMs).toInt(),
        outcome: WaitOutcome.Timeout,
    }
    session.recordWait(record)
    throw new QaWaitError(record)
}

/** Convenience: has the selector reached the state within the budget? Never throws. */
export async function waitUntil(
    session: QaSession,
    filter: SelectorFilter,
    options?: WaitOptions
): Promise<boolean> {
    try {
        await waitFor(session, filter, options)
        return true
    } catch (_) {
        return false
    }
}
