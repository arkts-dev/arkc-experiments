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
 * CLI entry for the qa test binary.
 *
 * QA_MODE dispatch:
 *   QA_MODE=spec QA_SPEC=<path> [QA_REPORT_DIR=<dir>] [QA_GOLDEN=generate]
 *     — parse + run one spec headless, write reports, exit 0/1 by result
 *     (parse/env errors exit 2). QA_GOLDEN=generate only writes baselines;
 *     a normal run never mutates them.
 *   default — offline suites + selfhost (the harness entry handles it).
 */

import { Process } from "arktsx.io"
import { parseSpecFile, QaSpec, SpecParseError } from "./spec"
import { lastSpecResult, runSpecHeadless } from "./backend-headless"
import { DEFAULT_REPORT_DIR, SpecRunOptions } from "./runner"
import { writeSpecReports } from "./report"

/**
 * Handle the CLI dispatch. Returns true when a QA_MODE was handled and the
 * process is exiting on its own; false when the caller should continue
 * with the regular test entry.
 */
export function qaCliMain(): boolean {
    const process = Process.current()
    const mode = process.getEnv("QA_MODE")
    if (mode.length === 0 || mode === "self") {
        return false
    }
    if (mode !== "spec") {
        console.error(`[QA CLI] unknown QA_MODE '${mode}' (expected 'spec' or 'self')`)
        new StdProcess.ProcessManager().exit(2)
        return true
    }

    const specPath = process.getEnv("QA_SPEC")
    if (specPath.length === 0) {
        console.error("[QA CLI] QA_MODE=spec needs QA_SPEC=<path to a spec json>")
        new StdProcess.ProcessManager().exit(2)
        return true
    }

    let parsed: QaSpec | undefined = undefined
    try {
        parsed = parseSpecFile(specPath)
    } catch (e) {
        if (e instanceof SpecParseError) {
            console.error(`[QA CLI] spec parse failed: ${e.message}`)
        } else {
            console.error(`[QA CLI] spec load failed: ${(e as Error).message}`)
        }
        new StdProcess.ProcessManager().exit(2)
        return true
    }

    const reportDir = process.getEnv("QA_REPORT_DIR")
    const runOptions: SpecRunOptions = {
        goldenGenerate: process.getEnv("QA_GOLDEN") === "generate",
        reportDir: reportDir.length > 0 ? reportDir : DEFAULT_REPORT_DIR,
    }

    const spec: QaSpec = parsed!
    const exitCode = runSpecHeadless(spec, runOptions)
    const result = lastSpecResult()
    if (result !== undefined) {
        console.log(
            `[QA SPEC ${result.specName}] ${result.passed ? "PASSED" : "FAILED"} — ` +
            `${result.steps.length} steps, ${result.framesTotal} frames waited`)
        const paths = writeSpecReports(result, runOptions.reportDir!)
        console.log(`[QA SPEC ${result.specName}] reports: ${paths.junit}, ${paths.results}, ${paths.waitStats}`)
    }
    new StdProcess.ProcessManager().exit(exitCode)
    return true
}
