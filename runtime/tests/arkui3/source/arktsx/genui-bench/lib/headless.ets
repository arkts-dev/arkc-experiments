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

// ─── Headless benchmark runner (no UI, CSV output only) ─────────────────────
//
// Usage:
//   HEADLESS=1 npm run run
//
// Environment variables:
//   HEADLESS_PROVIDER   LLM provider: deepseek (default), glm, doubao
//   HEADLESS_SUITE      Test suite:   desktop, general, or unset=both (default)
//   HEADLESS_RUNS       Rounds per mode (passed as rounds to runAllCases): 1-9 (default: 3)
//   HEADLESS_HELP       Set to 1 to print this help and exit
//
// Examples:
//   HEADLESS=1 HEADLESS_PROVIDER=glm HEADLESS_SUITE=desktop npm run run
//   HEADLESS=1 HEADLESS_RUNS=1 npm run run    # quick single-run smoke test
//   HEADLESS=1 HEADLESS_RUNS=5 npm run run    # 5 runs per mode for stats
//
// Output: dfx_dumps/run_<timestamp>/benchmark_results.csv per run.

import { runAllCases } from "./engine"
import { LLMProvider, OutputMode } from "./types"
import { Suite, ALL_OUTPUT_MODES, outputModeLabel, PROVIDERS, SUITE_REGISTRY, SuiteDef } from "./types"
import { SurfaceManager } from "arktsx.a2ui"
import { Process } from "arktsx.io"

// ─── Help ────────────────────────────────────────────────────────────────────

function printHelp(): void {
    console.log("[headless] GenUI Benchmark — headless mode")
    console.log("[headless]")
    console.log("[headless] Env vars:")
    console.log("[headless]   HEADLESS_PROVIDER  LLM provider: deepseek (default), glm, doubao")
    console.log("[headless]   HEADLESS_SUITE     Test suite: desktop, general, or unset=both (default)")
    console.log("[headless]   HEADLESS_RUNS      Rounds (BENCHMARK_ROUNDS): 1-9 (default: 3)")
    console.log("[headless]   HEADLESS_HELP      Print this help and exit")
    console.log("[headless]")
    console.log("[headless] Output: dfx_dumps/run_<timestamp>/benchmark_results.csv per run")
}

// ─── Config parsing ──────────────────────────────────────────────────────────

function parseProvider(env: string): LLMProvider {
    // Search PROVIDERS registry — any provider (even stub) is selectable.
    for (let i: int = 0; i < PROVIDERS.length; i++) {
        if (PROVIDERS[i].key.valueOf() == env) { return PROVIDERS[i].key }
    }
    return LLMProvider.DEEPSEEK  // default
}

function parseSuites(env: string): Suite[] {
    // Single suite by name → search SUITE_REGISTRY.
    for (let i: int = 0; i < SUITE_REGISTRY.length; i++) {
        if (SUITE_REGISTRY[i].suite.valueOf() == env) {
            return [SUITE_REGISTRY[i].suite]
        }
    }
    // Default: all suites from the registry.
    const all: Suite[] = []
    for (let i: int = 0; i < SUITE_REGISTRY.length; i++) {
        all.push(SUITE_REGISTRY[i].suite)
    }
    return all
}

function parseRuns(env: string): int {
    if (env.length == 0) { return 3 }
    // Simple digit parse: if env is "5", return 5. Clamp to 1-9.
    let val: int = 3
    if (env == "1") { val = 1 }
    else if (env == "2") { val = 2 }
    else if (env == "3") { val = 3 }
    else if (env == "4") { val = 4 }
    else if (env == "5") { val = 5 }
    else if (env == "6") { val = 6 }
    else if (env == "7") { val = 7 }
    else if (env == "8") { val = 8 }
    else if (env == "9") { val = 9 }
    return val
}

// ─── Main runner ─────────────────────────────────────────────────────────────

/** Run all suites × modes × runs, writing CSV to disk. */
export async function runHeadless(): Promise<void> {
    printHelp()

    const helpEnv: string = Process.current().getEnv("HEADLESS_HELP")
    if (helpEnv == "1") {
        console.log("[headless] HEADLESS_HELP=1 — exiting after help.")
        return
    }

    const provStr: string = Process.current().getEnv("HEADLESS_PROVIDER")
    const provider: LLMProvider = parseProvider(provStr)

    const suiteEnv: string = Process.current().getEnv("HEADLESS_SUITE")
    const suites: Suite[] = parseSuites(suiteEnv)

    const roundsEnv: string = Process.current().getEnv("HEADLESS_RUNS")
    const benchmarkRounds: int = parseRuns(roundsEnv)

    // Dummy SurfaceManager — no rendering in headless mode.
    const sm: SurfaceManager = new SurfaceManager(
        (_surface: string, _event: Object, _mgr: SurfaceManager) => {}
    )

    let lastStatus: string = ""
    const onStatus = (msg: string): void => {
        if (msg != lastStatus) {
            console.log("[headless] " + msg)
            lastStatus = msg
        }
    }
    const onCase = (caseId: string): void => {
        console.log("[headless] case " + caseId)
    }
    const onResp = (caseId: string, resp: string): void => {}
    const noDelay: () => Promise<void> = async (): Promise<void> => {}

    const allModes: OutputMode[] = ALL_OUTPUT_MODES
    const modeLabels: string[] = []
    for (let i: int = 0; i < allModes.length; i++) {
        modeLabels.push(outputModeLabel(allModes[i]))
    }

    const totalRuns: int = suites.length * allModes.length
    let runIdx: int = 0

    console.log("[headless] START provider=" + provStr
        + " suites=" + suites.length.toString()
        + " modes=" + allModes.length.toString()
        + " rounds=" + benchmarkRounds.toString())

    for (let si: int = 0; si < suites.length; si++) {
        const suite: Suite = suites[si]
        for (let mi: int = 0; mi < allModes.length; mi++) {
            runIdx = runIdx + 1
            console.log("[headless] [" + runIdx.toString() + "/" + totalRuns.toString() + "] "
                + suite + " " + modeLabels[mi] + " rounds=" + benchmarkRounds.toString())
            const result: string = await runAllCases(
                provider, allModes[mi], suite, sm,
                onCase, onStatus, noDelay, onResp, benchmarkRounds
            )
            console.log("[headless] [" + runIdx.toString() + "/" + totalRuns.toString() + "] done: " + result)
        }
    }
    console.log("[headless] ALL DONE — " + totalRuns.toString() + " runs completed")
}
