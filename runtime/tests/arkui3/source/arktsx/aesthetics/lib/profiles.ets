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
 * Cultural aesthetic profiles — regional judge personas, healthy bands, and
 * composite weights (see the A2UI Aesthetics Scorecard).
 */

import { AestheticAxis, AestheticThresholds, allAxes, axisName } from "./types"

export enum AestheticProfileId {
    US = 0,
    EU = 1,
    CN = 2,
    JP = 3
}

export function aestheticProfileToString(profile: AestheticProfileId): string {
    if (profile === AestheticProfileId.US) return "us"
    if (profile === AestheticProfileId.EU) return "eu"
    if (profile === AestheticProfileId.CN) return "cn"
    if (profile === AestheticProfileId.JP) return "jp"
    return "unknown"
}

/** Parse a profile name as emitted by aestheticProfileToString(); throws on unknown input. */
export function parseAestheticProfile(value: string): AestheticProfileId {
    if (value === "us") return AestheticProfileId.US
    if (value === "eu") return AestheticProfileId.EU
    if (value === "cn") return AestheticProfileId.CN
    if (value === "jp") return AestheticProfileId.JP
    throw new Error(`unknown aesthetic profile: '${value}'`)
}

/**
 * Per-profile overrides of the shared healthy bands. Every field is optional:
 * `undefined` means "use the AestheticThresholds default". Saturation is not
 * optional because there is no meaningful culture-neutral default band.
 */
export class ThresholdDelta {
    readonly densityLow: double | undefined
    readonly densityHigh: double | undefined
    readonly saturationMax: double
    readonly contrastBodyMin: double | undefined

    constructor(
        saturationMax: double,
        densityLow?: double,
        densityHigh?: double,
        contrastBodyMin?: double
    ) {
        this.saturationMax = saturationMax
        this.densityLow = densityLow
        this.densityHigh = densityHigh
        this.contrastBodyMin = contrastBodyMin
    }
}

/** One regional aesthetic stance: judge persona, rubric deltas, bands, weights. */
export class AestheticProfile {
    readonly id: AestheticProfileId
    /** Short human label, e.g. "US — bold hierarchy". */
    readonly label: string
    /** Judge persona paragraph, prepended to the L3 rubric prompt. */
    readonly persona: string
    /** Rubric emphasis deltas, appended to the shared L3 rubric. */
    readonly rubricDelta: string
    /** axisName() -> composite weight; axes absent default to weight 1.0. */
    readonly axisWeights: Map<string, double>
    readonly thresholds: ThresholdDelta

    constructor(
        id: AestheticProfileId,
        label: string,
        persona: string,
        rubricDelta: string,
        axisWeights: Map<string, double>,
        thresholds: ThresholdDelta
    ) {
        this.id = id
        this.label = label
        this.persona = persona
        this.rubricDelta = rubricDelta
        this.axisWeights = axisWeights
        this.thresholds = thresholds
    }

    weightFor(axis: AestheticAxis): double {
        const w = this.axisWeights.get(axisName(axis))
        if (w === undefined) {
            return 1.0
        }
        return w
    }
}

function weights(pairs: AestheticAxis[], values: double[]): Map<string, double> {
    const map = new Map<string, double>()
    for (let i = 0; i < pairs.length; i++) {
        map.set(axisName(pairs[i]), values[i])
    }
    return map
}

// Enum order (US, EU, CN, JP) — indexed by id.valueOf().
const PROFILES: AestheticProfile[] = [
    new AestheticProfile(
        AestheticProfileId.US,
        "US — bold hierarchy",
        "You judge like a senior product designer at a leading US software company. " +
        "You value bold, single-hero visual hierarchy: one dominant element per screen, a clear " +
        "primary action with an explicit, strongly styled call to action, generous whitespace, and " +
        "high contrast. Directness over subtlety; confidence over quietness.",
        "Weigh hierarchy and contrast heaviest. A missing or weak primary CTA is always a finding. " +
        "Whitespace is a feature, not wasted space; screens that feel crowded lose points.",
        weights(
            [AestheticAxis.HIERARCHY, AestheticAxis.CONTRAST, AestheticAxis.AFFORDANCE],
            [1.5, 1.3, 1.2]
        ),
        new ThresholdDelta(0.65, 0.12, 0.45)
    ),
    new AestheticProfile(
        AestheticProfileId.EU,
        "EU — restraint and grid",
        "You judge like a senior designer from the European functionalist tradition " +
        "(Bauhaus and Scandinavian school). You value restraint and quiet information density: " +
        "strict grid alignment, flat color with minimal ornamentation, muted saturation, disciplined " +
        "typography, and accessibility as a floor, not an afterthought. Precision over decoration.",
        "Weigh alignment, consistency, and color discipline heaviest. Decorative effects " +
        "(gradients, shadows used as ornament) are findings unless they carry meaning. " +
        "WCAG AA contrast is a hard minimum for every text pair.",
        weights(
            [AestheticAxis.ALIGNMENT, AestheticAxis.CONSISTENCY, AestheticAxis.COLOR],
            [1.4, 1.3, 1.2]
        ),
        new ThresholdDelta(0.45, 0.15, 0.55, 4.5)
    ),
    new AestheticProfile(
        AestheticProfileId.CN,
        "CN — rich density",
        "You judge like a senior designer of leading Chinese consumer apps. You tolerate and even " +
        "appreciate high information density when it is well organized; vibrant accent colors and " +
        "warm palettes are welcome; clear affordances and immediate action entry points matter. " +
        "Richness over emptiness — but density must be structured, never chaotic.",
        "Do not penalize density itself; penalize unstructured density. Vibrant accents are " +
        "acceptable when they mark actions or state. Weigh affordance clarity heaviest: every " +
        "interactive element must look interactive.",
        weights(
            [AestheticAxis.AFFORDANCE, AestheticAxis.COLOR, AestheticAxis.DENSITY],
            [1.4, 1.2, 0.8]
        ),
        new ThresholdDelta(0.80, 0.20, 0.60)
    ),
    new AestheticProfile(
        AestheticProfileId.JP,
        "JP — ma and precision",
        "You judge like a senior Japanese art director. You value ma (間) — intentional whitespace " +
        "as a design element in its own right; muted, carefully harmonized palettes; fine-grained " +
        "alignment precision; and subtle typographic hierarchy. Economy and calm over loudness; " +
        "every element must earn its place.",
        "Weigh balance and alignment heaviest, at finer tolerance than other profiles. Large " +
        "blanks are acceptable when they frame content (ma), but accidental voids between " +
        "unrelated elements are findings. Prefer muted, harmonized color over saturated accents.",
        weights(
            [AestheticAxis.BALANCE, AestheticAxis.ALIGNMENT, AestheticAxis.COLOR],
            [1.4, 1.3, 1.2]
        ),
        new ThresholdDelta(0.40, 0.08, 0.35)
    )
]

/** The registry — always returns one of the four profiles above. */
export function getAestheticProfile(id: AestheticProfileId): AestheticProfile {
    const index = id.valueOf()
    if (index < 0 || index >= PROFILES.length) {
        throw new Error(`aesthetic profile not registered: ${id}`)
    }
    return PROFILES[index]
}

/** All registered profiles, in enum order (settings pickers, multi-profile sweeps). */
export function allAestheticProfiles(): AestheticProfile[] {
    return [
        getAestheticProfile(AestheticProfileId.US),
        getAestheticProfile(AestheticProfileId.EU),
        getAestheticProfile(AestheticProfileId.CN),
        getAestheticProfile(AestheticProfileId.JP)
    ]
}

/** The profile-adjusted density band. */
export function effectiveDensityBand(profile: AestheticProfile): double[] {
    let low: double = AestheticThresholds.DENSITY_LOW
    const lowOverride = profile.thresholds.densityLow
    if (lowOverride !== undefined) {
        low = lowOverride
    }
    let high: double = AestheticThresholds.DENSITY_HIGH
    const highOverride = profile.thresholds.densityHigh
    if (highOverride !== undefined) {
        high = highOverride
    }
    return [low, high]
}

/**
 * Profile-weighted rollup of an axes map (the composite formula shared by the
 * cascade's active-profile score and the per-region views). Assessed axes
 * only; -1 when the profile has nothing to weigh.
 */
export function weightedComposite(axes: Map<string, double>, profile: AestheticProfile): double {
    let weightSum: double = 0.0
    let scoreSum: double = 0.0
    const axesList = allAxes()
    for (let i = 0; i < axesList.length; i++) {
        const value = axes.get(axisName(axesList[i]))
        if (value !== undefined && value >= 0.0) {
            const weight = profile.weightFor(axesList[i])
            scoreSum += value * weight
            weightSum += weight
        }
    }
    if (weightSum <= 0.0) {
        return -1.0
    }
    return scoreSum / weightSum
}

// ---- profile target vectors -------------------------------------------------
//
// Each cultural profile is also a POINT in axis space — the region its design
// language aims for, independent of the healthy bands (which say "not broken")
// and the weights (which say "what matters when trading off"). Targets are
// priors, not calibrated centroids — data-driven ones are P3 work.

const TARGET_US: double[] = [
    0.80, 0.70, 0.75, 0.60, 0.50, 0.70, 0.70, 1.00, 0.70, 0.80, 0.80, 0.90, 0.70
]
const TARGET_EU: double[] = [
    0.90, 0.80, 0.80, 0.65, 0.65, 0.75, 0.85, 1.00, 0.80, 0.60, 0.70, 0.90, 0.85
]
const TARGET_CN: double[] = [
    0.75, 0.70, 0.65, 0.60, 0.65, 0.70, 0.70, 1.00, 0.60, 0.65, 0.85, 0.90, 0.65
]
const TARGET_JP: double[] = [
    0.90, 0.80, 0.70, 0.85, 0.45, 0.75, 0.75, 1.00, 0.80, 0.60, 0.70, 0.90, 0.85
]

// Enum order (US, EU, CN, JP) — indexed by profile.valueOf().
const PROFILE_TARGETS: double[][] = [TARGET_US, TARGET_EU, TARGET_CN, TARGET_JP]

/** The profile's target point in axis space (13-dim, enum order); a defensive copy. */
export function profileTargetVector(profile: AestheticProfileId): double[] {
    const index = profile.valueOf()
    if (index < 0 || index >= PROFILE_TARGETS.length) {
        throw new Error(`no target vector registered for profile ${profile}`)
    }
    const target = PROFILE_TARGETS[index]
    const copy: double[] = []
    for (let i = 0; i < target.length; i++) {
        copy.push(target[i])
    }
    return copy
}

function axesTargetDistance(axes: Map<string, double>, target: double[]): double {
    let sum: double = 0.0
    let count: int = 0
    const axesList = allAxes()
    for (let i = 0; i < axesList.length; i++) {
        const value = axes.get(axisName(axesList[i]))
        if (value !== undefined && value >= 0.0) {
            sum += Math.abs(value - target[i])
            count++
        }
    }
    if (count === 0) {
        return -1.0
    }
    return sum / count.toDouble()
}

/** Mean |Δ| between the assessed axes and the profile's target; -1 if none assessed. */
export function distanceFromAxesToTarget(axes: Map<string, double>, profile: AestheticProfileId): double {
    const index = profile.valueOf()
    if (index < 0 || index >= PROFILE_TARGETS.length) {
        throw new Error(`no target vector registered for profile ${profile}`)
    }
    return axesTargetDistance(axes, PROFILE_TARGETS[index])
}

/** The profile-adjusted body-text contrast floor. */
export function effectiveContrastBodyMin(profile: AestheticProfile): double {
    const contrastFloor = profile.thresholds.contrastBodyMin
    if (contrastFloor !== undefined) {
        return contrastFloor
    }
    return AestheticThresholds.CONTRAST_BODY_MIN
}
