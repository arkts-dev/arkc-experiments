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
 * Spec runner — executes a parsed spec over a live session.
 *
 * One frame-driven pass: each action resolves against the current dump,
 * each expectation auto-waits within its budget. Stage 1 fails fast —
 * the first failed step stops the run and lands in SpecResult.failure.
 * Every executed step records frames and wall time; the aggregated
 * WaitRecords stay on the session (the qa/perf feed).
 */

import { QaSpec, SpecActionKind, SpecExpectKind, SpecStep, specActionKindToString, specExpectKindToString } from "./spec"
import { QaSession, WaitRecord } from "./session"
import { Locator } from "./locator"
import { DEFAULT_WAIT_FRAMES, WaitState, WaitOptions, waitFor } from "./wait"
import { ExpectFailure, QaExpectError, expect } from "./expect"
import {
    GoldenCheck,
    GoldenOptions,
    GoldenStore,
    checkGolden,
    defaultGoldenOptions,
    writeGoldenArtifacts,
} from "./golden"
import { selectorToJson } from "arktsx.ui"

/** Where goldens live when the spec does not say (relative to the run cwd). */
export const DEFAULT_GOLDEN_DIR: string = "fixtures/goldens"

/** Where failure artifacts and reports land by default. */
export const DEFAULT_REPORT_DIR: string = "build/reports"

/**
 * Run-level knobs shared by every backend: QA_GOLDEN=generate flows in as
 * goldenGenerate (a normal run never writes baselines), reportDir is where
 * golden failure artifacts land.
 */
export interface SpecRunOptions {
    // @SuppressWarnings("optional-interface-property")
    goldenGenerate?: boolean
    // @SuppressWarnings("optional-interface-property")
    reportDir?: string
}

export interface SpecStepResult {
    name: string
    passed: boolean
    framesUsed: int
    ms: int
    /** first line of the failure (human) */
    // @SuppressWarnings("optional-interface-property")
    error?: string
    /** machine-readable expectation failure, when the step was an expect */
    // @SuppressWarnings("optional-interface-property")
    failure?: ExpectFailure
}

export interface SpecResult {
    specName: string
    passed: boolean
    steps: SpecStepResult[]
    /** total frames the run waited across all steps */
    framesTotal: int
    /** the full wait feed — the qa/perf numbers for this run */
    waits: WaitRecord[]
    /** summary of the first failure, if any */
    // @SuppressWarnings("optional-interface-property")
    failure?: string
}

function stepBudget(spec: QaSpec, step: SpecStep): int {
    const fromStep = step.timeoutFrames
    if (fromStep !== undefined) {
        return fromStep
    }
    const fromOptions = spec.options.timeoutFrames
    if (fromOptions !== undefined) {
        return fromOptions
    }
    return DEFAULT_WAIT_FRAMES
}

async function runAction(session: QaSession, step: SpecStep): Promise<void> {
    const action = step.action!
    if (action === SpecActionKind.Click) {
        const sel = step.selector
        if (sel !== undefined) {
            const locator = new Locator(session, sel)
            await locator.click()
            return
        }
        session.click(step.x!, step.y!)
        return
    }
    if (action === SpecActionKind.Type) {
        const locator = new Locator(session, step.selector!)
        await locator.typeText(step.value!)
        return
    }
    if (action === SpecActionKind.Press) {
        session.pressKey(step.key!, step.modifiers ?? 0)
        return
    }
    if (action === SpecActionKind.Scroll) {
        session.scroll(step.x!, step.y!, step.deltaX!, step.deltaY!)
        return
    }
    if (action === SpecActionKind.Swipe) {
        session.swipe(step.x!, step.y!, step.toX!, step.toY!, step.durationMs ?? 300)
        return
    }
    // Wait
    const waitSel = step.selector
    if (waitSel !== undefined) {
        const state: WaitState = step.waitState ?? WaitState.Attached
        const waitOptions: WaitOptions = {
            state: state,
            timeoutFrames: step.timeoutFrames,
            step: step.name,
        }
        await waitFor(session, waitSel, waitOptions)
        return
    }
    // Bare wait: advance N frames (default 1) so post-action state settles.
    const frames = step.timeoutFrames ?? 1
    for (let i: int = 0; i < frames; i++) {
        await session.dumpNow()
    }
}

async function runExpect(
    session: QaSession,
    spec: QaSpec,
    step: SpecStep,
    runOptions: SpecRunOptions | undefined
): Promise<void> {
    const kind = step.expect!
    if (kind === SpecExpectKind.ToMatchGolden) {
        await runGolden(session, spec, step, runOptions)
        return
    }
    const budget = stepBudget(spec, step)
    const e = expect(session, step.selector!, budget)
    if (kind === SpecExpectKind.ToBeVisible) {
        await e.toBeVisible()
    } else if (kind === SpecExpectKind.ToBeHidden) {
        await e.toBeHidden()
    } else if (kind === SpecExpectKind.ToHaveText) {
        await e.toHaveText(step.value!)
    } else if (kind === SpecExpectKind.ToContainText) {
        await e.toContainText(step.value!)
    } else if (kind === SpecExpectKind.ToHaveCount) {
        await e.toHaveCount(step.count!)
    } else if (kind === SpecExpectKind.ToHaveRole) {
        await e.toHaveRole(step.value!)
    } else if (kind === SpecExpectKind.ToBeEnabled) {
        await e.toBeEnabled()
    } else if (kind === SpecExpectKind.ToBeDisabled) {
        await e.toBeDisabled()
    } else if (kind === SpecExpectKind.ToHaveBounds) {
        await e.toHaveBounds(step.bounds!, step.tolerance ?? 1)
    }
}

/**
 * toMatchGolden: capture the next frame, then either write the baseline
 * (generation — the only path that ever writes) or compare masked against
 * the stored one. Failures write actual/expected/diff artifacts before
 * throwing, so the report can point at them.
 */
async function runGolden(
    session: QaSession,
    spec: QaSpec,
    step: SpecStep,
    runOptions: SpecRunOptions | undefined
): Promise<void> {
    const store = new GoldenStore(
        spec.options.goldenDir ?? DEFAULT_GOLDEN_DIR,
        spec.options.platformKey ?? "")
    const png = await session.screenshotPng()

    if (runOptions !== undefined && runOptions.goldenGenerate === true) {
        const path = await store.saveGolden(spec.name, step.golden!, png)
        console.log(`[QA SPEC ${spec.name}] golden generated: ${path}`)
        return
    }

    const goldenOptions: GoldenOptions = defaultGoldenOptions()
    const threshold = spec.options.imageThreshold
    if (threshold !== undefined) {
        goldenOptions.threshold = threshold
    }
    const masks = step.masks
    if (masks !== undefined && masks.length > 0) {
        // Resolve every mask against ONE dump taken right after the
        // screenshot: N masks cost one frame total, and every bound comes
        // from the same tree the pixels were captured against. A mask
        // matching nothing masks nothing — warn and move on; a missing
        // animation region is not a golden failure (and never a wait).
        const dump = await session.dumpNow()
        if (dump !== undefined) {
            for (let i: int = 0; i < masks.length; i++) {
                const nodes = dump.matches(masks[i])
                if (nodes.length === 0) {
                    console.warn(`[QA SPEC ${spec.name}] mask matched nothing — ignored: ${selectorToJson(masks[i])}`)
                    continue
                }
                goldenOptions.maskRects.push(nodes[0].bounds)
            }
        }
    }

    const check: GoldenCheck = await checkGolden(store, spec.name, step.golden!, png, goldenOptions)
    if (check.matches) {
        return
    }
    const reportDir = (runOptions !== undefined && runOptions.reportDir !== undefined)
        ? runOptions.reportDir!
        : DEFAULT_REPORT_DIR
    const artifacts = await writeGoldenArtifacts(reportDir, spec.name, step.golden!, png, check)
    let artifactNote = artifacts.actualPath
    if (artifacts.diffPath !== undefined) {
        artifactNote += `, ${artifacts.diffPath}`
    }
    throw new Error(`${check.reason} [artifacts ${artifactNote}]`)
}

/**
 * Run a spec to completion (fail-fast). Resolves on the dispatcher the
 * session lives on; never rejects — failures land in SpecResult.
 */
export async function runSpec(
    session: QaSession,
    spec: QaSpec,
    runOptions?: SpecRunOptions
): Promise<SpecResult> {
    const results: SpecStepResult[] = []
    let failure: string | undefined = undefined

    for (let i: int = 0; i < spec.steps.length; i++) {
        const step = spec.steps[i]
        const actionKind = step.action
        let kindName = ""
        if (actionKind !== undefined) {
            kindName = specActionKindToString(actionKind)
        } else {
            kindName = specExpectKindToString(step.expect!)
        }
        const label = `${i + 1}. ${kindName} '${step.name}'`
        const startMs = Date.now()
        const framesBefore = session.framesWaited()
        let result: SpecStepResult
        try {
            if (step.action !== undefined) {
                await runAction(session, step)
            } else {
                await runExpect(session, spec, step, runOptions)
            }
            result = {
                name: step.name,
                passed: true,
                framesUsed: session.framesWaited() - framesBefore,
                ms: (Date.now() - startMs).toInt(),
            }
            console.log(`[QA SPEC ${spec.name}] ✓ ${label}`)
        } catch (e) {
            let errorLine = e.message
            let expectFailure: ExpectFailure | undefined = undefined
            if (e instanceof QaExpectError) {
                expectFailure = e.failure
                errorLine = e.message
            }
            result = {
                name: step.name,
                passed: false,
                framesUsed: session.framesWaited() - framesBefore,
                ms: (Date.now() - startMs).toInt(),
                error: errorLine,
                failure: expectFailure,
            }
            if (failure === undefined) {
                failure = `${label}: ${errorLine}`
            }
            console.error(`[QA SPEC ${spec.name}] ✗ ${label} — ${errorLine}`)
        }
        results.push(result)
        if (!result.passed) {
            break // fail-fast (stage 1)
        }
    }

    let framesTotal: int = 0
    for (let i: int = 0; i < results.length; i++) {
        framesTotal += results[i].framesUsed
    }

    const finalResult: SpecResult = {
        specName: spec.name,
        passed: failure === undefined,
        steps: results,
        framesTotal: framesTotal,
        waits: session.waitRecords().slice(0),
        failure: failure,
    }
    return finalResult
}
