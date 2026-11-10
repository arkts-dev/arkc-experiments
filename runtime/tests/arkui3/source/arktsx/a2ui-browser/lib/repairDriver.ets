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
 * The aesthetics repair loop: assess the settled case, apply every expressible
 * mechanical fix (AestheticFix → jsonx edit via hintApply), re-render, re-assess,
 * iterate — the scorecard's P1 exit condition. Runs one case per process, batch
 * mode (no A2UI_PACE_MS pacing: the loop compares settled states, not streaming
 * behavior). Emits per-iteration reports plus one [A2UI-REPAIR] summary line the
 * repair aggregator folds into a before/after baseline.
 */

import { Dispatcher, ensureDirSync, writeFileSync, Process } from "arktsx.io"
import { ApplicationContext, ApplicationControl, RunApplication } from "arktsx.ui"
import { FrameData } from "arktsx.graphics"
import {
    AestheticSeverity,
    AestheticViolation,
    AestheticsReport,
    allAxes,
    assessCase,
    axisName,
    reportToJSON,
    reportToJSONLine,
} from "arktsx.aesthetics"
import { BlockingChunkReader, loadCase, QuiesceState, waitQuiescentThen } from "arktsx.a2ui"
import { A2uiStreamHost, StreamSource } from "./streamHost"
import {
    buildCaseComponentIndex,
    CaseComponentIndex,
    isHintExpressible,
    transformCaseMessages,
} from "./hintApply"
import {
    baseName,
    buildResultJson,
    classify,
    Classification,
    relativize,
    SweepOptions,
} from "./sweepDriver"

const AESTHETICS_DIR = "build/aesthetics"
const MIN_SETTLE_MS: int = 1000
const MAX_SETTLE_MS: int = 5000

// Same pattern as sweepDriver: set before exitApp, the trailing Process.exit()
// after RunApplication returns terminates with this code.
let processExitCode: int = 0

/** Stable identity of a fix across iterations (dedupe + no-progress detection). */
function fixKey(v: AestheticViolation): string {
    const fix = v.fix
    if (fix === undefined) return ""
    return fix.field + ":" + fix.targetId + ":" + fix.value
}

/** Violations whose fix the case's own catalog can express as a valid edit. */
export function selectFixable(violations: AestheticViolation[], index: CaseComponentIndex): AestheticViolation[] {
    const out: AestheticViolation[] = []
    for (let i = 0; i < violations.length; i++) {
        if (isHintExpressible(violations[i], index)) out.push(violations[i])
    }
    return out
}

function fixSetKey(violations: AestheticViolation[]): string {
    const keys: string[] = []
    for (let i = 0; i < violations.length; i++) keys.push(fixKey(violations[i]))
    keys.sort()
    return keys.join(";")
}

function countGates(report: AestheticsReport | undefined): int {
    if (report === undefined) return 0
    let gates: int = 0
    for (let i = 0; i < report.violations.length; i++) {
        if (report.violations[i].severity === AestheticSeverity.GATE) gates++
    }
    return gates
}

function phaseJson(report: AestheticsReport | undefined): jsonx.JsonElement {
    const phase: jsonx.JsonElement = new jsonx.JsonElement()
    const axes: jsonx.JsonElement = new jsonx.JsonElement()
    if (report !== undefined) {
        const axisList = allAxes()
        for (let i = 0; i < axisList.length; i++) {
            axes.setElement(axisName(axisList[i]), jsonx.JsonElement.createDouble(report.scoreFor(axisList[i])))
        }
    }
    phase.setElement("axes", axes)
    phase.setElement(
        "violations",
        jsonx.JsonElement.createInteger(report === undefined ? 0 : report.violations.length))
    phase.setElement("gates", jsonx.JsonElement.createInteger(countGates(report)))
    return phase
}

function buildRepairJson(
    rel: string,
    status: string,
    reason: string,
    repairPasses: int,
    appliedFixes: int,
    unfixable: int,
    fixpoint: boolean,
    before: AestheticsReport | undefined,
    after: AestheticsReport | undefined
): string {
    const root: jsonx.JsonElement = new jsonx.JsonElement()
    root.setElement("path", jsonx.JsonElement.createString(rel))
    root.setElement("status", jsonx.JsonElement.createString(status))
    root.setElement("reason", jsonx.JsonElement.createString(reason))
    root.setElement("iterations", jsonx.JsonElement.createInteger(repairPasses))
    root.setElement("appliedFixes", jsonx.JsonElement.createInteger(appliedFixes))
    root.setElement("unfixable", jsonx.JsonElement.createInteger(unfixable))
    root.setElement("fixpoint", jsonx.JsonElement.createBoolean(fixpoint))
    root.setElement("before", phaseJson(before))
    root.setElement("after", phaseJson(after))
    return JSON.stringifyJsonElement(root)
}

function maxRepairIterations(): int {
    const v = Process.current().getEnv("A2UI_REPAIR_MAX_ITERS")
    if (v.length === 0) return 3
    const parsed = parseInt(v)
    if (isNaN(parsed) || parsed < 0) return 3
    return parsed.toInt()
}

class RepairLoopDriver {
    private rel: string
    private messages: string[]
    private peakCount: int
    private bytes: int
    private source: StreamSource
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private readonly emptyThreshold: int
    private readonly maxPasses: int
    private componentIndex: CaseComponentIndex | undefined = undefined
    private classified: Classification = { status: "OK", reason: "" }
    /** Set for load failures: skip classification, report the preset verdict. */
    private preset: Classification | undefined = undefined
    private peakSemLen: int = 0
    private quiesce: QuiesceState = { lastDigest: 0, lastSem: "" }
    private reportBefore: AestheticsReport | undefined = undefined
    private reportAfter: AestheticsReport | undefined = undefined
    private repairPasses: int = 0
    private appliedFixes: int = 0
    private fixpoint: boolean = false
    private previousFixSet: string = ""

    constructor(
        rel: string,
        messages: string[],
        peakCount: int,
        bytes: int,
        source: StreamSource,
        control: ApplicationControl,
        dispatcher: Dispatcher,
        emptyThreshold: int,
        preset?: Classification
    ) {
        this.rel = rel
        this.messages = messages
        this.peakCount = peakCount
        this.bytes = bytes
        this.source = source
        this.control = control
        this.dispatcher = dispatcher
        this.emptyThreshold = emptyThreshold
        this.maxPasses = maxRepairIterations()
        this.preset = preset
    }

    start(): void {
        for (let i = 0; i < this.peakCount; i++) this.source.reader.push(this.messages[i])
        this.dispatcher.setTimeout(() => { this.drainPeak() }, 50)
    }

    private drainPeak(): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            if (!this.source.reader.isDrained()) {
                this.dispatcher.setTimeout(() => { this.drainPeak() }, 0)
                return
            }
            waitQuiescentThen(this.control, this.dispatcher, this.quiesce, () => { this.capturePeak() }, 0, MIN_SETTLE_MS, MAX_SETTLE_MS)
            return
        })
    }

    private capturePeak(): void {
        this.control.getFrameDataThen((_frame: FrameData | undefined, sem: string | undefined) => {
            const s = sem ?? ""
            const preset = this.preset
            if (preset !== undefined) {
                this.classified = preset
            } else {
                this.classified = classify(s, this.emptyThreshold)
            }
            this.peakSemLen = s.length
            const report = this.assessCurrent()
            console.log("[A2UI-REPAIR-ITER " + this.repairPasses.toString() + "] "
                + (report === undefined ? "{}" : reportToJSONLine(report)))
            this.dumpIterationReport(report)
            if (this.reportBefore === undefined) this.reportBefore = report
            this.reportAfter = report ?? this.reportAfter
            if (!this.repairStep(report)) {
                this.replayTail()
            }
        }, { captureSemantics: true })
    }

    /** Assess the settled case tree; undefined when nothing measurable rendered. */
    private assessCurrent(): AestheticsReport | undefined {
        const rootNode = this.control.getRootComponentNode()
        if (rootNode === undefined) return undefined
        return assessCase(rootNode, "root", this.rel, [])
    }

    /**
     * One repair decision. Returns true when another render pass was scheduled
     * (the caller must not finish); false when the loop is done. Stops on: no
     * expressible fixes, a repeated fix set (no progress — the edits already in
     * place did not clear the violations), or the iteration cap.
     */
    private repairStep(report: AestheticsReport | undefined): boolean {
        if (report === undefined) return false
        if (this.repairPasses >= this.maxPasses) return false
        // Field narrowing does not survive the guard — bind the index to a local.
        let index = this.componentIndex
        if (index === undefined) {
            index = buildCaseComponentIndex(this.messages)
            this.componentIndex = index
        }
        const componentIndex: CaseComponentIndex = index
        const fixable = selectFixable(report.violations, componentIndex)
        const setKey = fixSetKey(fixable)
        if (fixable.length === 0 || setKey === this.previousFixSet) {
            this.fixpoint = setKey.length > 0 && setKey === this.previousFixSet
            return false
        }
        this.messages = transformCaseMessages(this.messages, fixable)
        this.appliedFixes += fixable.length
        this.previousFixSet = setKey
        this.repairPasses++
        // Fresh surfaces for the re-render (FileSetDriver's between-files reset)
        this.source.manager?.cleanup()
        for (let i = 0; i < this.peakCount; i++) this.source.reader.push(this.messages[i])
        this.dispatcher.setTimeout(() => { this.drainPeak() }, 50)
        return true
    }

    private replayTail(): void {
        for (let i = this.peakCount; i < this.messages.length; i++) this.source.reader.push(this.messages[i])
        if (this.peakCount >= this.messages.length) {
            this.finish()
            return
        }
        this.dispatcher.setTimeout(() => { this.drainTail() }, 0)
    }

    private drainTail(): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            if (!this.source.reader.isDrained()) {
                this.dispatcher.setTimeout(() => { this.drainTail() }, 0)
                return
            }
            this.finish()
        })
    }

    private finish(): void {
        let unfixable: int = 0
        const after = this.reportAfter
        if (after !== undefined) {
            for (let i = 0; i < after.violations.length; i++) {
                if (after.violations[i].fix === undefined) unfixable++
            }
        }
        console.log("[A2UI-REPAIR] " + buildRepairJson(
            this.rel,
            this.classified.status,
            this.classified.reason,
            this.repairPasses,
            this.appliedFixes,
            unfixable,
            this.fixpoint,
            this.reportBefore,
            this.reportAfter
        ))
        console.log("[A2UI-STATUS] " + this.classified.status + " " + this.rel)
        console.log("[A2UI-JSON] " + buildResultJson(
            this.rel, this.classified.status, this.classified.reason, this.bytes, this.peakSemLen))
        processExitCode = (this.classified.status === "OK" || this.classified.status === "EMPTY") ? 0 : 1
        this.control.exitApp(processExitCode)
    }

    private dumpIterationReport(report: AestheticsReport | undefined): void {
        if (report === undefined) return
        if (Process.current().getEnv("A2UI_DUMP_REPORTS") !== "1") return
        try {
            ensureDirSync(AESTHETICS_DIR)
            writeFileSync(
                AESTHETICS_DIR + "/" + baseName(this.rel) + "-iter" + this.repairPasses.toString() + ".json",
                reportToJSON(report))
        } catch (e) {
            console.log("[A2UI-REPAIR] report dump failed " + this.rel + ": " + e)
        }
    }
}

/**
 * Run exactly one file through the repair loop in a fresh headless app. Prints:
 *   [A2UI-REPAIR-ITER n] <report json>   per assessment (0 = pristine case)
 *   [A2UI-REPAIR] {path, iterations, appliedFixes, before, after, ...}
 *   [A2UI-STATUS] / [A2UI-JSON]          same classification lines as sweep-one
 */
export function runOneFileRepair(file: string, baseDir: string, options: SweepOptions): void {
    const rel = relativize(file, baseDir)
    const loaded = loadCase(file)
    const streamSource = new StreamSource(new BlockingChunkReader())
    RunApplication((ctx: ApplicationContext) => A2uiStreamHost(ctx, streamSource), {
        appTitle: "a2ui-sweep-repair",
        frameWidth: options.frameWidth,
        frameHeight: options.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            if (!loaded.ok) {
                console.log("[A2UI-STATUS] PARSE_ERROR " + rel)
                console.log("[A2UI-JSON] " + buildResultJson(rel, "PARSE_ERROR", loaded.error, 0, 0))
                // exitApp throws before the first window exists, so the failure
                // rides the normal lifecycle: empty stream, preset verdict, exit
                // at the first settled frame.
                new RepairLoopDriver(
                    rel, [], 0, 0,
                    streamSource, control, app.getDispatcher(), options.emptyThreshold,
                    { status: "PARSE_ERROR", reason: loaded.error }
                ).start()
                return
            }
            new RepairLoopDriver(
                rel, loaded.messages, loaded.peakCount, loaded.bytes,
                streamSource, control, app.getDispatcher(), options.emptyThreshold
            ).start()
        },
    })
    new StdProcess.ProcessManager().exit(processExitCode)
}
