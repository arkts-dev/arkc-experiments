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
 * Convergence across measurement layers — the "do tree-walk, local model and
 * LLM judge agree on which screens are better" view. Layers report the same
 * axes from different evidence (L0 tree geometry, L1 pixels, L3 rubric), so
 * convergence is a rank-correlation of their composites plus per-axis
 * agreement over the corpus. Unassessed features (-1) are skipped, never
 * imputed.
 */

import { AestheticProfile, weightedComposite } from "./profiles"

/** One case's per-layer results — raw (unmerged) so layer agreement is honest. */
export class CaseLayerVectors {
    readonly caseId: string
    readonly l0: Map<string, double>
    readonly l1: Map<string, double>
    /** L2's single neural prior, or -1 when L2 skipped. */
    readonly l2Prior: double
    readonly l3: Map<string, double>

    constructor(
        caseId: string,
        l0: Map<string, double>,
        l1: Map<string, double>,
        l2Prior: double,
        l3: Map<string, double>
    ) {
        this.caseId = caseId
        this.l0 = l0
        this.l1 = l1
        this.l2Prior = l2Prior
        this.l3 = l3
    }
}

/** Per-axis agreement between two layers over the corpus. */
export class AxisAgreement {
    readonly axis: string
    readonly spearman: double
    readonly meanAbsDiff: double

    constructor(axis: string, spearman: double, meanAbsDiff: double) {
        this.axis = axis
        this.spearman = spearman
        this.meanAbsDiff = meanAbsDiff
    }
}

/** One layer-pair agreement row. */
export class LayerConvergence {
    readonly layerA: string
    readonly layerB: string
    readonly compositeSpearman: double
    readonly axisAgreement: AxisAgreement[]

    constructor(layerA: string, layerB: string, compositeSpearman: double, axisAgreement: AxisAgreement[]) {
        this.layerA = layerA
        this.layerB = layerB
        this.compositeSpearman = compositeSpearman
        this.axisAgreement = axisAgreement
    }
}

/** Profile-weighted rollup of one layer's axes — the layer's quality scalar. */
export function layerComposite(axes: Map<string, double>, profile: AestheticProfile): double {
    return weightedComposite(axes, profile)
}

/**
 * Spearman rank correlation (average-rank ties) over two equal-length series.
 * Pairs where either value is < 0 (unassessed) are dropped; -1 when fewer than
 * two comparable pairs survive.
 */
export function spearmanRankCorrelation(xs: double[], ys: double[]): double {
    if (xs.length !== ys.length) return -1.0
    const cleanX: double[] = []
    const cleanY: double[] = []
    for (let i = 0; i < xs.length; i++) {
        if (xs[i] < 0.0 || ys[i] < 0.0) continue
        cleanX.push(xs[i])
        cleanY.push(ys[i])
    }
    if (cleanX.length < 2) return -1.0
    const rankX = ranks(cleanX)
    const rankY = ranks(cleanY)
    const n = cleanX.length
    let meanX: double = 0.0
    let meanY: double = 0.0
    for (let i = 0; i < n; i++) {
        meanX += rankX[i]
        meanY += rankY[i]
    }
    meanX /= n.toDouble()
    meanY /= n.toDouble()
    let num: double = 0.0
    let denX: double = 0.0
    let denY: double = 0.0
    for (let i = 0; i < n; i++) {
        const dx = rankX[i] - meanX
        const dy = rankY[i] - meanY
        num += dx * dy
        denX += dx * dx
        denY += dy * dy
    }
    if (denX <= 0.0 || denY <= 0.0) return -1.0
    return num / Math.sqrt(denX * denY)
}

/** Mean |Δ| over comparable pairs; -1 when none. */
export function meanAbsDiff(xs: double[], ys: double[]): double {
    if (xs.length !== ys.length) return -1.0
    let sum: double = 0.0
    let count: int = 0
    for (let i = 0; i < xs.length; i++) {
        if (xs[i] < 0.0 || ys[i] < 0.0) continue
        sum += Math.abs(xs[i] - ys[i])
        count++
    }
    if (count === 0) return -1.0
    return sum / count.toDouble()
}

const AXIS_LAYERS: string[] = ["l0", "l1", "l3"]

/**
 * Pairwise layer agreement over the corpus: composites by rank correlation,
 * shared axes by per-axis rank correlation + mean |Δ|. L2 (a scalar prior)
 * is compared against each axis-bearing layer's composite.
 */
export function convergenceMatrix(cases: CaseLayerVectors[], profile: AestheticProfile): LayerConvergence[] {
    const rows: LayerConvergence[] = []
    for (let i = 0; i < AXIS_LAYERS.length; i++) {
        for (let j = i + 1; j < AXIS_LAYERS.length; j++) {
            rows.push(axisPairConvergence(cases, AXIS_LAYERS[i], AXIS_LAYERS[j], profile))
        }
    }
    for (let i = 0; i < AXIS_LAYERS.length; i++) {
        rows.push(scalarPairConvergence(cases, "l2", AXIS_LAYERS[i], profile))
    }
    return rows
}

function axesOf(vectors: CaseLayerVectors, layer: string): Map<string, double> {
    if (layer === "l0") return vectors.l0
    if (layer === "l1") return vectors.l1
    return vectors.l3
}

function axisPairConvergence(
    cases: CaseLayerVectors[],
    layerA: string,
    layerB: string,
    profile: AestheticProfile
): LayerConvergence {
    const compositeA: double[] = []
    const compositeB: double[] = []
    for (let i = 0; i < cases.length; i++) {
        compositeA.push(layerComposite(axesOf(cases[i], layerA), profile))
        compositeB.push(layerComposite(axesOf(cases[i], layerB), profile))
    }
    const compositeSpearman = spearmanRankCorrelation(compositeA, compositeB)

    // Shared axes: the intersection of the two layers' assessed axis names
    // over the corpus — axes only one layer measures are not comparable.
    const keysA = new Map<string, boolean>()
    const keysB = new Map<string, boolean>()
    for (let i = 0; i < cases.length; i++) {
        for (const axis of axesOf(cases[i], layerA).keys()) {
            keysA.set(axis, true)
        }
        for (const axis of axesOf(cases[i], layerB).keys()) {
            keysB.set(axis, true)
        }
    }
    const agreements: AxisAgreement[] = []
    for (const axis of keysA.keys()) {
        if (!keysB.has(axis)) continue
        const seriesA: double[] = []
        const seriesB: double[] = []
        for (let i = 0; i < cases.length; i++) {
            const a = axesOf(cases[i], layerA).get(axis)
            const b = axesOf(cases[i], layerB).get(axis)
            seriesA.push(a === undefined ? -1.0 : a)
            seriesB.push(b === undefined ? -1.0 : b)
        }
        agreements.push(new AxisAgreement(
            axis,
            spearmanRankCorrelation(seriesA, seriesB),
            meanAbsDiff(seriesA, seriesB)
        ))
    }
    return new LayerConvergence(layerA, layerB, compositeSpearman, agreements)
}

function scalarPairConvergence(
    cases: CaseLayerVectors[],
    scalarLayer: string,
    axisLayer: string,
    profile: AestheticProfile
): LayerConvergence {
    const scalarSeries: double[] = []
    const compositeSeries: double[] = []
    for (let i = 0; i < cases.length; i++) {
        scalarSeries.push(cases[i].l2Prior)
        compositeSeries.push(layerComposite(axesOf(cases[i], axisLayer), profile))
    }
    return new LayerConvergence(
        scalarLayer,
        axisLayer,
        spearmanRankCorrelation(scalarSeries, compositeSeries),
        []
    )
}

/** Average ranks with ties resolved (mean of the tied ranks). */
function ranks(values: double[]): double[] {
    const n = values.length
    const indices: int[] = []
    for (let i = 0; i < n; i++) {
        indices.push(i)
    }
    for (let i = 0; i < n; i++) {
        for (let j = i + 1; j < n; j++) {
            if (values[indices[i]] > values[indices[j]]) {
                const tmp = indices[i]
                indices[i] = indices[j]
                indices[j] = tmp
            }
        }
    }
    const result: double[] = []
    for (let i = 0; i < n; i++) {
        result.push(0.0)
    }
    let i = 0
    while (i < n) {
        let j = i
        while (j + 1 < n && values[indices[j + 1]] === values[indices[i]]) {
            j++
        }
        const avg = (i.toDouble() + j.toDouble()) / 2.0 + 1.0
        for (let k = i; k <= j; k++) {
            result[indices[k]] = avg
        }
        i = j + 1
    }
    return result
}

/** Serialize a convergence matrix (jsonx-built; Maps do not survive stringify). */
export function convergenceToJSON(matrix: LayerConvergence[]): string {
    const root = new jsonx.JsonElement()
    const rows: jsonx.JsonElement[] = []
    for (let i = 0; i < matrix.length; i++) {
        const row = new jsonx.JsonElement()
        row.setElement("layerA", jsonx.JsonElement.createString(matrix[i].layerA))
        row.setElement("layerB", jsonx.JsonElement.createString(matrix[i].layerB))
        row.setElement("compositeSpearman", jsonx.JsonElement.createDouble(matrix[i].compositeSpearman))
        if (matrix[i].axisAgreement.length > 0) {
            const axes = new jsonx.JsonElement()
            for (let j = 0; j < matrix[i].axisAgreement.length; j++) {
                const a = new jsonx.JsonElement()
                a.setElement("spearman", jsonx.JsonElement.createDouble(matrix[i].axisAgreement[j].spearman))
                a.setElement("meanAbsDiff", jsonx.JsonElement.createDouble(matrix[i].axisAgreement[j].meanAbsDiff))
                axes.setElement(matrix[i].axisAgreement[j].axis, a)
            }
            row.setElement("axisAgreement", axes)
        }
        rows.push(row)
    }
    root.setElement("layers", jsonx.JsonElement.createArray(rows))
    return JSON.stringifyJsonElement(root)
}
