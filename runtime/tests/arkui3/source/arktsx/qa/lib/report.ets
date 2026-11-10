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
 * CI output: JUnit XML, machine-readable results JSON and wait-duration
 * statistics. The reports render FROM the structured results — never the
 * reverse — so a `<failure>` body is the ExpectFailure JSON itself and the
 * wait stats are the aggregated WaitRecord feed (the qa/perf numbers).
 */

import { ensureDirSync, writeFileSync } from "arktsx.io"
import { percentileUs } from "arktsx.ui"
import { SpecResult } from "./runner"
import { WaitRecord } from "./session"
import { WaitOutcome } from "./wait"

// ---- XML ----

function xmlEscape(text: string): string {
    let out = ""
    for (let i: int = 0; i < text.length; i++) {
        const code = text.charCodeAt(i)
        if (code === 38) { // &
            out += "&amp;"
        } else if (code === 60) { // <
            out += "&lt;"
        } else if (code === 62) { // >
            out += "&gt;"
        } else if (code === 34) { // "
            out += "&quot;"
        } else if (code === 39) { // '
            out += "&apos;"
        } else {
            out += text.substring(i, i + 1)
        }
    }
    return out
}

/**
 * One <testsuite> per spec, one <testcase> per step. A failed step's
 * <failure> message is the human line; its body is the machine-readable
 * ExpectFailure JSON (rendered from the record, so CI can post-process).
 */
export function writeJUnitXml(result: SpecResult, path: string): void {
    ensureDirFor(path)
    let failedCount: int = 0
    for (let i: int = 0; i < result.steps.length; i++) {
        if (!result.steps[i].passed) {
            failedCount++
        }
    }
    let msTotal: int = 0
    for (let i: int = 0; i < result.steps.length; i++) {
        msTotal += result.steps[i].ms
    }
    let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    xml += `<testsuites name="@arktsx/qa" tests="${result.steps.length}" failures="${failedCount}" time="${msTotal / 1000.0}">\n`
    xml += `  <testsuite name="${xmlEscape(result.specName)}" tests="${result.steps.length}" failures="${failedCount}" time="${msTotal / 1000.0}">\n`
    for (let i: int = 0; i < result.steps.length; i++) {
        const step = result.steps[i]
        xml += `    <testcase name="${xmlEscape(`${i + 1}. ${step.name}`)}" classname="${xmlEscape(result.specName)}" time="${step.ms / 1000.0}">`
        if (!step.passed) {
            const message = step.error ?? "step failed"
            xml += `\n      <failure message="${xmlEscape(message)}" type="QaExpectError">`
            if (step.failure !== undefined) {
                xml += xmlEscape(JSON.stringify(step.failure))
            } else {
                xml += xmlEscape(message)
            }
            xml += "</failure>\n    "
        }
        xml += "</testcase>\n"
    }
    xml += "  </testsuite>\n"
    xml += "</testsuites>\n"
    writeFileSync(path, xml)
}

// ---- results JSON ----

/** SpecResult as JSON — the same record the grasp runner replies with. */
export function specResultToJson(result: SpecResult): string {
    return JSON.stringify(result)
}

export function writeResultsJson(result: SpecResult, path: string): void {
    ensureDirFor(path)
    writeFileSync(path, specResultToJson(result))
}

// ---- wait stats ----

export interface WaitStats {
    records: WaitRecord[]
    count: int
    framesTotal: int
    /** satisfied share, 0..100 */
    satisfiedPercent: double
    /** median framesUsed over all records */
    p50: int
    /** 99th percentile framesUsed over all records */
    p99: int
}

/** Aggregate the wait feed — the qa/perf numbers for this run. */
export function waitStats(records: WaitRecord[]): WaitStats {
    // percentile math delegates to the framework's percentileUs — one
    // implementation (qa cannot be imported by the framework, so this
    // direction is the only possible one)
    const frames: long[] = []
    let framesTotal: int = 0
    let satisfied: int = 0
    for (let i: int = 0; i < records.length; i++) {
        frames.push(records[i].framesUsed.toLong())
        framesTotal += records[i].framesUsed
        if (records[i].outcome === WaitOutcome.Satisfied) {
            satisfied++
        }
    }
    // int/int division truncates in ArkTS — through a double (same trap as
    // golden's diff percentage).
    const satisfiedRatio: double = satisfied.toDouble()
    const stats: WaitStats = {
        records: records,
        count: records.length,
        framesTotal: framesTotal,
        satisfiedPercent: records.length > 0 ? satisfiedRatio / records.length * 100.0 : 0.0,
        p50: percentileUs(frames, 0.5.toDouble()).toInt(),
        p99: percentileUs(frames, 0.99.toDouble()).toInt(),
    }
    return stats
}

export function writeWaitStats(records: WaitRecord[], path: string): void {
    ensureDirFor(path)
    writeFileSync(path, JSON.stringify(waitStats(records)))
}

/**
 * Write the full report set for one run into a report directory:
 * junit.xml, results.json, wait-stats.json. Returns the paths.
 */
export function writeSpecReports(result: SpecResult, reportDir: string): ReportPaths {
    const paths: ReportPaths = {
        junit: `${reportDir}/junit.xml`,
        results: `${reportDir}/results.json`,
        waitStats: `${reportDir}/wait-stats.json`,
    }
    writeJUnitXml(result, paths.junit)
    writeResultsJson(result, paths.results)
    writeWaitStats(result.waits, paths.waitStats)
    return paths
}

export interface ReportPaths {
    junit: string
    results: string
    waitStats: string
}

function ensureDirFor(path: string): void {
    const dirEnd = path.lastIndexOf("/")
    if (dirEnd > 0) {
        ensureDirSync(path.substring(0, dirEnd))
    }
}
