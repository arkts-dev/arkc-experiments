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
 * Perf budgets as assertions — the qa side of qa/perf.
 *
 * checkPerfBudget takes a live FrameTimingObserver snapshot (QaSession
 * .perfSnapshot()) and a budget, and returns human-readable violation
 * lines (empty = pass). Headless and device numbers are different regimes,
 * so a budget is per-context and should require a minimum frame count
 * before failing — callers decide that from snapshot.frameCount.
 */

import { PerfSnapshot } from "arktsx.ui"

/** Optional, per-context performance ceilings. Omitted fields are not checked. */
export interface PerfBudget {
    /** Minimum trailing-window FPS. */
    // @SuppressWarnings("optional-interface-property")
    minFps?: double
    /** Maximum p95 frame time, microseconds. */
    // @SuppressWarnings("optional-interface-property")
    maxP95FrameUs?: long
    /** Maximum number of janked frames (frame time over the observer's budget). */
    // @SuppressWarnings("optional-interface-property")
    maxJankCount?: long
    /** Maximum cold start (observer creation — framework init, not process
        start — to first frame), microseconds. */
    // @SuppressWarnings("optional-interface-property")
    maxColdStartUs?: long
    /** Maximum resident set size, kilobytes. */
    // @SuppressWarnings("optional-interface-property")
    maxRssKb?: long
}

/** Check a snapshot against a budget; returns the list of violated limits. */
export function checkPerfBudget(snapshot: PerfSnapshot, budget: PerfBudget): string[] {
    const violations: string[] = []
    if (budget.minFps !== undefined) {
        if (snapshot.fps < budget.minFps!) {
            violations.push(`fps ${snapshot.fps.toFixed(1)} < ${budget.minFps!.toFixed(1)}`)
        }
    }
    if (budget.maxP95FrameUs !== undefined) {
        if (snapshot.frameTimeUs.p95Us > budget.maxP95FrameUs!) {
            violations.push(`p95 frame time ${snapshot.frameTimeUs.p95Us}us > ${budget.maxP95FrameUs!}us`)
        }
    }
    if (budget.maxJankCount !== undefined) {
        if (snapshot.jankCount > budget.maxJankCount!) {
            violations.push(`jank ${snapshot.jankCount} > ${budget.maxJankCount!}`)
        }
    }
    if (budget.maxColdStartUs !== undefined) {
        if (snapshot.coldStartUs > budget.maxColdStartUs!) {
            violations.push(`cold start ${snapshot.coldStartUs}us > ${budget.maxColdStartUs!}us`)
        }
    }
    if (budget.maxRssKb !== undefined) {
        if (snapshot.rssKb > budget.maxRssKb!) {
            violations.push(`rss ${snapshot.rssKb}KB > ${budget.maxRssKb!}KB`)
        }
    }
    return violations
}
