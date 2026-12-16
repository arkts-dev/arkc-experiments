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
 * The cascade orchestrator — L0 geometry → L1 pixels → L2 local neural prior
 * → L3 vision judge, cheap layers first, gates before scores, one merged
 * judgement per screen. L0 is authoritative where it measured; later layers
 * fill still-unassessed axes.
 */

import { HttpClientInterface } from "arktsx.http-client"
import {
    AestheticSeverity,
    AestheticViolation,
    AestheticFix,
    AestheticAxis,
    allAxes,
    axisName,
    severityName,
    MeasuredBox
} from "./types"
import { assessBoxes } from "./metrics"
import { reportFromGeometry } from "./report"
import {
    AestheticProfile,
    AestheticProfileId,
    distanceFromAxesToTarget,
    getAestheticProfile,
    weightedComposite
} from "./profiles"
import { PixelFrame } from "./pixel-frame"
import { assessPixels } from "./pixel-metrics"
import { LocalAestheticScorer } from "./local-scorer"
import { GuidelineEnsemble } from "./guideline-scorer"
import { UiElement, Yolov8UiDetector, isInteractiveClass, uiClassName } from "./ui-detector"
import { UiDetection } from "./types"
import {
    JudgedScreen,
    JudgeFinding,
    PairwiseVerdict,
    VisionJudge,
    VisionJudgeConfig,
    visionJudgeConfigFromEnv
} from "./vision-judge"

/** Everything one screen can offer the cascade; every input is optional. */
export class CascadeInput {
    screenId: string
    /** L0: laid-out boxes from a walker (e.g. AestheticsWalker.collect). */
    boxes: MeasuredBox[] | undefined = undefined
    screenW: double = 0.0
    screenH: double = 0.0
    spacingSteps: double[] = [4, 8, 12, 16, 24, 32]
    /** L1/L2: rendered pixels. */
    frame: PixelFrame | undefined = undefined
    /** L3: JPEG payload when the caller already encoded one. */
    jpegBase64: string | undefined = undefined
    /** Citation vocabulary for the judge (jsonx component ids). */
    componentIds: string[] = []
    /** What the screen was supposed to show. */
    intent: string = ""
    /** Free text describing the profile's preferred aesthetics (sent to the judge). */
    aestheticPreference: string = ""

    constructor(screenId: string) {
        this.screenId = screenId
    }
}

export class CascadeConfig {
    profile: AestheticProfileId = AestheticProfileId.US
    runL0: boolean = true
    runL1: boolean = true
    runL2: boolean = true
    runL3: boolean = true
    /** Judge wiring; derived from the environment when left undefined. */
    judge: VisionJudgeConfig | undefined = undefined
    /** L2 model weights; empty paths leave L2 skipped. */
    l2ParamPath: string = ""
    l2BinPath: string = ""
    /**
     * L2 guideline-ensemble weights dir ({Apple,Google,Huawei,Microsoft,
     * Samsung}.{param,bin} — the parity-converted SPbU vendor classifiers).
     * Wins over l2ParamPath/l2BinPath and the NIMA default when set.
     */
    l2EnsembleDir: string = ""
    /** YOLOv8 UI-detector weights (optional; feeds the affordance axis). */
    yoloParamPath: string = ""
    yoloBinPath: string = ""
    /**
     * Run L2/L3 even when a gate trips. Gates stay reported in
     * `gatesTripped` and the layer statuses say they were overridden — the
     * override buys the LLM's opinion about a structurally failed screen, it
     * does not clear the failure.
     */
    ignoreGates: boolean = false

    constructor() {
    }
}

/** One merged judgement: the full axis vector, directives, layer statuses. */
export class JudgementReport {
    readonly screenId: string
    readonly profile: string
    readonly axes: Map<string, double>
    readonly violations: AestheticViolation[]
    readonly judgeFindings: JudgeFinding[]
    readonly judgeSummary: string
    readonly discardedFindings: int
    readonly neuralPrior: double
    /** L1 ink coverage in 0..1, or -1 when L1 did not run. */
    readonly coverage: double
    /** L1 mean saturation in 0..1, or -1 when L1 had no opaque pixels. */
    readonly meanSaturation: double
    readonly gatesTripped: string[]
    readonly composite: double
    readonly layers: Map<string, string>
    /** YOLOv8 UI-element inventory (empty when L2b did not run). */
    readonly detections: UiDetection[]

    constructor(
        screenId: string,
        profile: string,
        axes: Map<string, double>,
        violations: AestheticViolation[],
        judgeFindings: JudgeFinding[],
        judgeSummary: string,
        discardedFindings: int,
        neuralPrior: double,
        coverage: double,
        meanSaturation: double,
        gatesTripped: string[],
        composite: double,
        layers: Map<string, string>,
        detections: UiDetection[] = []
    ) {
        this.screenId = screenId
        this.profile = profile
        this.axes = axes
        this.violations = violations
        this.judgeFindings = judgeFindings
        this.judgeSummary = judgeSummary
        this.discardedFindings = discardedFindings
        this.neuralPrior = neuralPrior
        this.coverage = coverage
        this.meanSaturation = meanSaturation
        this.gatesTripped = gatesTripped
        this.composite = composite
        this.layers = layers
        this.detections = detections
    }

    scoreFor(axis: AestheticAxis): double {
        const value = this.axes.get(axisName(axis))
        if (value === undefined) {
            return -1.0
        }
        return value
    }

    /** How many of the 13 axes carry a measured value (>= 0). The complement
     *  are the axes the default L0/L1 layers cannot observe — surfaced so a
     *  composite is never read as "all 13 axes". */
    assessedAxesCount(): int {
        let count = 0
        const axesList = allAxes()
        for (let i = 0; i < axesList.length; i++) {
            if (this.scoreFor(axesList[i]) >= 0.0) count++
        }
        return count
    }

    /**
     * The composite under ALL FOUR regional profiles, in enum order
     * (us, eu, cn, jp) — the "how beautiful is this screen through each
     * cultural lens" view. Derived on demand (a pure function of the axes
     * and the profile weights): stored vectors never embed opinion weights.
     */
    regionalComposites(): double[] {
        return [
            weightedComposite(this.axes, getAestheticProfile(AestheticProfileId.US)),
            weightedComposite(this.axes, getAestheticProfile(AestheticProfileId.EU)),
            weightedComposite(this.axes, getAestheticProfile(AestheticProfileId.CN)),
            weightedComposite(this.axes, getAestheticProfile(AestheticProfileId.JP))
        ]
    }

    /** Distances to each regional target vector, in enum order (-1 = nothing assessed). */
    regionalDistances(): double[] {
        return [
            distanceFromAxesToTarget(this.axes, AestheticProfileId.US),
            distanceFromAxesToTarget(this.axes, AestheticProfileId.EU),
            distanceFromAxesToTarget(this.axes, AestheticProfileId.CN),
            distanceFromAxesToTarget(this.axes, AestheticProfileId.JP)
        ]
    }
}

const LAYER_RAN: string = "ran"
const LAYER_SKIPPED: string = "skipped"
const LAYER_FAILED: string = "failed"

// The vendored NIMA MobileNet weights (arktsx/cv/models) are L2's default, so
// the neural prior works out of the box on a workspace checkout. An explicit
// CascadeConfig path or the AESTHETICS_L2_{PARAM,BIN} env override wins when
// set; these constants only fill the empty case.
const DEFAULT_L2_PARAM_PATH: string = "../cv/models/aesthetic_nima.param"
const DEFAULT_L2_BIN_PATH: string = "../cv/models/aesthetic_nima.bin"

export class AestheticsCascade {
    private profile: AestheticProfile
    private config: CascadeConfig
    private judge: VisionJudge | undefined = undefined
    private judgeConfig: VisionJudgeConfig | undefined = undefined
    private scorer: LocalAestheticScorer | undefined = undefined
    private scorerLoaded: boolean = false
    private ensemble: GuidelineEnsemble | undefined = undefined
    private ensembleLoaded: boolean = false
    private detector: Yolov8UiDetector | undefined = undefined
    private detectorLoaded: boolean = false

    constructor(httpClient: HttpClientInterface | undefined, config: CascadeConfig) {
        this.config = config
        this.profile = getAestheticProfile(config.profile)
        const judgeConfig = config.judge !== undefined ? config.judge : visionJudgeConfigFromEnv()
        if (config.runL3 && judgeConfig !== undefined && httpClient !== undefined) {
            this.judgeConfig = judgeConfig
            this.judge = new VisionJudge(httpClient, judgeConfig)
        }
        if (config.runL2 && config.l2EnsembleDir.length > 0) {
            // Parity-converted SPbU vendor ensemble — wins over the single-model
            // paths (explicit param/bin and the NIMA default).
            this.ensemble = new GuidelineEnsemble(config.l2EnsembleDir)
        } else if (config.runL2) {
            const l2Param = config.l2ParamPath.length > 0 ? config.l2ParamPath : DEFAULT_L2_PARAM_PATH
            const l2Bin = config.l2BinPath.length > 0 ? config.l2BinPath : DEFAULT_L2_BIN_PATH
            this.scorer = new LocalAestheticScorer(l2Param, l2Bin)
        }
        if (config.yoloParamPath.length > 0 && config.yoloBinPath.length > 0) {
            this.detector = new Yolov8UiDetector()
        }
    }

    async assess(input: CascadeInput): Promise<JudgementReport> {
        const axes = new Map<string, double>()
        for (let i = 0; i < allAxes().length; i++) {
            axes.set(axisName(allAxes()[i]), -1.0)
        }
        const violations: AestheticViolation[] = []
        const gates: string[] = []
        let detections: UiDetection[] = []
        const layers = new Map<string, string>()

        // ---- L0: tree geometry ------------------------------------------------
        const boxes = input.boxes
        if (this.config.runL0 && boxes !== undefined && boxes.length > 0) {
            const assessment = assessBoxes(
                boxes,
                input.screenW,
                input.screenH,
                input.spacingSteps
            )
            const report = reportFromGeometry(input.screenId, assessment)
            const axesList = allAxes()
            for (let i = 0; i < axesList.length; i++) {
                const name = axisName(axesList[i])
                const value = report.scores.get(name)
                if (value !== undefined && value >= 0.0) {
                    axes.set(name, value)
                }
            }
            this.mergeViolations(violations, report.violations, gates)
            layers.set("l0", LAYER_RAN)
        } else {
            layers.set("l0", `${LAYER_SKIPPED}: no boxes`)
        }

        // ---- L1: pixel heuristics ---------------------------------------------
        const frame = input.frame
        let l1Coverage: double = -1.0
        let l1Saturation: double = -1.0
        if (this.config.runL1 && frame !== undefined) {
            try {
                const assessment = assessPixels(frame, this.profile, input.spacingSteps)
                this.fillIfUnassessed(axes, AestheticAxis.ALIGNMENT, assessment.alignment)
                this.fillIfUnassessed(axes, AestheticAxis.DENSITY, assessment.density)
                this.fillIfUnassessed(axes, AestheticAxis.SPACING, assessment.spacing)
                this.fillIfUnassessed(axes, AestheticAxis.COLOR, assessment.color)
                l1Coverage = assessment.coverage
                l1Saturation = assessment.meanSaturation
                this.mergeViolations(violations, assessment.violations, gates)
                layers.set("l1", LAYER_RAN)
            } catch (brokenFrame) {
                layers.set("l1", `${LAYER_FAILED}: ${errorText(brokenFrame)}`)
            }
        } else {
            layers.set("l1", `${LAYER_SKIPPED}: no frame`)
        }

        // ---- gates before scores: hard failures skip the expensive layers -----
        // The layer status names WHICH gate, so "skipped: gate" is never a
        // mystery: the rules are right there in the report.
        if (gates.length > 0 && !this.config.ignoreGates) {
            layers.set("l2", `${LAYER_SKIPPED}: gate (${gates.join(", ")})`)
            layers.set("l3", `${LAYER_SKIPPED}: gate (${gates.join(", ")})`)
            return this.buildReport(input.screenId, axes, violations, [], "", 0, -1.0, l1Coverage, l1Saturation, gates, layers, detections)
        }
        if (gates.length > 0) {
            layers.set("gates", `overridden (${gates.join(", ")})`)
        }

        // ---- L2: local neural prior -------------------------------------------
        let neuralPrior: double = -1.0
        if (this.config.runL2) {
            const ensemble = this.ensemble
            const scorer = this.scorer
            if (ensemble !== undefined) {
                if (frame === undefined) {
                    layers.set("l2", `${LAYER_SKIPPED}: no frame`)
                } else {
                    if (!this.ensembleLoaded) {
                        this.ensembleLoaded = ensemble.load()
                    }
                    if (!this.ensembleLoaded) {
                        layers.set("l2", `${LAYER_SKIPPED}: weights unavailable`)
                    } else {
                        const scores = ensemble.score(frame)
                        if (scores === undefined) {
                            layers.set("l2", `${LAYER_FAILED}: inference`)
                        } else {
                            neuralPrior = scores.ensemble
                            const vendors = scores.perVendor
                            let detail = `${scores.contributed}/${vendors.size} vendors`
                            const names = ["Apple", "Google", "Huawei", "Microsoft", "Samsung"]
                            for (let i = 0; i < names.length; i++) {
                                const v = vendors.get(names[i])
                                if (v !== undefined && v >= 0.0) {
                                    detail += ` ${names[i]}=${v.toFixed(3)}`
                                    // Per-vendor SPbU guideline finding: prob < 0.5
                                    // means that vendor's guidelines judge the
                                    // screen below par — surface it with the
                                    // axis each vendor classifier tracks.
                                    if (v < 0.5) {
                                        const vAxis = vendorAxis(names[i])
                                        violations.push(new AestheticViolation(
                                            "screen",
                                            vAxis,
                                            AestheticSeverity.INFO,
                                            "guideline-vendor-below-threshold",
                                            `${names[i]} guideline classifier: ${(v * 100).toFixed(1)}% (SPbU pass threshold 50%)`,
                                            "≥ 50% per the SPbU binarized guideline metric",
                                            `${names[i]} guidelines score this screen low on ${axisName(vAxis)} — review visual hierarchy, spacing rhythm and imagery quality`,
                                            undefined,
                                            "l2"
                                        ))
                                    }
                                }
                            }
                            layers.set("l2", `${LAYER_RAN}: guideline ensemble ${detail}`)
                            // Screen-level ensemble verdict: mean below the
                            // SPbU tag threshold is a warn-level advisory.
                            if (scores.contributed > 0 && neuralPrior < 0.5) {
                                violations.push(new AestheticViolation(
                                    "screen",
                                    AestheticAxis.HIERARCHY,
                                    AestheticSeverity.WARN,
                                    "guideline-ensemble-low",
                                    `SPbU 5-vendor ensemble mean ${(neuralPrior * 100).toFixed(1)}% — below the 50% binarized-metric threshold`,
                                    "≥ 50% (majority of vendor classifiers pass)",
                                    "The overall visual quality is judged low by the guideline models — review layout hierarchy, alignment rhythm and imagery",
                                    undefined,
                                    "l2"
                                ))
                            }
                        }
                    }
                }
            } else if (scorer === undefined) {
                layers.set("l2", `${LAYER_SKIPPED}: no weights configured`)
            } else if (frame === undefined) {
                layers.set("l2", `${LAYER_SKIPPED}: no frame`)
            } else {
                if (!this.scorerLoaded) {
                    this.scorerLoaded = scorer.load()
                }
                if (!this.scorerLoaded) {
                    layers.set("l2", `${LAYER_SKIPPED}: weights unavailable`)
                } else {
                    const score = scorer.score(frame)
                    if (score === undefined) {
                        layers.set("l2", `${LAYER_FAILED}: inference`)
                    } else {
                        neuralPrior = score
                        layers.set("l2", LAYER_RAN)
                    }
                }
            }
        } else {
            layers.set("l2", LAYER_SKIPPED)
        }

        // ---- L2b: YOLOv8 UI detector → affordance axis + detection inventory ---
        // Touch-target affordance from the parity-converted detector: the share
        // of interactive elements meeting the SPbU coverage thresholds (phone
        // defaults). Fills the affordance axis only when L0 geometry did not.
        // Undersized interactive detections are matched onto the closest L0
        // box and become violations with a mechanical padding fix (when the
        // geometry carried component ids — the deep-assessment page path).
        const detector = this.detector
        if (detector !== undefined && frame !== undefined) {
            if (!this.detectorLoaded) {
                this.detectorLoaded = detector.load(this.config.yoloParamPath, this.config.yoloBinPath)
            }
            if (this.detectorLoaded) {
                const elements = detector.detect(frame)
                if (elements.length >= 0) {
                    layers.set("l2b", `yolo ui-detector: ${elements.length} elements`)
                    const affordance = affordanceScore(elements, frame.width, frame.height)
                    if (affordance >= 0.0) {
                        this.fillIfUnassessed(axes, AestheticAxis.AFFORDANCE, affordance)
                    }
                    detections = buildDetections(elements, frame.width, frame.height, input.boxes)
                    const touchFindings = touchTargetViolations(elements, frame.width, frame.height, input.boxes)
                    for (let i = 0; i < touchFindings.length; i++) {
                        violations.push(touchFindings[i])
                    }
                    if (touchFindings.length === 0) {
                        // Positive confirmation: the model ran and every
                        // interactive element passed the SPbU thresholds.
                        const pass = affordanceScore(elements, frame.width, frame.height)
                        violations.push(new AestheticViolation(
                            "screen",
                            AestheticAxis.AFFORDANCE,
                            AestheticSeverity.INFO,
                            "touch-targets-pass",
                            `${elements.length} UI elements detected; all interactive touch targets meet the SPbU coverage thresholds (affordance ${(pass >= 0 ? (pass * 100).toFixed(0) : 100)}%)`,
                            "≥ SPbU device thresholds (phone main 1.0% / small 0.8%)",
                            "No touch-target changes needed",
                            undefined,
                            "l2b"
                        ))
                    }
                }
            } else {
                layers.set("l2b", `${LAYER_SKIPPED}: weights unavailable`)
            }
        }

        // ---- L3: remote vision judge --------------------------------------------
        let judgeFindings: JudgeFinding[] = []
        let judgeSummary = ""
        let discarded: int = 0
        const judge = this.judge
        if (this.config.runL3) {
            if (judge === undefined) {
                layers.set("l3", `${LAYER_SKIPPED}: no judge config${this.judgeConfig === undefined ? " (no API key)" : ""}`)
            } else {
                const jpegBase64 = input.jpegBase64
                if (jpegBase64 === undefined || jpegBase64.length === 0) {
                    layers.set("l3", `${LAYER_SKIPPED}: no jpeg payload`)
                } else {
                    try {
                        const screen = new JudgedScreen(input.screenId, jpegBase64, input.componentIds, input.intent, input.aestheticPreference)
                        const verdict = await judge.judge(screen, this.profile)
                        const axesList = allAxes()
                        for (let i = 0; i < axesList.length; i++) {
                            const name = axisName(axesList[i])
                            const value = verdict.axes.get(name)
                            if (value !== undefined) {
                                this.fillIfUnassessed(axes, axesList[i], value)
                            }
                        }
                        judgeFindings = verdict.findings
                        judgeSummary = verdict.summary
                        discarded = verdict.discardedFindings
                        layers.set("l3", LAYER_RAN)
                    } catch (judgeError) {
                        layers.set("l3", `${LAYER_FAILED}: ${errorText(judgeError)}`)
                    }
                }
            }
        } else {
            layers.set("l3", LAYER_SKIPPED)
        }

        return this.buildReport(input.screenId, axes, violations, judgeFindings, judgeSummary, discarded, neuralPrior, l1Coverage, l1Saturation, gates, layers, detections)
    }

    /** Pairwise ranking: the judge when available, composite prefilter otherwise. */
    async compare(a: CascadeInput, b: CascadeInput): Promise<PairwiseVerdict> {
        const judge = this.judge
        if (judge !== undefined) {
            const aJpeg = a.jpegBase64
            const bJpeg = b.jpegBase64
            if (aJpeg !== undefined && bJpeg !== undefined && aJpeg.length > 0 && bJpeg.length > 0) {
                const screenA = new JudgedScreen(a.screenId, aJpeg, a.componentIds, a.intent, a.aestheticPreference)
                const screenB = new JudgedScreen(b.screenId, bJpeg, b.componentIds, b.intent, b.aestheticPreference)
                return judge.compareBothOrders(screenA, screenB, this.profile)
            }
        }
        const reportA = await this.assess(a)
        const reportB = await this.assess(b)
        if (Math.abs(reportA.composite - reportB.composite) < 0.01) {
            return new PairwiseVerdict("tie", "composites within noise", false)
        }
        const winner = reportA.composite > reportB.composite ? "a" : "b"
        return new PairwiseVerdict(winner, `composite ${reportA.composite.toFixed(2)} vs ${reportB.composite.toFixed(2)}`, false)
    }

    /** Release judge and scorer resources. */
    dispose(): void {
        if (this.judge !== undefined) {
            this.judge!.shutdown()
            this.judge = undefined
        }
        if (this.scorer !== undefined) {
            this.scorer!.close()
            this.scorer = undefined
        }
        if (this.ensemble !== undefined) {
            this.ensemble!.close()
            this.ensemble = undefined
        }
        if (this.detector !== undefined) {
            this.detector!.close()
            this.detector = undefined
        }
    }

    private buildReport(
        screenId: string,
        axes: Map<string, double>,
        violations: AestheticViolation[],
        judgeFindings: JudgeFinding[],
        judgeSummary: string,
        discarded: int,
        neuralPrior: double,
        coverage: double,
        meanSaturation: double,
        gates: string[],
        layers: Map<string, string>,
        detections: UiDetection[] = []
    ): JudgementReport {
        const composite = weightedComposite(axes, this.profile)
        return new JudgementReport(
            screenId,
            this.profile.label,
            axes,
            violations,
            judgeFindings,
            judgeSummary,
            discarded,
            neuralPrior,
            coverage,
            meanSaturation,
            gates,
            composite,
            layers,
            detections
        )
    }

    private fillIfUnassessed(axes: Map<string, double>, axis: AestheticAxis, value: double): void {
        if (value < 0.0) return
        const name = axisName(axis)
        const current = axes.get(name)
        if (current === undefined || current < 0.0) {
            axes.set(name, value)
        }
    }

    private mergeViolations(
        into: AestheticViolation[],
        from: AestheticViolation[],
        gates: string[]
    ): void {
        for (let i = 0; i < from.length; i++) {
            const candidate = from[i]
            let duplicate = false
            for (let j = 0; j < into.length; j++) {
                if (into[j].rule === candidate.rule && into[j].componentId === candidate.componentId) {
                    duplicate = true
                    break
                }
            }
            if (duplicate) continue
            into.push(candidate)
            if (candidate.severity === AestheticSeverity.GATE) {
                gates.push(`${candidate.rule} on ${candidate.componentId}`)
            }
        }
    }
}

function errorText(error: Object): string {
    if (error instanceof Error) {
        return error.message
    }
    return error.toString()
}

/** Machine-dialect serialization (jsonx-built; Maps do not survive stringify). */
export function judgementToJSON(report: JudgementReport): string {
    const root = new jsonx.JsonElement()
    root.setElement("screenId", jsonx.JsonElement.createString(report.screenId))
    root.setElement("profile", jsonx.JsonElement.createString(report.profile))
    root.setElement("composite", jsonx.JsonElement.createDouble(report.composite))
    root.setElement("neuralPrior", jsonx.JsonElement.createDouble(report.neuralPrior))
    root.setElement("coverage", jsonx.JsonElement.createDouble(report.coverage))
    root.setElement("meanSaturation", jsonx.JsonElement.createDouble(report.meanSaturation))
    const regional = new jsonx.JsonElement()
    const composites = report.regionalComposites()
    regional.setElement("us", jsonx.JsonElement.createDouble(composites[0]))
    regional.setElement("eu", jsonx.JsonElement.createDouble(composites[1]))
    regional.setElement("cn", jsonx.JsonElement.createDouble(composites[2]))
    regional.setElement("jp", jsonx.JsonElement.createDouble(composites[3]))
    root.setElement("regionalComposites", regional)
    const regionalTargets = new jsonx.JsonElement()
    const distances = report.regionalDistances()
    regionalTargets.setElement("us", jsonx.JsonElement.createDouble(distances[0]))
    regionalTargets.setElement("eu", jsonx.JsonElement.createDouble(distances[1]))
    regionalTargets.setElement("cn", jsonx.JsonElement.createDouble(distances[2]))
    regionalTargets.setElement("jp", jsonx.JsonElement.createDouble(distances[3]))
    root.setElement("regionalDistances", regionalTargets)

    const axesObj = new jsonx.JsonElement()
    const axesList = allAxes()
    for (let i = 0; i < axesList.length; i++) {
        const value = report.axes.get(axisName(axesList[i]))
        axesObj.setElement(
            axisName(axesList[i]),
            jsonx.JsonElement.createDouble(value === undefined ? -1.0 : value)
        )
    }
    root.setElement("axes", axesObj)

    const layersObj = new jsonx.JsonElement()
    const layerNames = ["l0", "l1", "l2", "l3"]
    for (let i = 0; i < layerNames.length; i++) {
        const status = report.layers.get(layerNames[i])
        layersObj.setElement(
            layerNames[i],
            jsonx.JsonElement.createString(status === undefined ? LAYER_SKIPPED : status)
        )
    }
    root.setElement("layers", layersObj)

    const gatesArray: jsonx.JsonElement[] = []
    for (let i = 0; i < report.gatesTripped.length; i++) {
        gatesArray.push(jsonx.JsonElement.createString(report.gatesTripped[i]))
    }
    root.setElement("gates", jsonx.JsonElement.createArray(gatesArray))

    const violationsArray: jsonx.JsonElement[] = []
    for (let i = 0; i < report.violations.length; i++) {
        violationsArray.push(violationToJSON(report.violations[i]))
    }
    root.setElement("violations", jsonx.JsonElement.createArray(violationsArray))

    const findingsArray: jsonx.JsonElement[] = []
    for (let i = 0; i < report.judgeFindings.length; i++) {
        findingsArray.push(violationToJSON(report.judgeFindings[i]))
    }
    root.setElement("judgeFindings", jsonx.JsonElement.createArray(findingsArray))
    root.setElement("discardedFindings", jsonx.JsonElement.createInteger(report.discardedFindings))
    root.setElement("judgeSummary", jsonx.JsonElement.createString(report.judgeSummary))
    const detectionsArray: jsonx.JsonElement[] = []
    for (let i = 0; i < report.detections.length; i++) {
        const d = report.detections[i]
        const rec = new jsonx.JsonElement()
        rec.setElement("cls", jsonx.JsonElement.createString(d.cls))
        rec.setElement("conf", jsonx.JsonElement.createDouble(d.confidence))
        rec.setElement("x1", jsonx.JsonElement.createDouble(d.x1))
        rec.setElement("y1", jsonx.JsonElement.createDouble(d.y1))
        rec.setElement("x2", jsonx.JsonElement.createDouble(d.x2))
        rec.setElement("y2", jsonx.JsonElement.createDouble(d.y2))
        rec.setElement("interactive", jsonx.JsonElement.createBoolean(d.interactive))
        rec.setElement("coverage", jsonx.JsonElement.createDouble(d.coverage))
        rec.setElement("touchCompliant", jsonx.JsonElement.createBoolean(d.touchCompliant))
        rec.setElement("padNeeded", jsonx.JsonElement.createInteger(d.padNeeded))
        rec.setElement("matchedComponentId", jsonx.JsonElement.createString(d.matchedComponentId))
        detectionsArray.push(rec)
    }
    root.setElement("detections", jsonx.JsonElement.createArray(detectionsArray))
    return JSON.stringifyJsonElement(root)
}

// JudgeFinding mirrors AestheticViolation's fields (id ~ componentId), so
// both ride one record builder after the id pick.
function violationToJSON(entry: AestheticViolation | JudgeFinding): jsonx.JsonElement {
    const componentId = entry instanceof AestheticViolation ? entry.componentId : entry.id
    const record = new jsonx.JsonElement()
    record.setElement("componentId", jsonx.JsonElement.createString(componentId))
    // @SuppressWarnings("union-property")
    record.setElement("axis", jsonx.JsonElement.createString(axisName(entry.axis)))
    // @SuppressWarnings("union-property")
    record.setElement("severity", jsonx.JsonElement.createString(severityName(entry.severity)))
    // @SuppressWarnings("union-property")
    record.setElement("rule", jsonx.JsonElement.createString(entry.rule))
    // @SuppressWarnings("union-property")
    record.setElement("observed", jsonx.JsonElement.createString(entry.observed))
    // @SuppressWarnings("union-property")
    record.setElement("expected", jsonx.JsonElement.createString(entry.expected))
    // @SuppressWarnings("union-property")
    record.setElement("directive", jsonx.JsonElement.createString(entry.directive))
    if (entry instanceof AestheticViolation) {
        record.setElement("source", jsonx.JsonElement.createString(entry.source))
    }
    const fix = entry instanceof AestheticViolation ? entry.fix : undefined
    if (fix !== undefined) {
        const fixRecord = new jsonx.JsonElement()
        fixRecord.setElement("targetId", jsonx.JsonElement.createString(fix.targetId))
        fixRecord.setElement("field", jsonx.JsonElement.createString(fix.field))
        fixRecord.setElement("value", jsonx.JsonElement.createString(fix.value))
        record.setElement("fix", fixRecord)
    }
    return record
}

/**
 * Repair-prompt dialect: the violation bundle rendered for a patch agent —
 * grouped by axis, each line cites evidence, the rule, and the directive.
 */
export function repairPrompt(report: JudgementReport): string {
    let prompt = `Aesthetic repair for screen '${report.screenId}' (profile: ${report.profile}).\n`
    prompt += `Composite ${report.composite.toFixed(2)}; fix the following, most severe first:\n\n`
    const sorted = report.violations.slice()
    for (let i = 0; i < sorted.length; i++) {
        for (let j = i + 1; j < sorted.length; j++) {
            if (sorted[j].severity.valueOf() > sorted[i].severity.valueOf()) {
                const tmp = sorted[i]
                sorted[i] = sorted[j]
                sorted[j] = tmp
            }
        }
    }
    for (let i = 0; i < sorted.length; i++) {
        const violation = sorted[i]
        prompt += `- [${axisName(violation.axis)}/${severityName(violation.severity)}] ${violation.componentId}: ${violation.observed} `
        prompt += `(rule: ${violation.rule}; expected: ${violation.expected}). ${violation.directive}\n`
    }
    for (let i = 0; i < report.judgeFindings.length; i++) {
        const finding = report.judgeFindings[i]
        prompt += `- [${axisName(finding.axis)}/${severityName(finding.severity)}] ${finding.id}: ${finding.observed} `
        prompt += `(rule: ${finding.rule}; expected: ${finding.expected}). ${finding.directive}\n`
    }
    if (sorted.length === 0 && report.judgeFindings.length === 0) {
        prompt += "- no violations recorded\n"
    }
    return prompt
}

/**
 * Standing-guideline dialect: rules that fired across multiple screens are
 * class-level problems — promote them into generation-time guidance so the
 * violation class stops recurring instead of being patched forever.
 */
export function standingGuidelines(reports: JudgementReport[]): string[] {
    const firstSeen = new Map<string, AestheticViolation>()
    const counts = new Map<string, int>()
    for (let r = 0; r < reports.length; r++) {
        const seenHere = new Map<string, boolean>()
        for (let i = 0; i < reports[r].violations.length; i++) {
            const v = reports[r].violations[i]
            if (seenHere.get(v.rule) === true) continue
            seenHere.set(v.rule, true)
            counts.set(v.rule, (counts.get(v.rule) ?? 0) + 1)
            if (!firstSeen.has(v.rule)) {
                firstSeen.set(v.rule, v)
            }
        }
    }
    const guidelines: string[] = []
    for (const rule of counts.keys()) {
        const count = counts.get(rule)
        const example = firstSeen.get(rule)
        if (count === undefined || example === undefined || count < 2) continue
        guidelines.push(`Always ${lowerFirst(example.expected)} — '${rule}' fired on ${count} of ${reports.length} screens (e.g. ${example.componentId}: ${example.observed}).`)
    }
    return guidelines
}

function lowerFirst(text: string): string {
    if (text.length === 0) return text
    return text.substring(0, 1).toLowerCase() + text.substring(1)
}

/**
 * Touch-target affordance from detected UI elements — the SPbU
 * touch_target_size algorithm (phone-class corpus): device-specific coverage
 * thresholds (main 1.0% / small 0.8% of screen area), min element area 50 px,
 * nested filtering (B fully contains A and B.area > 1.5 × A.area drops A).
 * Returns the pass share over effective interactive elements, or -1 when the
 * detection carries no interactive element.
 */
function affordanceScore(elements: UiElement[], frameW: int, frameH: int): double {
    const ar = frameW.toDouble() / Math.max(1, frameH).toDouble()
    let mainThr: double = 1.0
    let smallThr: double = 0.8
    if (ar >= 0.80 && ar < 1.40) {
        mainThr = 0.4; smallThr = 0.3       // tablet
    } else if (ar >= 1.40 && ar < 2.0) {
        mainThr = 0.15; smallThr = 0.12     // desktop
    } else if (ar >= 2.0) {
        mainThr = 0.1; smallThr = 0.08      // tv
    }
    const total = frameW.toDouble() * frameH.toDouble()
    const interactive: UiElement[] = []
    for (let i = 0; i < elements.length; i++) {
        const e = elements[i]
        if (!isInteractiveClass(e.classId)) {
            continue
        }
        if (e.area < 50.0) {
            continue
        }
        interactive.push(e)
    }
    if (interactive.length === 0) {
        return -1.0
    }
    // nested filtering: drop A when B contains A and B.area > 1.5 * A.area
    const effective: UiElement[] = []
    for (let i = 0; i < interactive.length; i++) {
        const a = interactive[i]
        let covered = false
        for (let j = 0; j < interactive.length; j++) {
            if (i === j) {
                continue
            }
            const b = interactive[j]
            if (b.area > a.area * 1.5 &&
                b.x1 <= a.x1 && b.y1 <= a.y1 && b.x2 >= a.x2 && b.y2 >= a.y2) {
                covered = true
                break
            }
        }
        if (!covered) {
            effective.push(a)
        }
    }
    if (effective.length === 0) {
        return -1.0
    }
    let passed: int = 0
    for (let i = 0; i < effective.length; i++) {
        const e = effective[i]
        const coverage = e.area / total * 100.0
        const limit = SMALL_CLASSES.indexOf(e.classId) >= 0 ? smallThr : mainThr
        if (coverage >= limit) {
            passed++
        }
    }
    return passed.toDouble() / effective.length.toDouble()
}

/** SPbU small-interactive classes: CheckBox(3), Checkbox(4), PageIndicator(13), Remember(14), Switch(16). */
const SMALL_CLASSES: int[] = [3, 4, 13, 14, 16]

/**
 * Vendor classifier → cascade axis. Each SPbU vendor model was trained on
 * that vendor's design guidelines; the closest cascade axis names the
 * finding's domain (Apple: hierarchy/clarity, Google: Material alignment,
 * Huawei: clean layout balance, Microsoft: Fluent density, Samsung:
 * One UI spacing generosity).
 */
function vendorAxis(vendor: string): AestheticAxis {
    switch (vendor) {
        case "Apple": return AestheticAxis.HIERARCHY
        case "Google": return AestheticAxis.ALIGNMENT
        case "Huawei": return AestheticAxis.BALANCE
        case "Microsoft": return AestheticAxis.DENSITY
        case "Samsung": return AestheticAxis.SPACING
        default: return AestheticAxis.HIERARCHY
    }
}

/**
 * Undersized touch-target violations from YOLO detections, mapped onto the
 * nearest L0 box when component geometry is available (the deep-assessment
 * path supplies input.boxes). Each interactive element below its SPbU
 * coverage threshold (main/small class tables, device aspect thresholds —
 * same constants as affordanceScore) becomes one WARN violation on the
 * affordance axis; when a box covers ≥60% of the detection and is itself
 * ≥60% covered, the fix targets that component's padding (a2ui extended
 * catalog field) with the px needed to reach the threshold.
 */
function touchTargetViolations(elements: UiElement[], frameW: int, frameH: int, boxes: MeasuredBox[] | undefined): AestheticViolation[] {
    const ar = frameW.toDouble() / Math.max(1, frameH).toDouble()
    let mainThr: double = 1.0
    let smallThr: double = 0.8
    if (ar >= 0.80 && ar < 1.40) {
        mainThr = 0.4; smallThr = 0.3
    } else if (ar >= 1.40 && ar < 2.0) {
        mainThr = 0.15; smallThr = 0.12
    } else if (ar >= 2.0) {
        mainThr = 0.1; smallThr = 0.08
    }
    const total = frameW.toDouble() * frameH.toDouble()
    const out: AestheticViolation[] = []
    for (let i = 0; i < elements.length && out.length < 12; i++) {
        const e = elements[i]
        if (!isInteractiveClass(e.classId)) {
            continue
        }
        if (e.area < 50.0) {
            continue
        }
        const small = SMALL_CLASSES.indexOf(e.classId) >= 0
        const limit = small ? smallThr : mainThr
        const coverage = e.area / total * 100.0
        if (coverage >= limit) {
            continue
        }
        // nearest L0 box: best mutual overlap
        let target: MeasuredBox | undefined = undefined
        let bestScore: double = 0.0
        if (boxes !== undefined) {
            for (let j = 0; j < boxes.length; j++) {
                const b = boxes[j]
                if (!b.visible || b.width <= 0 || b.height <= 0) {
                    continue
                }
                const ix1 = Math.max(b.x, e.x1)
                const iy1 = Math.max(b.y, e.y1)
                const ix2 = Math.min(b.x + b.width, e.x2)
                const iy2 = Math.min(b.y + b.height, e.y2)
                const inter = Math.max(0.0, ix2 - ix1) * Math.max(0.0, iy2 - iy1)
                const coverOfDetection = inter / Math.max(e.area, 1.0)
                const coverOfBox = inter / Math.max(b.width * b.height, 1.0)
                const score = Math.min(coverOfDetection, coverOfBox)
                if (score > bestScore) {
                    bestScore = score
                    target = b
                }
            }
        }
        const className = uiClassName(e.classId)
        if (target !== undefined && bestScore >= 0.6 && target.id !== target.path) {
            // Component-stamped box: offer the mechanical padding fix. The px
            // value grows the box symmetrically until coverage meets the
            // threshold (bounded to +48 px — beyond that the layout, not the
            // padding, is the problem).
            // side length the target needs to reach the coverage threshold
            const need = Math.sqrt((limit / 100.0) * total)
            const grow = Math.max(need - Math.sqrt(Math.max(e.area, 1.0)), 0.0)
            const pad = Math.min(Math.ceil(grow / 2.0), 48)
            const pctNow = Math.round(coverage * 100) / 100
            const pctNeed = limit
            out.push(new AestheticViolation(
                target.id,
                AestheticAxis.AFFORDANCE,
                AestheticSeverity.WARN,
                "touch-target-undersized",
                `${className} at (${e.x1.toFixed(0)},${e.y1.toFixed(0)}) covers ${pctNow.toFixed(2)}% of the screen`,
                `≥ ${pctNeed.toFixed(2)}% (phone ${small ? "small" : "main"} interactive threshold)`,
                `Enlarge the touch target: increase padding on ${target.id} by ~${pad.toString()} px per side`,
                new AestheticFix(target.id, "padding", pad.toString()),
                "l2b"
            ))
        } else {
            out.push(new AestheticViolation(
                "screen",
                AestheticAxis.AFFORDANCE,
                AestheticSeverity.WARN,
                "touch-target-undersized",
                `${className} at (${e.x1.toFixed(0)},${e.y1.toFixed(0)}) covers ${(coverage).toFixed(2)}% of the screen`,
                `≥ ${limit.toFixed(2)}% (phone ${small ? "small" : "main"} interactive threshold)`,
                `Enlarge this touch target (no matching component in the supplied geometry — fix manually)`,
                undefined,
                "l2b"
            ))
        }
    }
    return out
}

/**
 * The full YOLO detection inventory for the judgement: one UiDetection per
 * element — class, bbox, confidence, interactivity, coverage %, SPbU touch
 * compliance, the padding needed to reach the threshold, and the matched
 * a2ui component id (best mutual-overlap against the supplied geometry,
 * same matcher as touchTargetViolations).
 */
function buildDetections(elements: UiElement[], frameW: int, frameH: int, boxes: MeasuredBox[] | undefined): UiDetection[] {
    const ar = frameW.toDouble() / Math.max(1, frameH).toDouble()
    let mainThr: double = 1.0
    let smallThr: double = 0.8
    if (ar >= 0.80 && ar < 1.40) {
        mainThr = 0.4; smallThr = 0.3
    } else if (ar >= 1.40 && ar < 2.0) {
        mainThr = 0.15; smallThr = 0.12
    } else if (ar >= 2.0) {
        mainThr = 0.1; smallThr = 0.08
    }
    const total = frameW.toDouble() * frameH.toDouble()
    const out: UiDetection[] = []
    for (let i = 0; i < elements.length; i++) {
        const e = elements[i]
        const interactive = isInteractiveClass(e.classId)
        const coverage = e.area / total * 100.0
        let compliant = true
        let pad: int = 0
        if (interactive && e.area >= 50.0) {
            const small = SMALL_CLASSES.indexOf(e.classId) >= 0
            const limit = small ? smallThr : mainThr
            if (coverage < limit) {
                compliant = false
                const need = Math.sqrt((limit / 100.0) * total)
                const grow = Math.max(need - Math.sqrt(Math.max(e.area, 1.0)), 0.0)
                pad = Double.toInt(Math.min(Math.ceil(grow / 2.0), 48))
            }
        }
        // best-matching component box (>=60% mutual overlap)
        let matched = ""
        if (boxes !== undefined) {
            let bestScore: double = 0.0
            for (let j = 0; j < boxes.length; j++) {
                const b = boxes[j]
                if (!b.visible || b.width <= 0 || b.height <= 0) continue
                const ix1 = Math.max(b.x, e.x1)
                const iy1 = Math.max(b.y, e.y1)
                const ix2 = Math.min(b.x + b.width, e.x2)
                const iy2 = Math.min(b.y + b.height, e.y2)
                const inter = Math.max(0.0, ix2 - ix1) * Math.max(0.0, iy2 - iy1)
                const score = Math.min(inter / Math.max(e.area, 1.0), inter / Math.max(b.width * b.height, 1.0))
                if (score > bestScore) {
                    bestScore = score
                    matched = b.id !== b.path ? b.id : ""
                }
            }
            if (bestScore < 0.6) matched = ""
        }
        out.push(new UiDetection(
            uiClassName(e.classId),
            e.confidence,
            e.x1, e.y1, e.x2, e.y2,
            interactive,
            Math.round(coverage * 100) / 100,
            compliant,
            pad,
            matched
        ))
    }
    return out
}
