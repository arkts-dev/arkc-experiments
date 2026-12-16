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
 * The harness's output contract — one verdict per case. The three headline
 * fields the harness exists to produce: the feature vector, the overall
 * score, and the actionable improvement suggestions in text. Everything
 * else is evidence (axes, gates, layer statuses) for the baseline check.
 */

import {
    AestheticSeverity,
    AestheticViolation,
    allAxes,
    axisName,
    FEATURE_VECTOR_VERSION,
    featureMask,
    featureVector,
    featureVectorNames,
    JudgeFinding,
    JudgementReport,
    repairPrompt,
    severityName
} from "arktsx.aesthetics"

export const VERDICT_SCHEMA: string = "ui-measure-verdict/1"

export const STATUS_OK: string = "OK"
export const STATUS_CRASH: string = "CRASH"
export const STATUS_EMPTY: string = "EMPTY"
export const STATUS_PARSE_ERROR: string = "PARSE_ERROR"
export const STATUS_ASSESS_ERROR: string = "ASSESS_ERROR"

/** One case's measurement: identity + render outcome + the cascade judgement. */
export class MeasureVerdict {
    readonly caseName: string
    readonly profile: string
    readonly theme: string
    readonly status: string
    readonly reason: string
    readonly report: JudgementReport | undefined
    readonly artifactPng: string
    readonly artifactTree: string

    constructor(
        caseName: string,
        profile: string,
        theme: string,
        status: string,
        reason: string,
        report: JudgementReport | undefined,
        artifactPng: string,
        artifactTree: string
    ) {
        this.caseName = caseName
        this.profile = profile
        this.theme = theme
        this.status = status
        this.reason = reason
        this.report = report
        this.artifactPng = artifactPng
        this.artifactTree = artifactTree
    }
}

export function verdictToJSON(verdict: MeasureVerdict): string {
    const root = new jsonx.JsonElement()
    root.setElement("schema", jsonx.JsonElement.createString(VERDICT_SCHEMA))
    root.setElement("case", jsonx.JsonElement.createString(verdict.caseName))
    root.setElement("profile", jsonx.JsonElement.createString(verdict.profile))
    root.setElement("theme", jsonx.JsonElement.createString(verdict.theme))
    root.setElement("status", jsonx.JsonElement.createString(verdict.status))
    root.setElement("reason", jsonx.JsonElement.createString(verdict.reason))

    const report = verdict.report
    if (report !== undefined) {
        const names = featureVectorNames()
        const values = featureVector(report)
        const mask = featureMask(report)
        const vector = new jsonx.JsonElement()
        vector.setElement("version", jsonx.JsonElement.createInteger(FEATURE_VECTOR_VERSION))
        appendStringArray(vector, "names", names)
        appendDoubleArray(vector, "values", values)
        appendDoubleArray(vector, "mask", mask)
        root.setElement("featureVector", vector)

        const axes = new jsonx.JsonElement()
        const axesList = allAxes()
        for (let i = 0; i < axesList.length; i++) {
            const name = axisName(axesList[i])
            const value = report.axes.get(name)
            axes.setElement(name, jsonx.JsonElement.createDouble(value === undefined ? -1.0 : value))
        }
        root.setElement("axes", axes)

        const overall = new jsonx.JsonElement()
        overall.setElement("composite", jsonx.JsonElement.createDouble(report.composite))
        overall.setElement("assessedAxes", jsonx.JsonElement.createInteger(report.assessedAxesCount()))
        overall.setElement("totalAxes", jsonx.JsonElement.createInteger(allAxes().length))
        const composites = new jsonx.JsonElement()
        const regionalComposites = report.regionalComposites()
        composites.setElement("us", jsonx.JsonElement.createDouble(regionalComposites[0]))
        composites.setElement("eu", jsonx.JsonElement.createDouble(regionalComposites[1]))
        composites.setElement("cn", jsonx.JsonElement.createDouble(regionalComposites[2]))
        composites.setElement("jp", jsonx.JsonElement.createDouble(regionalComposites[3]))
        overall.setElement("regionalComposites", composites)
        const distances = new jsonx.JsonElement()
        const regionalDistances = report.regionalDistances()
        distances.setElement("us", jsonx.JsonElement.createDouble(regionalDistances[0]))
        distances.setElement("eu", jsonx.JsonElement.createDouble(regionalDistances[1]))
        distances.setElement("cn", jsonx.JsonElement.createDouble(regionalDistances[2]))
        distances.setElement("jp", jsonx.JsonElement.createDouble(regionalDistances[3]))
        overall.setElement("regionalDistances", distances)
        root.setElement("overall", overall)

        const gates: jsonx.JsonElement[] = []
        for (let i = 0; i < report.gatesTripped.length; i++) {
            gates.push(jsonx.JsonElement.createString(report.gatesTripped[i]))
        }
        root.setElement("gates", jsonx.JsonElement.createArray(gates))

        const layers = new jsonx.JsonElement()
        const layerNames = ["l0", "l1", "l2", "l3"]
        for (let i = 0; i < layerNames.length; i++) {
            const status = report.layers.get(layerNames[i])
            layers.setElement(layerNames[i], jsonx.JsonElement.createString(status === undefined ? "skipped" : status))
        }
        root.setElement("layers", layers)

        root.setElement("suggestions", suggestionsJSON(report))
        root.setElement("suggestionsText", jsonx.JsonElement.createString(repairPrompt(report)))
        root.setElement("judgeSummary", jsonx.JsonElement.createString(report.judgeSummary))
    } else {
        root.setElement("featureVector", emptyVectorJSON())
        root.setElement("axes", new jsonx.JsonElement())
        root.setElement("overall", new jsonx.JsonElement())
        root.setElement("gates", jsonx.JsonElement.createArray([]))
        root.setElement("layers", new jsonx.JsonElement())
        root.setElement("suggestions", jsonx.JsonElement.createArray([]))
        root.setElement("suggestionsText", jsonx.JsonElement.createString(""))
        root.setElement("judgeSummary", jsonx.JsonElement.createString(""))
    }

    const artifacts = new jsonx.JsonElement()
    artifacts.setElement("png", jsonx.JsonElement.createString(verdict.artifactPng))
    artifacts.setElement("tree", jsonx.JsonElement.createString(verdict.artifactTree))
    root.setElement("artifacts", artifacts)
    return JSON.stringifyJsonElement(root)
}

/** Suggestions most severe first — GATE before WARN before INFO, stable within a severity. */
export function sortedSuggestions(report: JudgementReport): (AestheticViolation | JudgeFinding)[] {
    const merged: (AestheticViolation | JudgeFinding)[] = []
    for (let i = 0; i < report.violations.length; i++) merged.push(report.violations[i])
    for (let i = 0; i < report.judgeFindings.length; i++) merged.push(report.judgeFindings[i])
    // @SuppressWarnings("union-property")
    const severityOf = (entry: AestheticViolation | JudgeFinding): int => entry.severity.valueOf()
    for (let i = 0; i < merged.length; i++) {
        for (let j = i + 1; j < merged.length; j++) {
            if (severityOf(merged[j]) > severityOf(merged[i])) {
                const swap = merged[i]
                merged[i] = merged[j]
                merged[j] = swap
            }
        }
    }
    return merged
}

/** Axes only the L3 vision judge can measure — absent in the default run. */
const QUALITATIVE_AXES: string[] = ["typography", "hierarchy", "affordance", "fit", "consistency", "churn"]

function hasQualitativeAxes(report: JudgementReport): boolean {
    for (let i = 0; i < QUALITATIVE_AXES.length; i++) {
        const value = report.axes.get(QUALITATIVE_AXES[i])
        if (value !== undefined && value >= 0.0) return true
    }
    return false
}

/** Human-facing multi-line summary (stdout); the JSON line above is the machine dialect. */
export function summarizeVerdict(verdict: MeasureVerdict): string {
    let text = `case ${verdict.caseName} [${verdict.status}] profile=${verdict.profile} theme=${verdict.theme}`
    if (verdict.reason.length > 0) {
        text += ` :: ${verdict.reason}`
    }
    const report = verdict.report
    if (report !== undefined) {
        const gates = report.gatesTripped.length === 0 ? "none" : report.gatesTripped.join(", ")
        text += `\n  composite ${report.composite.toFixed(2)} (${report.assessedAxesCount()}/${allAxes().length} axes assessed; us ${report.regionalComposites()[0].toFixed(2)}` +
            ` eu ${report.regionalComposites()[1].toFixed(2)}` +
            ` cn ${report.regionalComposites()[2].toFixed(2)}` +
            ` jp ${report.regionalComposites()[3].toFixed(2)})` +
            ` gates: ${gates}`
        if (!hasQualitativeAxes(report)) {
            text += `\n  note: qualitative axes (typography/hierarchy/affordance/fit/consistency/churn) not assessed — L3 vision judge off`
        }
        const suggestions = sortedSuggestions(report)
        const shown = Math.min(suggestions.length, 5)
        for (let i = 0; i < shown; i++) {
            const entry = suggestions[i]
            const id = entry instanceof AestheticViolation ? entry.componentId : entry.id
            // @SuppressWarnings("union-property")
            text += `\n  - [${severityName(entry.severity)}/${axisName(entry.axis)}] ${id}: ${entry.directive}`
        }
        if (suggestions.length > shown) {
            text += `\n  … ${suggestions.length - shown} more suggestion(s)`
        }
    }
    return text
}

function suggestionsJSON(report: JudgementReport): jsonx.JsonElement {
    const entries: jsonx.JsonElement[] = []
    const suggestions = sortedSuggestions(report)
    for (let i = 0; i < suggestions.length; i++) {
        const entry = suggestions[i]
        const id = entry instanceof AestheticViolation ? entry.componentId : entry.id
        const record = new jsonx.JsonElement()
        // @SuppressWarnings("union-property")
        record.setElement("severity", jsonx.JsonElement.createString(severityName(entry.severity)))
        // @SuppressWarnings("union-property")
        record.setElement("axis", jsonx.JsonElement.createString(axisName(entry.axis)))
        record.setElement("componentId", jsonx.JsonElement.createString(id))
        // @SuppressWarnings("union-property")
        record.setElement("rule", jsonx.JsonElement.createString(entry.rule))
        // @SuppressWarnings("union-property")
        record.setElement("observed", jsonx.JsonElement.createString(entry.observed))
        // @SuppressWarnings("union-property")
        record.setElement("expected", jsonx.JsonElement.createString(entry.expected))
        // @SuppressWarnings("union-property")
        record.setElement("directive", jsonx.JsonElement.createString(entry.directive))
        entries.push(record)
    }
    return jsonx.JsonElement.createArray(entries)
}

function emptyVectorJSON(): jsonx.JsonElement {
    const vector = new jsonx.JsonElement()
    vector.setElement("version", jsonx.JsonElement.createInteger(FEATURE_VECTOR_VERSION))
    appendStringArray(vector, "names", featureVectorNames())
    const absent = featureVectorNames()
    const minusOne: double[] = []
    for (let i = 0; i < absent.length; i++) minusOne.push(-1.0)
    appendDoubleArray(vector, "values", minusOne)
    appendDoubleArray(vector, "mask", minusOne)
    return vector
}

function appendStringArray(target: jsonx.JsonElement, key: string, values: string[]): void {
    const items: jsonx.JsonElement[] = []
    for (let i = 0; i < values.length; i++) {
        items.push(jsonx.JsonElement.createString(values[i]))
    }
    target.setElement(key, jsonx.JsonElement.createArray(items))
}

function appendDoubleArray(target: jsonx.JsonElement, key: string, values: double[]): void {
    const items: jsonx.JsonElement[] = []
    for (let i = 0; i < values.length; i++) {
        items.push(jsonx.JsonElement.createDouble(values[i]))
    }
    target.setElement(key, jsonx.JsonElement.createArray(items))
}
