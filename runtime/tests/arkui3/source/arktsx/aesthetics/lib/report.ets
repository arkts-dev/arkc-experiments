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
 * Screen-level entry point of the L0 estimator: walk a settled ComponentNode
 * tree, run the pure geometry metrics, and serialize an AestheticsReport.
 *
 * The intent-side pass (typography / consistency / churn over the jsonx
 * SurfaceState) merges into the same report; axes it cannot measure stay -1.
 */

import { ComponentNode } from "arktsx.ui"
import { AestheticAxis, AestheticsReport, axisName, severityName, MeasuredBox } from "./types"
import { assessBoxes, GeometryAssessment } from "./metrics"
import { AestheticsWalker } from "./walker"

const ALL_AXES: AestheticAxis[] = [
    AestheticAxis.ALIGNMENT,
    AestheticAxis.SPACING,
    AestheticAxis.CONTRAST,
    AestheticAxis.BALANCE,
    AestheticAxis.SYMMETRY,
    AestheticAxis.DENSITY,
    AestheticAxis.TYPOGRAPHY,
    AestheticAxis.CONSISTENCY,
    AestheticAxis.CHURN
]

/**
 * Assess a settled screen. `spacingSteps` are the theme's spacing tokens
 * (a2ui theme scale; pass [] to use the framework defaults). Returns undefined
 * only when the tree has no measurable box.
 */
export function assessScreen(
    root: ComponentNode,
    screenId: string,
    spacingSteps: double[]
): AestheticsReport | undefined {
    const boxes = AestheticsWalker.collect(root)
    if (boxes.length === 0) {
        return undefined
    }
    let screenW = root.boxWidth.toDouble()
    let screenH = root.boxHeight.toDouble()
    if (screenW <= 0 || screenH <= 0) {
        // Headless roots can be zero-sized; the window child carries the frame.
        // Fall back to the union extent of visible boxes.
        for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i]
            if (!b.visible) continue
            screenW = Math.max(screenW, b.right())
            screenH = Math.max(screenH, b.bottom())
        }
    }
    const assessment = assessBoxes(boxes, screenW, screenH, spacingSteps)
    return reportFromGeometry(screenId, assessment, boxes)
}

/** Case-scoped measurement inputs: boxes in the case's own coordinate space
 *  plus the case's on-screen rect (window coordinates) for frame cropping. */
export class CaseScope {
    readonly boxes: MeasuredBox[]
    readonly screenW: double
    readonly screenH: double
    /** Crop rect in window coordinates: x, y, width, height. */
    readonly windowRect: double[]

    constructor(boxes: MeasuredBox[], screenW: double, screenH: double, windowRect: double[]) {
        this.boxes = boxes
        this.screenW = screenW
        this.screenH = screenH
        this.windowRect = windowRect
    }
}

/**
 * Scope a settled tree to the rendered case — the subtree of the jsonx root
 * component (its a2uiId, conventionally "root"), not the app chrome around
 * it: boxes are translated into the case's own coordinate space, the case
 * root's box is the screen, and its window-rect names where the same case
 * lives in a whole-window frame capture. Falls back to the whole tree when
 * no stamped case root exists. Returns undefined when nothing is measurable.
 */
export function collectCaseScope(root: ComponentNode, caseRootId: string): CaseScope | undefined {
    const boxes = AestheticsWalker.collect(root)
    if (boxes.length === 0) {
        return undefined
    }
    let caseRoot: MeasuredBox | undefined = undefined
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (b.id === caseRootId && b.width > 0 && b.height > 0) {
            caseRoot = b
            break
        }
    }
    if (caseRoot === undefined) {
        let screenW = root.boxWidth.toDouble()
        let screenH = root.boxHeight.toDouble()
        if (screenW <= 0 || screenH <= 0) {
            // Headless roots can be zero-sized; the window child carries the frame.
            for (let i = 0; i < boxes.length; i++) {
                const b = boxes[i]
                if (!b.visible) continue
                screenW = Math.max(screenW, b.right())
                screenH = Math.max(screenH, b.bottom())
            }
        }
        return new CaseScope(boxes, screenW, screenH, [0.0, 0.0, screenW, screenH])
    }
    const prefix = caseRoot.path + "/"
    const scoped: MeasuredBox[] = []
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (b !== caseRoot && !b.path.startsWith(prefix)) continue
        scoped.push(new MeasuredBox(
            b.id, b.kind, b.path, b.parentPath,
            b.x - caseRoot.x, b.y - caseRoot.y, b.width, b.height,
            b.visible, b.hasText, b.text, b.label, b.foreground, b.background, b.contrast))
    }
    return new CaseScope(
        scoped,
        caseRoot.width,
        caseRoot.height,
        [caseRoot.x, caseRoot.y, caseRoot.width, caseRoot.height])
}

/**
 * Assess only the rendered case — the subtree of the jsonx root component
 * (its a2uiId, conventionally "root"), not the app chrome around it. Boxes
 * are translated into the case's own coordinate space and the case root's
 * box is the screen. Falls back to the whole tree when no stamped case root
 * exists (the sweep's headless trees are the case plus its window only).
 */
export function assessCase(
    root: ComponentNode,
    caseRootId: string,
    screenId: string,
    spacingSteps: double[]
): AestheticsReport | undefined {
    const scope = collectCaseScope(root, caseRootId)
    if (scope === undefined) {
        return undefined
    }
    const assessment = assessBoxes(scope.boxes, scope.screenW, scope.screenH, spacingSteps)
    return reportFromGeometry(screenId, assessment)
}

/** Assemble (or extend) a report from a geometry assessment; intent axes start unassessed. */
export function reportFromGeometry(screenId: string, assessment: GeometryAssessment, boxes?: MeasuredBox[]): AestheticsReport {
    const scores = new Map<string, double>()
    scores.set(axisName(AestheticAxis.ALIGNMENT), assessment.alignment)
    scores.set(axisName(AestheticAxis.SPACING), assessment.spacing)
    scores.set(axisName(AestheticAxis.CONTRAST), assessment.contrast)
    scores.set(axisName(AestheticAxis.BALANCE), assessment.balance)
    scores.set(axisName(AestheticAxis.SYMMETRY), assessment.symmetry)
    scores.set(axisName(AestheticAxis.DENSITY), assessment.density)
    scores.set(axisName(AestheticAxis.TYPOGRAPHY), -1)
    scores.set(axisName(AestheticAxis.CONSISTENCY), -1)
    scores.set(axisName(AestheticAxis.CHURN), -1)
    return new AestheticsReport(screenId, scores, assessment.stats, assessment.violations, boxes)
}

/** Pretty multi-line serialization (report dumps). */
export function reportToJSON(report: AestheticsReport): string {
    return buildReportJSON(report, "\n", "  ")
}

/** Single-line serialization for log-line transports (sweep machine output). */
export function reportToJSONLine(report: AestheticsReport): string {
    return buildReportJSON(report, "", "")
}

/** Maps do not survive JSON.stringify, so build by hand; nl/pad collapse for the one-line form. */
function buildReportJSON(report: AestheticsReport, nl: string, pad: string): string {
    const p1 = pad
    const p2 = pad + pad
    const p3 = pad + pad + pad
    let out = `{${nl}`
    out += `${p1}"screenId": ${JSON.stringify(report.screenId)},${nl}`
    out += `${p1}"axes": {`
    for (let i = 0; i < ALL_AXES.length; i++) {
        const name = axisName(ALL_AXES[i])
        const score = report.scores.get(name)
        out += `${i > 0 ? "," : ""}${nl}${p2}${JSON.stringify(name)}: ${score === undefined ? "-1" : score.toString()}`
    }
    out += `${nl}${p1}},${nl}`
    out += `${p1}"stats": {`
    let statIndex = 0
    for (const key of report.stats.keys()) {
        const value = report.stats.get(key)
        out += `${statIndex > 0 ? "," : ""}${nl}${p2}${JSON.stringify(key)}: ${value === undefined ? "0" : value.toString()}`
        statIndex++
    }
    out += `${nl}${p1}},${nl}`
    out += `${p1}"violations": [`
    for (let i = 0; i < report.violations.length; i++) {
        const v = report.violations[i]
        out += `${i > 0 ? "," : ""}${nl}${p2}{${nl}`
        out += `${p3}"componentId": ${JSON.stringify(v.componentId)},${nl}`
        out += `${p3}"axis": ${JSON.stringify(axisName(v.axis))},${nl}`
        out += `${p3}"severity": ${JSON.stringify(severityName(v.severity))},${nl}`
        out += `${p3}"rule": ${JSON.stringify(v.rule)},${nl}`
        out += `${p3}"observed": ${JSON.stringify(v.observed)},${nl}`
        out += `${p3}"expected": ${JSON.stringify(v.expected)},${nl}`
        out += `${p3}"directive": ${JSON.stringify(v.directive)}`
        const fix = v.fix
        if (fix !== undefined) {
            out += `,${nl}${p3}"fix": {"targetId": ${JSON.stringify(fix.targetId)}, "field": ${JSON.stringify(fix.field)}, "value": ${JSON.stringify(fix.value)}}`
        }
        out += `${nl}${p2}}`
    }
    out += `${nl}${p1}]`
    // Compact component geometry for external deep-assessment consumers (the
    // renderer's aesthetics.report message → the aesthetic proxy): visible
    // boxes with their ids so model-layer violations can cite real targets.
    // The boxes block must never kill the report: a serialization fault in
    // the streamer's settle callback wedges the renderer's report path for
    // every later surface (the whole console goes silent). Degrade to a
    // boxes-less report instead.
    const boxes = report.boxes
    if (boxes !== undefined && boxes.length > 0) {
        try {
            out += `,${nl}${p1}"boxes": [`
            // path -> box map for parent resolution (stamped parents only)
            let parentById: Map<string, MeasuredBox> | undefined = undefined
            for (let pi = 0; pi < boxes.length; pi++) {
                const pb = boxes[pi]
                if (pb.id !== pb.path) {
                    if (parentById === undefined) {
                        parentById = new Map<string, MeasuredBox>()
                    }
                    parentById.set(pb.path, pb)
                }
            }
            let written = 0
            for (let i = 0; i < boxes.length && written < 512; i++) {
                const b = boxes[i]
                if (!b.visible) {
                    continue
                }
                out += `${written > 0 ? "," : ""}${nl}${p2}{`
                out += `"id": ${JSON.stringify(b.id)}, "type": ${JSON.stringify(b.kind)}`
                out += `, "x": ${b.x.toString()}, "y": ${b.y.toString()}, "w": ${b.width.toString()}, "h": ${b.height.toString()}`
                // stamped self-declaration + parent linkage for gap fixes.
                // Full framework paths doubled the wire format and larger
                // report writes widened the relay interleave window with
                // command processing (recreate-flake in CI); the compact form
                // carries "s" (jsonx-stamped component) and "pc" (stamped
                // parent's id).
                if (b.id !== b.path) {
                    out += `, "s": 1`
                }
                if (b.parentPath.length > 0 && parentById !== undefined) {
                    const parentBox = parentById.get(b.parentPath)
                    if (parentBox !== undefined && parentBox.id !== parentBox.path) {
                        out += `, "pc": ${JSON.stringify(parentBox.id)}`
                    }
                }
                // @SuppressWarnings("constant-condition")
                if (b.hasText && b.text !== undefined) {
                    const t = b.text.length > 40 ? b.text.substring(0, 40) : b.text
                    out += `, "text": ${JSON.stringify(t)}`
                }
                out += `}`
                written++
            }
            out += `${nl}${p1}]`
        } catch (boxSerializationFailed) {
            // strip the partial boxes block; keep the rest of the report
            const cut = out.lastIndexOf(`,${nl}${p1}"boxes": [`)
            if (cut >= 0) {
                out = out.substring(0, cut)
            }
        }
    }
    out += `${nl}}`
    if (nl.length > 0) out += nl
    return out
}
