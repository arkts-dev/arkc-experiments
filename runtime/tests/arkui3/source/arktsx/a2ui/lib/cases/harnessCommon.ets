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

// Shared logic of the headless harness drivers (sweep, live, measure):
// frame-quiescence polling and koala_press handler discovery from streamed
// semantics/JSON payloads.

import { Dispatcher } from "arktsx.io"
import { ApplicationControl } from "arktsx.ui"
import { FrameData } from "arktsx.graphics"

/**
 * Rolling state of one quiescence wait — carried across the polls of a single
 * wait and reset (by construction) before the next wait starts.
 */
export interface QuiesceState {
    lastDigest: int
    lastSem: string
}

export function freshQuiesceState(): QuiesceState {
    return { lastDigest: 0, lastSem: "" }
}

/**
 * Cheap frame fingerprint: samples every 997th byte of the JPEG encoding.
 * Samples the DirectBuffer in place — copying the whole JPEG out via
 * toArrayBuffer would dominate the poll cost.
 */
export function frameDigest(frame: FrameData): int {
    let digest: int = 0
    const jpeg = frame.toJPEG(80)
    try {
        for (let i: int = 0; i < jpeg.length(); i += 997) {
            digest = (digest * 31 + jpeg.readInt8(i)) | 0
        }
    } finally {
        jpeg.close()
    }
    return digest
}

/**
 * Wait until frames are pixel- and semantics-stable (bounded by maxSettleMs).
 * No framework render-complete event exists, so this polls: proceed only after
 * the JPEG digest and the semantic string are unchanged and at least
 * minSettleMs has elapsed; a permanently animating UI cannot stall the caller.
 */
export function waitQuiescentThen(
    control: ApplicationControl,
    dispatcher: Dispatcher,
    state: QuiesceState,
    next: () => void,
    elapsed: int,
    minSettleMs: int,
    maxSettleMs: int,
): void {
    const POLL_MS: int = 250
    control.getFrameDataThen((frame: FrameData | undefined, sem: string | undefined): void => {
        let digest: int = 0
        if (frame !== undefined) {
            digest = frameDigest(frame)
        }
        const semStable: boolean = (sem ?? "") === state.lastSem
        state.lastSem = sem ?? ""
        if (elapsed >= minSettleMs && state.lastDigest === digest && semStable) {
            state.lastDigest = 0
            state.lastSem = ""
            next()
            return
        }
        state.lastDigest = digest
        if (elapsed + POLL_MS >= maxSettleMs) {
            state.lastDigest = 0
            state.lastSem = ""
            next()
            return
        }
        dispatcher.setTimeout((): void => { waitQuiescentThen(control, dispatcher, state, next, elapsed + POLL_MS, minSettleMs, maxSettleMs) }, POLL_MS)
    }, { captureSemantics: true })
}

/**
 * koala_press handler ids appearing in a semantics dump or a raw ui_update
 * JSON payload, in first-seen order without duplicates. The `_handler`
 * argument of a koala_press action names the pressable element.
 */
export function koalaPressHandlers(s: string): string[] {
    const seen: Set<string> = new Set<string>()
    const out: string[] = []
    let idx = 0
    while (true) {
        idx = s.indexOf("\"koala_press\"", idx)
        if (idx < 0) break
        const handlerIdx = s.indexOf("\"_handler\"", idx)
        // The handler key belongs to this action only when nearby; a miss or a
        // distant match means the action carries no handler — skip it.
        if (handlerIdx < 0 || handlerIdx - idx > 400) { idx += 12; continue }
        const q1 = s.indexOf("\"", handlerIdx + 10)
        const q2 = s.indexOf("\"", q1 + 1)
        if (q1 < 0 || q2 < 0) { idx += 12; continue }
        const handler = s.substring(q1 + 1, q2)
        if (handler.length > 0 && !seen.has(handler)) {
            seen.add(handler)
            out.push(handler)
        }
        idx = q2
    }
    return out
}
