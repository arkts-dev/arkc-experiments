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
 * L1 pixel heuristics — native grayscale + Otsu binarization (arktsx.cv
 * FrameOps) over the frame, then one typed-array pass for ink profiles,
 * content bounds, and HSV statistics. Violations cite pixel regions.
 */

import { DirectBuffer } from "arktsx.io"
import { FrameOps } from "arktsx.cv"
import {
    AestheticSeverity,
    AestheticThresholds,
    AestheticViolation,
    AestheticAxis
} from "./types"
import { AestheticProfile, effectiveDensityBand } from "./profiles"
import { PixelFrame } from "./pixel-frame"

/** Result of the L1 pass; axes are 0..1 or -1 (honestly unassessed). */
export class PixelAssessment {
    readonly coverage: double
    readonly alignment: double
    readonly density: double
    readonly spacing: double
    readonly color: double
    readonly meanSaturation: double
    readonly violations: AestheticViolation[]
    readonly stats: Map<string, int>

    constructor(
        coverage: double,
        alignment: double,
        density: double,
        spacing: double,
        color: double,
        meanSaturation: double,
        violations: AestheticViolation[],
        stats: Map<string, int>
    ) {
        this.coverage = coverage
        this.alignment = alignment
        this.density = density
        this.spacing = spacing
        this.color = color
        this.meanSaturation = meanSaturation
        this.violations = violations
        this.stats = stats
    }
}

const MAX_VIOLATIONS_PER_AXIS: int = 8

function violation(
    region: string,
    axis: AestheticAxis,
    severity: AestheticSeverity,
    rule: string,
    observed: string,
    expected: string,
    directive: string
): AestheticViolation {
    // L1: pixel-heuristics findings (no component tree addressing).
    return new AestheticViolation(region, axis, severity, rule, observed, expected, directive, undefined, "l1")
}

/**
 * Assess a rendered frame. `spacingSteps` is the theme spacing scale (px);
 * dead-space bands are flagged when longer than
 * AestheticThresholds.DEAD_SPACE_MAX_STEPS × the largest step.
 */
export function assessPixels(
    frame: PixelFrame,
    profile: AestheticProfile,
    spacingSteps: double[]
): PixelAssessment {
    // Downscale large frames before the pixel pass: the L1 signal (ink
    // coverage, content bounds, edge regularity) is structural and needs no
    // full-resolution scan. Capping the long edge at 512 bounds the
    // typed-array copies and the per-pixel loop on phone-resolution frames.
    const MAX_EDGE: int = 512
    let scale: double = 1.0
    let width = frame.width
    let height = frame.height
    let src: DirectBuffer = frame.rgba
    let downscaled: DirectBuffer | undefined = undefined
    if (width > MAX_EDGE || height > MAX_EDGE) {
        scale = (width > height ? width : height).toDouble() / MAX_EDGE.toDouble()
        width = (width.toDouble() / scale).toInt()
        height = (height.toDouble() / scale).toInt()
        downscaled = new DirectBuffer(width * height * 4)
        FrameOps.resizeRgba(frame.rgba, frame.width, frame.height, downscaled, width, height)
        src = downscaled
    }
    const pixels = width * height

    // Native binarization: Otsu marks the minority class as foreground (1),
    // which is content (text, icons, chrome) on both light and dark themes.
    // Typed-array views over a DirectBuffer are snapshots of native memory —
    // take them only AFTER the native ops have written, and never write
    // through them.
    const gray = new DirectBuffer(pixels)
    const mask = new DirectBuffer(pixels)
    const rowInk = new Int32Array(height)
    const colInk = new Int32Array(width)
    let inkPixels: int = 0
    let saturationSum: double = 0.0
    let oversaturated: int = 0
    let opaquePixels: int = 0
    const saturationCap = profile.thresholds.saturationMax
    try {
        FrameOps.grayscale(src, width, height, gray)
        FrameOps.otsuThreshold(gray, width, height, mask, 1.0)
        const rgbaBytes = new Uint8Array(src.asArrayBuffer())
        const maskBytes = new Uint8Array(mask.asArrayBuffer())
        for (let y = 0; y < height; y++) {
            const rowBase = y * width * 4
            const maskRow = y * width
            let rowInkTotal: int = 0
            for (let x = 0; x < width; x++) {
                const i = rowBase + x * 4
                const r = rgbaBytes[i].toInt()
                const g = rgbaBytes[i + 1].toInt()
                const b = rgbaBytes[i + 2].toInt()
                if (rgbaBytes[i + 3] !== 0) {
                    opaquePixels++
                    let maxc = r
                    if (g > maxc) maxc = g
                    if (b > maxc) maxc = b
                    let minc = r
                    if (g < minc) minc = g
                    if (b < minc) minc = b
                    const saturation = maxc === 0 ? 0.0 : (maxc - minc).toDouble() / maxc.toDouble()
                    saturationSum += saturation
                    if (saturation > saturationCap * 1.2) oversaturated++
                }
                if (maskBytes[maskRow + x] !== 0) {
                    inkPixels++
                    rowInkTotal++
                    colInk[x] = colInk[x] + 1
                }
            }
            rowInk[y] = rowInkTotal
        }
    } finally {
        gray.close()
        mask.close()
        if (downscaled !== undefined) downscaled.close()
    }

    const violations: AestheticViolation[] = []
    const stats = new Map<string, int>()
    stats.set("pixels", pixels)
    stats.set("inkPixels", inkPixels)
    const coverage = pixels === 0 ? 0.0 : inkPixels.toDouble() / pixels.toDouble()

    const band = effectiveDensityBand(profile)
    let densityScore: double = 1.0
    if (coverage < AestheticThresholds.DENSITY_EMPTY_GATE) {
        violations.push(violation(
            "screen",
            AestheticAxis.DENSITY,
            AestheticSeverity.GATE,
            "empty-screen",
            `ink coverage ${(coverage * 100).toFixed(1)}%`,
            `at least ${(AestheticThresholds.DENSITY_EMPTY_GATE * 100).toFixed(0)}% of the viewport painted`,
            "The screen is effectively empty after settle; render the intended content before scoring."
        ))
        densityScore = 0.0
    } else if (coverage < band[0] || coverage > band[1]) {
        const bandWidth = Math.max(band[1] - band[0], 0.01)
        const distance = coverage < band[0] ? band[0] - coverage : coverage - band[1]
        densityScore = Math.max(0.0, 1.0 - distance / bandWidth)
        const sparse = coverage < band[0]
        violations.push(violation(
            "screen",
            AestheticAxis.DENSITY,
            AestheticSeverity.WARN,
            "density-band",
            `ink coverage ${(coverage * 100).toFixed(1)}%`,
            `between ${(band[0] * 100).toFixed(0)}% and ${(band[1] * 100).toFixed(0)}% for the ${profile.label} profile`,
            sparse
                ? "Group scattered content or add structure; the screen reads as under-filled."
                : "Group dense content, add breathing room, or move items to a scrollable container."
        ))
    }

    let firstInkRow: int = -1
    let lastInkRow: int = -1
    let firstInkCol: int = -1
    let lastInkCol: int = -1
    const rowInkThreshold = Math.max(width / 200, 1)
    const colInkThreshold = Math.max(height / 200, 1)
    for (let y = 0; y < height; y++) {
        if (rowInk[y] >= rowInkThreshold) {
            if (firstInkRow < 0) firstInkRow = y
            lastInkRow = y
        }
    }
    for (let x = 0; x < width; x++) {
        if (colInk[x] >= colInkThreshold) {
            if (firstInkCol < 0) firstInkCol = x
            lastInkCol = x
        }
    }

    let spacingScore: double = 1.0
    let spacingPenalties: int = 0
    if (firstInkRow >= 0 && lastInkRow >= firstInkRow && firstInkCol >= 0 && lastInkCol >= firstInkCol) {
        // Dead-space bands: interior blank runs longer than the tolerance.
        let largestStep: double = 0.0
        for (let i = 0; i < spacingSteps.length; i++) {
            if (spacingSteps[i] > largestStep) largestStep = spacingSteps[i]
        }
        if (largestStep <= 0.0) largestStep = 32.0
        const maxBlank = AestheticThresholds.DEAD_SPACE_MAX_STEPS * largestStep / scale
        const blankThreshold = rowInkThreshold
        let runStart: int = -1
        let flagged: int = 0
        for (let y = firstInkRow; y <= lastInkRow + 1; y++) {
            const blank = y <= lastInkRow && rowInk[y] < blankThreshold
            if (blank) {
                if (runStart < 0) runStart = y
            } else if (runStart >= 0) {
                const runLength = y - runStart
                if (runLength > maxBlank.toInt() && flagged < MAX_VIOLATIONS_PER_AXIS) {
                    violations.push(violation(
                        `rows ${(runStart.toDouble() * scale).toInt()}..${((y - 1).toDouble() * scale).toInt()}`,
                        AestheticAxis.SPACING,
                        AestheticSeverity.WARN,
                        "dead-space-band",
                        `blank band of ${(runLength.toDouble() * scale).toInt()}px between content`,
                        `no interior blank band longer than ${(maxBlank.toDouble() * scale).toInt()}px`,
                        "Distribute content across the gap, insert a section header, or tighten the layout."
                    ))
                    flagged++
                }
                if (runLength > maxBlank.toInt()) spacingPenalties++
                runStart = -1
            }
        }

        // Margin regularity: opposing insets should be close to symmetric.
        const left = firstInkCol.toDouble()
        const right = (width - 1 - lastInkCol).toDouble()
        const top = firstInkRow.toDouble()
        const bottom = (height - 1 - lastInkRow).toDouble()
        const horizontalSkew = Math.abs(left - right)
        const verticalSkew = Math.abs(top - bottom)
        const marginTolerance = 24.0 / scale
        if (horizontalSkew > marginTolerance && Math.min(left, right) > 0.0) {
            violations.push(violation(
                "screen",
                AestheticAxis.ALIGNMENT,
                AestheticSeverity.WARN,
                "margin-regularity",
                `left inset ${(left * scale).toInt()}px vs right inset ${(right * scale).toInt()}px`,
                "opposing page margins within 24px of each other",
                horizontalSkew > 2.0 * marginTolerance
                    ? "Content is strongly off-center horizontally; balance the page margins."
                    : "Balance the horizontal page margins."
            ))
            spacingPenalties++
        }
        if (verticalSkew > marginTolerance && Math.min(top, bottom) > 0.0) {
            violations.push(violation(
                "screen",
                AestheticAxis.ALIGNMENT,
                AestheticSeverity.WARN,
                "margin-regularity",
                `top inset ${(top * scale).toInt()}px vs bottom inset ${(bottom * scale).toInt()}px`,
                "opposing page margins within 24px of each other",
                "Balance the vertical page margins."
            ))
            spacingPenalties++
        }
        if (spacingPenalties > 0) {
            spacingScore = Math.max(0.0, 1.0 - 0.25 * spacingPenalties.toDouble())
        }
    } else {
        spacingScore = -1.0
    }

    // Content edges are strong jumps in the per-column/row ink counts.
    // Alignment here means grid regularity: the gaps between successive
    // content-start (rising) and content-end (falling) lines should be
    // consistent — a shared grid yields periodic edge positions, jitter
    // yields irregular ones. The bar is deliberately lower than L0's
    // ALIGNMENT_MIN: pixel profiles mix element edges of many widths.
    const alignmentScore = edgeAlignment(rowInk, colInk)
    if (alignmentScore >= 0.0 && alignmentScore < PIXEL_ALIGNMENT_MIN) {
        violations.push(violation(
            "screen",
            AestheticAxis.ALIGNMENT,
            AestheticSeverity.WARN,
            "edge-alignment-pixel",
            `content edge positions are irregular (regularity ${(alignmentScore * 100).toFixed(0)}%)`,
            `edge-line gaps consistent to at least ${(PIXEL_ALIGNMENT_MIN * 100).toFixed(0)}% regularity`,
            "Place element edges on a consistent grid; avoid free, jittered positions."
        ))
    }
    const alignedAlignment = alignmentScore < 0.0 ? -1.0 : alignmentScore

    const meanSaturation = opaquePixels === 0 ? -1.0 : saturationSum / opaquePixels.toDouble()
    let colorScore: double = -1.0
    if (meanSaturation >= 0.0) {
        const oversatFraction = opaquePixels === 0 ? 0.0 : oversaturated.toDouble() / opaquePixels.toDouble()
        colorScore = Math.max(0.0, 1.0 - 2.0 * oversatFraction)
        if (meanSaturation > saturationCap) {
            violations.push(violation(
                "screen",
                AestheticAxis.COLOR,
                AestheticSeverity.WARN,
                "saturation-band",
                `mean saturation ${(meanSaturation * 100).toFixed(0)}% (${(oversatFraction * 100).toFixed(0)}% of pixels over the cap)`,
                `mean saturation at or below ${(saturationCap * 100).toFixed(0)}% for the ${profile.label} profile`,
                "Reduce palette saturation toward muted, harmonized tones; keep vivid accents for actions only."
            ))
        }
        stats.set("oversaturatedPixels", oversaturated)
    }

    stats.set("blankBands", spacingPenalties)
    return new PixelAssessment(
        coverage,
        alignedAlignment,
        densityScore,
        spacingScore,
        colorScore,
        meanSaturation,
        violations,
        stats
    )
}

const PIXEL_ALIGNMENT_MIN: double = 0.5

/** Grid regularity of content edges, combining both orientations. */
function edgeAlignment(rowInk: Int32Array, colInk: Int32Array): double {
    const vertical = profileRegularity(colInk)
    const horizontal = profileRegularity(rowInk)
    if (vertical < 0.0) return horizontal
    if (horizontal < 0.0) return vertical
    return (vertical + horizontal) / 2.0
}

/** Regularity of rising-edge and falling-edge position gaps in one profile. */
function profileRegularity(ink: Int32Array): double {
    const risingScore = gapRegularity(edgePositions(ink, true))
    const fallingScore = gapRegularity(edgePositions(ink, false))
    if (risingScore < 0.0) return fallingScore
    if (fallingScore < 0.0) return risingScore
    return (risingScore + fallingScore) / 2.0
}

/** Strong single-polarity jumps in an ink profile, with a minimum separation. */
function edgePositions(ink: Int32Array, rising: boolean): int[] {
    const n = ink.length
    if (n < 8) return []
    let maxJump: int = 1
    const jumps = new Int32Array(n - 1)
    for (let i = 0; i < n - 1; i++) {
        const diff = (ink[i + 1] - ink[i]).toInt()
        const raw = rising ? diff : -diff
        let jump: int = 0
        if (raw > 0) {
            jump = raw
        }
        jumps[i] = jump
        if (jump > maxJump) maxJump = jump
    }
    const threshold = Math.max((maxJump.toDouble() * 0.15).toInt(), 2)
    const positions: int[] = []
    let lastPos: int = -8
    for (let i = 0; i < n - 1; i++) {
        const isPeak = jumps[i] >= threshold &&
            (i === 0 || jumps[i] >= jumps[i - 1]) &&
            (i === n - 2 || jumps[i] >= jumps[i + 1])
        if (isPeak && i - lastPos >= 4) {
            positions.push(i)
            lastPos = i
        }
    }
    return positions
}

/** 1 - coefficient of variation of consecutive edge-position gaps; -1 when too few edges. */
function gapRegularity(positions: int[]): double {
    if (positions.length < 3) return -1.0
    let gapsSum: double = 0.0
    const gaps: double[] = []
    for (let i = 0; i < positions.length - 1; i++) {
        const gap = (positions[i + 1] - positions[i]).toDouble()
        gaps.push(gap)
        gapsSum += gap
    }
    const count = gaps.length.toDouble()
    const mean = gapsSum / count
    if (mean <= 0.0) return -1.0
    let variance: double = 0.0
    for (let i = 0; i < gaps.length; i++) {
        const deviation = gaps[i] - mean
        variance += deviation * deviation
    }
    variance /= count
    const cv = Math.sqrt(variance) / mean
    return Math.max(0.0, 1.0 - cv)
}
