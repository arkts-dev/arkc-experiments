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
 * The ML-facing feature vector of a judgement: a versioned double[] (12 axes
 * + coverage/meanSaturation/neuralPrior) with -1 for unassessed features.
 * Versioned so consumers never see silent schema drift.
 */

import { allAxes, axisName } from "./types"
import { AestheticProfileId, distanceFromAxesToTarget, profileTargetVector } from "./profiles"
import { JudgementReport } from "./cascade"

export const FEATURE_VECTOR_VERSION: int = 1

const EXTRA_FEATURE_NAMES: string[] = ["coverage", "meanSaturation", "neuralPrior"]

/** Column labels in vector order — pin the layout in tests and dashboards. */
export function featureVectorNames(): string[] {
    const names: string[] = []
    const axes = allAxes()
    for (let i = 0; i < axes.length; i++) {
        names.push(axisName(axes[i]))
    }
    for (let i = 0; i < EXTRA_FEATURE_NAMES.length; i++) {
        names.push(EXTRA_FEATURE_NAMES[i])
    }
    return names
}

/** The report as a fixed-order vector; unassessed features keep -1. */
export function featureVector(report: JudgementReport): double[] {
    const vector: double[] = []
    const axes = allAxes()
    for (let i = 0; i < axes.length; i++) {
        vector.push(report.scoreFor(axes[i]))
    }
    vector.push(report.coverage)
    vector.push(report.meanSaturation)
    vector.push(report.neuralPrior)
    return vector
}

/** 1.0 where the vector is assessed, 0.0 where it is -1 (missing). */
export function featureMask(report: JudgementReport): double[] {
    const vector = featureVector(report)
    const mask: double[] = []
    for (let i = 0; i < vector.length; i++) {
        if (vector[i] >= 0.0) {
            mask.push(1.0)
        } else {
            mask.push(0.0)
        }
    }
    return mask
}

/**
 * Mean absolute difference over co-assessed features — the "how far apart
 * are these two screens" number for caching/dedup and trajectory tracking.
 * -1 when the reports share no assessed feature.
 */
export function featureDistance(first: JudgementReport, second: JudgementReport): double {
    return maskedDistance(featureVector(first), featureVector(second), featureMask(first), featureMask(second))
}

/**
 * Cosine similarity over co-assessed features (inputs are non-negative, so
 * the result is 0..1). -1 when the reports share no assessed feature or a
 * norm degenerates to zero.
 */
export function featureCosineSimilarity(first: JudgementReport, second: JudgementReport): double {
    const vectorA = featureVector(first)
    const vectorB = featureVector(second)
    const maskA = featureMask(first)
    const maskB = featureMask(second)
    let dot: double = 0.0
    let normA: double = 0.0
    let normB: double = 0.0
    for (let i = 0; i < vectorA.length; i++) {
        if (maskA[i] > 0.0 && maskB[i] > 0.0) {
            dot += vectorA[i] * vectorB[i]
            normA += vectorA[i] * vectorA[i]
            normB += vectorB[i] * vectorB[i]
        }
    }
    if (normA <= 0.0 || normB <= 0.0) {
        return -1.0
    }
    return dot / (Math.sqrt(normA) * Math.sqrt(normB))
}

function maskedDistance(vectorA: double[], vectorB: double[], maskA: double[], maskB: double[]): double {
    let sum: double = 0.0
    let count: int = 0
    for (let i = 0; i < vectorA.length; i++) {
        if (maskA[i] > 0.0 && maskB[i] > 0.0) {
            sum += Math.abs(vectorA[i] - vectorB[i])
            count++
        }
    }
    if (count === 0) {
        return -1.0
    }
    return sum / count.toDouble()
}

// ---- regional views -----------------------------------------------------------
//
// Target vectors and the composite/distance math live in profiles.ets (the
// profile owns its weights and its target point); these report-facing
// wrappers keep the feature-vector API in one file.

/** The profile's target point in axis space; see profiles.profileTargetVector. */
export function targetVector(profile: AestheticProfileId): double[] {
    return profileTargetVector(profile)
}

/**
 * Mean |Δ| between the report's assessed axes and the profile's target —
 * "how far from JP-ness is this screen". Unassessed axes are skipped rather
 * than imputed; -1 when no axis was assessed.
 */
export function distanceToProfileTarget(report: JudgementReport, profile: AestheticProfileId): double {
    return distanceFromAxesToTarget(report.axes, profile)
}
