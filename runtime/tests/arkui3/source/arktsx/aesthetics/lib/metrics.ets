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

import { AestheticAxis, AestheticFix, AestheticSeverity, AestheticThresholds, AestheticViolation, MeasuredBox } from "./types"

/** Cap per axis so a pathological screen cannot flood the report; the count dropped is recorded in stats. */
const MAX_VIOLATIONS_PER_AXIS: int = 8

/**
 * Gaps larger than this multiple of the largest theme step are layout
 * distribution (flex space-between, icon grids, section whitespace), not a
 * spacing-token decision — the L1 dead-space metric owns those. The +1 in the
 * caller folds in the on-grid tolerance so a 32.5px gap still reads "on grid".
 */
const DISTRIBUTION_GAP_MULTIPLIER: double = 1.0

/**
 * A human-readable identifier for a box, used in violation citations instead
 * of the raw (unstable) node id "n_15". A jsonx id (stamped or inherited,
 * `id !== path`) is the addressable citation — the generator and the fix both
 * speak it — so it wins outright. Otherwise: the semantic label / text
 * content prefixed by the node type, skipping the degenerate `Text "Text"`
 * shape where the label just repeats the kind; falling back to the raw id.
 */
function boxLabel(b: MeasuredBox): string {
    if (b.id !== b.path) return b.id
    const name = b.label.length > 0 ? b.label : (b.hasText && b.text.length > 0 ? b.text : "")
    if (name.length > 0 && name !== b.kind) {
        const type = b.kind.length > 0 && b.kind !== "Component" ? b.kind : ""
        return type.length > 0 ? `${type} "${name}"` : name
    }
    // No distinguishing label: a bare kind ("Text", "Component") names every
    // node of that type, so the path (e.g. "Root/Column[1]/Text[2]") is the
    // more specific citation.
    return b.path
}

/** Result of the pure geometry pass: six axis scores plus violations and counters. */
export class GeometryAssessment {
    readonly alignment: double
    readonly spacing: double
    readonly contrast: double
    readonly balance: double
    readonly symmetry: double
    readonly density: double
    readonly violations: AestheticViolation[]
    readonly stats: Map<string, int>

    constructor(
        alignment: double,
        spacing: double,
        contrast: double,
        balance: double,
        symmetry: double,
        density: double,
        violations: AestheticViolation[],
        stats: Map<string, int>
    ) {
        this.alignment = alignment
        this.spacing = spacing
        this.contrast = contrast
        this.balance = balance
        this.symmetry = symmetry
        this.density = density
        this.violations = violations
        this.stats = stats
    }
}

/** One (value, boxIndex) pair used for edge clustering in the alignment metric. */
class ValueSlot {
    value: double
    boxIndex: int

    constructor(value: double, boxIndex: int) {
        this.value = value
        this.boxIndex = boxIndex
    }
}

/** Fixed-precision formatting for doubles (number.toFixed is the only formatter). */
function fmt(v: double, fractionDigits: int): string {
    const n: number = v
    return n.toFixed(fractionDigits)
}

/** "2, 4, 8" — double[] has no join; build it. */
function stepsToString(steps: double[]): string {
    let out = ""
    for (let i = 0; i < steps.length; i++) {
        if (i > 0) out += ", "
        out += fmt(steps[i], 0)
    }
    return out
}

function weightsToString(weights: double[]): string {
    let out = ""
    for (let i = 0; i < weights.length; i++) {
        if (i > 0) out += ", "
        out += fmt(weights[i], 2)
    }
    return out
}

function containsBox(outer: MeasuredBox, inner: MeasuredBox): boolean {
    return inner.x >= outer.x - 0.5 &&
        inner.y >= outer.y - 0.5 &&
        inner.right() <= outer.right() + 0.5 &&
        inner.bottom() <= outer.bottom() + 0.5
}

function isAncestorPath(ancestorPath: string, path: string): boolean {
    return path.length > ancestorPath.length && path.startsWith(ancestorPath + "/")
}

/**
 * Mechanical contrast fix: repaint the text pure black or pure white —
 * whichever contrasts more with the resolved backdrop. Both extremes pass
 * AA against any solid color, so the choice is a luminance comparison on
 * the backdrop hex (Color.toString: "RRGGBB" or "RRGGBBAA"). Only text
 * boxes carrying a jsonx id can be addressed; others are left to the LLM.
 */
function textContrastFix(b: MeasuredBox): AestheticFix | undefined {
    if (b.id === b.path || b.background.length < 6) return undefined
    const r = parseInt("0x" + b.background.substring(0, 2)) / 255.0
    const g = parseInt("0x" + b.background.substring(2, 4)) / 255.0
    const bl = parseInt("0x" + b.background.substring(4, 6)) / 255.0
    // WCAG relative luminance (sRGB linearization)
    const lin = (c: double): double => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
    const luma = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(bl)
    // black ratio = (L+0.05)/0.05, white ratio = 1.05/(L+0.05); black wins
    // while (L+0.05)^2 < 1.05*0.05
    const value = (luma + 0.05) * (luma + 0.05) < 0.0525 ? "#FFFFFF" : "#000000"
    return new AestheticFix(b.id, "fontColor", value)
}

function nearestStep(gap: double, steps: double[]): double {
    let best: double = steps[0]
    let bestDist: double = Math.abs(gap - steps[0])
    for (let i = 1; i < steps.length; i++) {
        const dist = Math.abs(gap - steps[i])
        if (dist < bestDist) {
            bestDist = dist
            best = steps[i]
        }
    }
    return best
}

/**
 * Alignment: a box counts as aligned when at least one of its six features
 * (left/center/right x, top/center/bottom y) shares a 1px cluster with another
 * box. Score = aligned boxes / visible boxes.
 */
function alignmentMetric(boxes: MeasuredBox[], violations: AestheticViolation[], stats: Map<string, int>): double {
    const n = boxes.length
    if (n < 2) {
        return n === 1 ? 1.0 : -1
    }
    const aligned: boolean[] = []
    for (let i = 0; i < n; i++) {
        aligned.push(false)
    }
    const tol = AestheticThresholds.ALIGN_TOLERANCE_PX
    // 6 features per box; cluster each feature column independently
    for (let feature = 0; feature < 6; feature++) {
        const slots: ValueSlot[] = []
        for (let i = 0; i < n; i++) {
            const b = boxes[i]
            let v: double = 0
            if (feature === 0) v = b.x
            if (feature === 1) v = b.centerX()
            if (feature === 2) v = b.right()
            if (feature === 3) v = b.y
            if (feature === 4) v = b.centerY()
            if (feature === 5) v = b.bottom()
            slots.push(new ValueSlot(v, i))
        }
        slots.sort((a: ValueSlot, b: ValueSlot): int => {
            if (a.value < b.value) return -1
            if (a.value > b.value) return 1
            return 0
        })
        // chain clustering: consecutive values within tolerance share a cluster
        let clusterStart = 0
        for (let k = 1; k <= slots.length; k++) {
            const breaks = k === slots.length || slots[k].value - slots[clusterStart].value > tol
            if (breaks) {
                const size = k - clusterStart
                if (size >= 2) {
                    for (let m = clusterStart; m < k; m++) {
                        aligned[slots[m].boxIndex] = true
                    }
                }
                clusterStart = k
            }
        }
    }
    let alignedCount = 0
    for (let i = 0; i < n; i++) {
        if (aligned[i]) alignedCount++
    }
    const score = alignedCount.toDouble() / n.toDouble()
    if (score < AestheticThresholds.ALIGNMENT_MIN) {
        let emitted = 0
        for (let i = 0; i < n && emitted < MAX_VIOLATIONS_PER_AXIS; i++) {
            if (aligned[i]) continue
            const b = boxes[i]
            violations.push(new AestheticViolation(
                boxLabel(b),
                AestheticAxis.ALIGNMENT,
                AestheticSeverity.WARN,
                "edge-alignment",
                `no edge or center of "${boxLabel(b)}" (${b.kind} at ${b.x.toFixed(1)},${b.y.toFixed(1)} ${b.width.toFixed(0)}x${b.height.toFixed(0)}) is within ${tol}px of any other element`,
                `at least one feature aligned within ${tol}px (score >= ${AestheticThresholds.ALIGNMENT_MIN})`,
                `Align "${boxLabel(b)}": snap its left or top edge (or center) to a column/row shared with sibling elements.`
            ))
            emitted++
        }
        stats.set("alignmentViolationsDropped", (n - alignedCount > emitted ? (n - alignedCount - emitted) : 0).toInt())
    }
    return score
}

/**
 * Spacing: gaps between reading-order adjacent siblings must sit within 1px of
 * a theme step (or 0 for packed layouts). Score = on-grid gaps / total gaps.
 */
function spacingMetric(
    boxes: MeasuredBox[],
    steps: double[],
    violations: AestheticViolation[],
    stats: Map<string, int>
): double {
    const groups = new Map<string, MeasuredBox[]>()
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        const list = groups.get(b.parentPath)
        if (list === undefined) {
            groups.set(b.parentPath, [b])
        } else {
            list.push(b)
        }
    }
    const tolerated: double[] = [0.0]
    for (let i = 0; i < steps.length; i++) {
        tolerated.push(steps[i])
    }
    let maxStep: double = 0.0
    for (let i = 0; i < steps.length; i++) {
        if (steps[i] > maxStep) maxStep = steps[i]
    }
    // Gaps beyond the spacing scale are distribution, not token spacing.
    const distributionThreshold = maxStep > 0.0
        ? DISTRIBUTION_GAP_MULTIPLIER * maxStep + AestheticThresholds.SPACING_OFFGRID_DIRECTIVE_PX
        : -1.0
    let total = 0
    let onGrid = 0
    const offenders: MeasuredBox[] = []
    const offenderGaps: double[] = []
    const offenderSteps: double[] = []
    const offenderNextIds: string[] = []
    const offenderVerticals: boolean[] = []
    for (const group of groups.values()) {
        // vertical gaps: sorted by y, horizontally overlapping
        const byY = group.slice()
        byY.sort((a: MeasuredBox, b: MeasuredBox): int => a.y < b.y ? -1 : (a.y > b.y ? 1 : 0))
        for (let i = 1; i < byY.length; i++) {
            const a = byY[i - 1]
            const b = byY[i]
            const overlap = Math.min(a.right(), b.right()) - Math.max(a.x, b.x)
            if (overlap <= 0 || b.y < a.bottom() - 0.5) continue
            const gap = b.y - a.bottom()
            if (distributionThreshold > 0.0 && gap > distributionThreshold) continue
            total++
            if (isOnGrid(gap, tolerated)) {
                onGrid++
            } else {
                recordGapOffender(a, b, gap, true, tolerated, offenders, offenderGaps, offenderSteps, offenderNextIds, offenderVerticals)
            }
        }
        // horizontal gaps: sorted by x, vertically overlapping
        const byX = group.slice()
        byX.sort((a: MeasuredBox, b: MeasuredBox): int => a.x < b.x ? -1 : (a.x > b.x ? 1 : 0))
        for (let i = 1; i < byX.length; i++) {
            const a = byX[i - 1]
            const b = byX[i]
            const overlap = Math.min(a.bottom(), b.bottom()) - Math.max(a.y, b.y)
            if (overlap <= 0 || b.x < a.right() - 0.5) continue
            const gap = b.x - a.right()
            if (distributionThreshold > 0.0 && gap > distributionThreshold) continue
            total++
            if (isOnGrid(gap, tolerated)) {
                onGrid++
            } else {
                recordGapOffender(a, b, gap, false, tolerated, offenders, offenderGaps, offenderSteps, offenderNextIds, offenderVerticals)
            }
        }
    }
    stats.set("gaps", total)
    stats.set("onGridGaps", onGrid)
    if (total === 0) {
        return -1
    }
    const score = onGrid.toDouble() / total.toDouble()
    if (score < AestheticThresholds.SPACING_MIN) {
        // Path → box lookup so gap fixes can target the pair's parent container
        // (the container's gap token is what a mechanical edit can set).
        const byPath = new Map<string, MeasuredBox>()
        for (let i = 0; i < boxes.length; i++) {
            byPath.set(boxes[i].path, boxes[i])
        }
        for (let i = 0; i < offenders.length && i < MAX_VIOLATIONS_PER_AXIS; i++) {
            // The gap lives on the pair's parent: a Row for horizontal gaps, a
            // Column for vertical ones. Only a jsonx-stamped parent (id set,
            // not a generated path) can be addressed by a logical edit.
            const parent = byPath.get(offenders[i].parentPath)
            let fix: AestheticFix | undefined = undefined
            let directive = `Set the gap between "${boxLabel(offenders[i])}" and "${offenderNextIds[i]}" to the ${offenderSteps[i].toFixed(0)}px theme step instead of ${offenderGaps[i].toFixed(1)}px.`
            if (parent !== undefined) {
                const want = offenderVerticals[i] ? "Column" : "Row"
                if (parent.id !== parent.path && parent.kind === want) {
                    fix = new AestheticFix(parent.id, "itemMargin", offenderSteps[i].toFixed(0))
                } else if (parent.id === parent.path) {
                    // Framework wrapper (Scrollable/Container/…): no settable
                    // gap token — the fix is structural for a human/agent.
                    directive += ` The pair sits in a framework ${parent.kind} wrapper — set the gap on the nearest a2ui Row/Column ancestor (or wrap the pair).`
                }
            } else {
                directive += ` No parent container in the supplied geometry — set the gap on the enclosing layout component.`
            }
            violations.push(new AestheticViolation(
                boxLabel(offenders[i]),
                AestheticAxis.SPACING,
                AestheticSeverity.WARN,
                "spacing-on-grid",
                `gap between "${boxLabel(offenders[i])}" and "${offenderNextIds[i]}" is ${offenderGaps[i].toFixed(1)}px`,
                `within ${AestheticThresholds.SPACING_OFFGRID_DIRECTIVE_PX}px of a theme step (${steps.join(", ")} or 0)`,
                directive,
                fix
            ))
        }
        stats.set("spacingViolationsDropped", (offenders.length > MAX_VIOLATIONS_PER_AXIS ? offenders.length - MAX_VIOLATIONS_PER_AXIS : 0).toInt())
    }
    return score
}

function isOnGrid(gap: double, tolerated: double[]): boolean {
    for (let i = 0; i < tolerated.length; i++) {
        if (Math.abs(gap - tolerated[i]) <= AestheticThresholds.SPACING_OFFGRID_DIRECTIVE_PX) {
            return true
        }
    }
    return false
}

function recordGapOffender(
    a: MeasuredBox,
    b: MeasuredBox,
    gap: double,
    vertical: boolean,
    tolerated: double[],
    offenders: MeasuredBox[],
    offenderGaps: double[],
    offenderSteps: double[],
    offenderNextIds: string[],
    offenderVerticals: boolean[]
): void {
    offenders.push(a)
    offenderGaps.push(gap)
    offenderSteps.push(nearestStep(gap, tolerated))
    offenderNextIds.push(boxLabel(b))
    offenderVerticals.push(vertical)
}

/**
 * Contrast: fraction of assessed text elements whose precomputed ratio meets
 * WCAG AA for body text. Below 3.0 is a GATE (unreadable).
 */
function contrastMetric(boxes: MeasuredBox[], violations: AestheticViolation[], stats: Map<string, int>): double {
    let pairs = 0
    let passing = 0
    let gates = 0
    let warns = 0
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (!b.hasText || b.contrast <= 0) continue
        pairs++
        if (b.contrast >= AestheticThresholds.CONTRAST_BODY_MIN) {
            passing++
        } else if (b.contrast < AestheticThresholds.CONTRAST_GATE_MIN) {
            gates++
            if (gates + warns <= MAX_VIOLATIONS_PER_AXIS) {
                violations.push(new AestheticViolation(
                    boxLabel(b),
                    AestheticAxis.CONTRAST,
                    AestheticSeverity.GATE,
                    "wcag-contrast",
                    `text contrast ${b.contrast.toFixed(2)}:1 (${b.foreground} on ${b.background})`,
                    `>= ${AestheticThresholds.CONTRAST_BODY_MIN}:1 for body text`,
                    `Text on "${boxLabel(b)}" is near-invisible: change text color ${b.foreground} or background ${b.background} so contrast reaches at least ${AestheticThresholds.CONTRAST_BODY_MIN}:1.`,
                    textContrastFix(b)
                ))
            }
        } else {
            warns++
            if (gates + warns <= MAX_VIOLATIONS_PER_AXIS) {
                violations.push(new AestheticViolation(
                    boxLabel(b),
                    AestheticAxis.CONTRAST,
                    AestheticSeverity.WARN,
                    "wcag-contrast",
                    `text contrast ${b.contrast.toFixed(2)}:1 (${b.foreground} on ${b.background})`,
                    `>= ${AestheticThresholds.CONTRAST_BODY_MIN}:1 for body text`,
                    `Increase contrast of "${boxLabel(b)}": darken or lighten the text color ${b.foreground} against ${b.background} to at least ${AestheticThresholds.CONTRAST_BODY_MIN}:1.`,
                    textContrastFix(b)
                ))
            }
        }
    }
    stats.set("contrastPairs", pairs)
    stats.set("contrastGates", gates)
    stats.set("contrastWarns", warns)
    if (pairs === 0) {
        return -1
    }
    return passing.toDouble() / pairs.toDouble()
}

/**
 * Balance (Ngo): quadrant ink coverage; B = 1 - (heaviest - lightest) /
 * (heaviest + lightest). Screen-sized containers are excluded.
 */
function balanceMetric(boxes: MeasuredBox[], screenW: double, screenH: double, violations: AestheticViolation[]): double {
    const screenArea = screenW * screenH
    if (screenArea <= 0) {
        return -1
    }
    const quadrantArea = screenArea / 4
    const weights: double[] = [0, 0, 0, 0]
    const midX = screenW / 2
    const midY = screenH / 2
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (b.area() >= screenArea * 0.9) continue
        const ix0 = Math.max(b.x, 0)
        const iy0 = Math.max(b.y, 0)
        const ix1 = Math.min(b.right(), screenW)
        const iy1 = Math.min(b.bottom(), screenH)
        if (ix1 <= ix0 || iy1 <= iy0) continue
        const area = (ix1 - ix0) * (iy1 - iy0)
        if (b.x + b.width / 2 < midX) {
            if (b.y + b.height / 2 < midY) weights[0] += area / quadrantArea
            else weights[2] += area / quadrantArea
        } else {
            if (b.y + b.height / 2 < midY) weights[1] += area / quadrantArea
            else weights[3] += area / quadrantArea
        }
    }
    const heaviest = Math.max(weights[0], Math.max(weights[1], Math.max(weights[2], weights[3])))
    const lightest = Math.min(weights[0], Math.min(weights[1], Math.min(weights[2], weights[3])))
    if (heaviest + lightest <= 0) {
        return -1
    }
    // The Ngo formula degenerates to 0 whenever a quadrant is empty (lightest
    // = 0): content confined to a half is sparse/lopsided by construction, not
    // "unbalanced" — the density metric already owns the sparse signal. Only a
    // screen that fills three or more quadrants has a meaningful balance.
    let populatedQuadrants = 0
    for (let i = 0; i < 4; i++) {
        if (weights[i] > 0.0001) populatedQuadrants++
    }
    if (populatedQuadrants < 3) {
        return -1
    }
    const score = 1 - (heaviest - lightest) / (heaviest + lightest)
    if (score < AestheticThresholds.BALANCE_MIN) {
        const quadrant = heaviest === weights[0] ? "top-left" : heaviest === weights[1] ? "top-right"
            : heaviest === weights[2] ? "bottom-left" : "bottom-right"
        violations.push(new AestheticViolation(
            "screen",
            AestheticAxis.BALANCE,
            AestheticSeverity.WARN,
            "ngo-balance",
            `quadrant weights ${weights.map((w: double): string => w.toFixed(2)).join(", ")} (balance ${score.toFixed(2)})`,
            `balance >= ${AestheticThresholds.BALANCE_MIN}`,
            `The screen is visually heavier in the ${quadrant} quadrant: redistribute elements or add breathing room so mass is more even.`
        ))
    }
    return score
}

/**
 * Number of distinct 1-D edge clusters under the given tolerance (chain
 * clustering, the same idea as alignmentMetric). Two boxes whose left/top
 * edges sit within `tol` share a column/row; boxes further apart start a new
 * one. Used to decide whether a layout is a 2-D composition at all.
 */
function edgeClusterCount(values: double[], tol: double): int {
    if (values.length < 2) {
        return values.length
    }
    const sorted = values.slice()
    sorted.sort((a: double, b: double): int => a < b ? -1 : (a > b ? 1 : 0))
    let clusters = 1
    let clusterStart = sorted[0]
    for (let i = 1; i < sorted.length; i++) {
        if (sorted[i] - clusterStart > tol) {
            clusters++
            clusterStart = sorted[i]
        }
    }
    return clusters
}

/**
 * Symmetry (Ngo): fraction of elements whose mirror image about the vertical or
 * horizontal centerline lands on another element. A centered, mirrored layout
 * scores 1.0; an asymmetric one scores low. Screen-sized containers are
 * excluded (their mirror is themselves, which would inflate the score).
 *
 * Mirror symmetry is a 2-D composition quality: a single column, a single row,
 * or a sparse screen has no mirror twin by design, so those layouts are left
 * unassessed rather than scored as asymmetric.
 */
function symmetryMetric(boxes: MeasuredBox[], screenW: double, screenH: double, violations: AestheticViolation[]): double {
    if (screenW <= 0 || screenH <= 0 || boxes.length < 2) {
        return -1
    }
    const tol = AestheticThresholds.SYMMETRY_TOLERANCE_PX
    const screenArea = screenW * screenH
    // Screen-sized containers are not composition elements; exclude them from
    // both the 2-D guard and the mirror counting below.
    const relevant: MeasuredBox[] = []
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (!b.visible || b.width <= 0 || b.height <= 0) continue
        if (b.area() >= screenArea * 0.9) continue
        relevant.push(b)
    }
    if (relevant.length < 2) {
        return -1
    }
    const xs: double[] = []
    const ys: double[] = []
    for (let i = 0; i < relevant.length; i++) {
        xs.push(relevant[i].x)
        ys.push(relevant[i].y)
    }
    if (edgeClusterCount(xs, AestheticThresholds.ALIGN_TOLERANCE_PX) < 2 ||
        edgeClusterCount(ys, AestheticThresholds.ALIGN_TOLERANCE_PX) < 2) {
        return -1
    }
    let verticalMatched = 0
    let horizontalMatched = 0
    for (let i = 0; i < relevant.length; i++) {
        const b = relevant[i]
        if (mirrorBoxAt(relevant, screenW - b.right(), b.y, b.width, b.height, tol)) verticalMatched++
        if (mirrorBoxAt(relevant, b.x, screenH - b.bottom(), b.width, b.height, tol)) horizontalMatched++
    }
    const score = (verticalMatched.toDouble() + horizontalMatched.toDouble()) / (relevant.length.toDouble() * 2.0)
    if (score < AestheticThresholds.SYMMETRY_MIN) {
        violations.push(new AestheticViolation(
            "screen",
            AestheticAxis.SYMMETRY,
            AestheticSeverity.WARN,
            "mirror-symmetry",
            `symmetry ${score.toFixed(2)} (${verticalMatched}/${horizontalMatched} vertical/horizontal mirrors)`,
            `symmetry >= ${AestheticThresholds.SYMMETRY_MIN}`,
            "The layout is asymmetric: mirror key elements about the centerline, or add a balancing counterpart to the sparse side."
        ))
    }
    return score
}

/** True when some visible box sits at (x, y) with the given size, within tolerance. */
function mirrorBoxAt(boxes: MeasuredBox[], x: double, y: double, width: double, height: double, tolerance: double): boolean {
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (!b.visible) continue
        if (Math.abs(b.x - x) <= tolerance && Math.abs(b.y - y) <= tolerance &&
            Math.abs(b.width - width) <= tolerance && Math.abs(b.height - height) <= tolerance) {
            return true
        }
    }
    return false
}

/**
 * Density: leaf ink coverage of the screen. Healthy band [0.15, 0.45]; below
 * 0.02 the screen is effectively empty — a GATE.
 */
function densityMetric(boxes: MeasuredBox[], screenW: double, screenH: double, violations: AestheticViolation[]): double {
    const screenArea = screenW * screenH
    if (screenArea <= 0) {
        return -1
    }
    // leaves = boxes that are not the parent of any other box
    const isParent = new Map<string, boolean>()
    for (let i = 0; i < boxes.length; i++) {
        isParent.set(boxes[i].parentPath, true)
    }
    let ink: double = 0
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (isParent.has(b.path)) continue
        if (b.area() >= screenArea * 0.9) continue
        const ix0 = Math.max(b.x, 0)
        const iy0 = Math.max(b.y, 0)
        const ix1 = Math.min(b.right(), screenW)
        const iy1 = Math.min(b.bottom(), screenH)
        if (ix1 <= ix0 || iy1 <= iy0) continue
        ink += (ix1 - ix0) * (iy1 - iy0)
    }
    const coverage = ink / screenArea
    let score: double
    if (coverage >= AestheticThresholds.DENSITY_LOW && coverage <= AestheticThresholds.DENSITY_HIGH) {
        score = 1.0
    } else if (coverage < AestheticThresholds.DENSITY_LOW) {
        score = coverage / AestheticThresholds.DENSITY_LOW
    } else {
        const over = coverage - AestheticThresholds.DENSITY_HIGH
        const span = 1 - AestheticThresholds.DENSITY_HIGH
        score = Math.max(1 - over / span, 0)
    }
    if (coverage < AestheticThresholds.DENSITY_EMPTY_GATE) {
        violations.push(new AestheticViolation(
            "screen",
            AestheticAxis.DENSITY,
            AestheticSeverity.GATE,
            "empty-screen",
            `ink coverage ${coverage.toFixed(3)} of screen`,
            `>= ${AestheticThresholds.DENSITY_LOW}`,
            `The screen is effectively empty: render the intended content or an explicit empty/loading state.`
        ))
    } else if (score < 1) {
        const direction = coverage < AestheticThresholds.DENSITY_LOW ? "sparse" : "crowded"
        violations.push(new AestheticViolation(
            "screen",
            AestheticAxis.DENSITY,
            AestheticSeverity.WARN,
            "density-band",
            `ink coverage ${coverage.toFixed(3)} (${direction})`,
            `within [${AestheticThresholds.DENSITY_LOW}, ${AestheticThresholds.DENSITY_HIGH}]`,
            coverage < AestheticThresholds.DENSITY_LOW
                ? `The screen is too sparse: enlarge key elements or reduce empty regions.`
                : `The screen is too crowded: remove or collapse secondary content and increase margins.`
        ))
    }
    return score
}

/**
 * Overlap gate: partially-overlapping boxes that are neither ancestor nor
 * container of each other. Text overlap is a hard GATE.
 */
function overlapMetric(boxes: MeasuredBox[], violations: AestheticViolation[], stats: Map<string, int>): void {
    let overlaps = 0
    for (let i = 0; i < boxes.length; i++) {
        for (let j = i + 1; j < boxes.length; j++) {
            const a = boxes[i]
            const b = boxes[j]
            if (!a.visible || !b.visible) continue
            if (isAncestorPath(a.path, b.path) || isAncestorPath(b.path, a.path)) continue
            const ix0 = Math.max(a.x, b.x)
            const iy0 = Math.max(a.y, b.y)
            const ix1 = Math.min(a.right(), b.right())
            const iy1 = Math.min(a.bottom(), b.bottom())
            if (ix1 <= ix0 || iy1 <= iy0) continue
            // Containment is usually intentional layering (a card inside a
            // container), but text-inside-text never is — the height-0 container
            // bug makes overflowing text land fully inside a sibling's text box,
            // which must be flagged as the overlap it visually is.
            const textOnText = a.hasText && b.hasText
            if (!textOnText && (containsBox(a, b) || containsBox(b, a))) continue
            const area = (ix1 - ix0) * (iy1 - iy0)
            if (area < AestheticThresholds.OVERLAP_MIN_AREA_PX) continue
            overlaps++
            if (overlaps <= MAX_VIOLATIONS_PER_AXIS) {
                const textInvolved = a.hasText || b.hasText
                violations.push(new AestheticViolation(
                    boxLabel(a),
                    AestheticAxis.ALIGNMENT,
                    textInvolved ? AestheticSeverity.GATE : AestheticSeverity.WARN,
                    "element-overlap",
                    `"${boxLabel(a)}" and "${boxLabel(b)}" overlap by ${(ix1 - ix0).toFixed(0)}x${(iy1 - iy0).toFixed(0)}px`,
                    "no partial overlap between unrelated elements",
                    `Elements "${boxLabel(a)}" and "${boxLabel(b)}" overlap: give them separate rows/columns (flex + spacing) or make the overlap intentional layering.`
                ))
            }
        }
    }
    stats.set("overlaps", overlaps)
}

/**
 * Clipped-content check: a text child whose laid-out box extends past its
 * parent's box — the parent measured 0-height / too small and did not wrap.
 * The renderer logs these as "exceeds the constraints offered by its parent";
 * here they become GATE violations the patch agent can act on instead of
 * silently clipped text.
 */
function overflowMetric(boxes: MeasuredBox[], violations: AestheticViolation[], stats: Map<string, int>): void {
    const byPath = new Map<string, MeasuredBox>()
    for (let i = 0; i < boxes.length; i++) byPath.set(boxes[i].path, boxes[i])
    let overflows = 0
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        // Overflow is precisely the content that got clipped: the child (and
        // often its 0-height parent) may be flagged `visible=false`, so this
        // metric must not filter on visibility — only skip genuinely empty boxes.
        if (!b.hasText || b.width <= 0 || b.height <= 0) continue
        const parent = byPath.get(b.parentPath)
        if (parent === undefined) continue
        const overBottom = b.bottom() - parent.bottom()
        const overRight = b.right() - parent.right()
        const overTop = parent.y - b.y
        const overLeft = parent.x - b.x
        const overflowY = Math.max(overBottom, overTop)
        const overflowX = Math.max(overRight, overLeft)
        const overflow = Math.max(overflowY, overflowX)
        if (overflow <= AestheticThresholds.OVERFLOW_TOLERANCE_PX) continue
        overflows++
        if (overflows <= MAX_VIOLATIONS_PER_AXIS) {
            const how = overflowY >= overflowX
                ? `${overflowY.toFixed(0)}px past the container bottom`
                : `${overflowX.toFixed(0)}px past the container right edge`
            violations.push(new AestheticViolation(
                boxLabel(b),
                AestheticAxis.ALIGNMENT,
                AestheticSeverity.GATE,
                "text-overflow",
                `"${boxLabel(b)}" overflows its container by ${how} (container ${parent.width.toFixed(0)}x${parent.height.toFixed(0)})`,
                "text fits within its container",
                `Text "${boxLabel(b)}" is clipped: shorten the text, let its container wrap/measure its content height, or give the container enough height.`
            ))
        }
    }
    stats.set("overflows", overflows)
}

/**
 * Pure L0 geometry pass over laid-out boxes. All inputs are plain records —
 * unit tests construct boxes by hand and verify numbers.
 */
export function assessBoxes(
    boxes: MeasuredBox[],
    screenW: double,
    screenH: double,
    spacingSteps: double[]
): GeometryAssessment {
    const visible: MeasuredBox[] = []
    let textNodes = 0
    let unassessedContrast = 0
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (!b.visible) continue
        if (b.width <= 0 || b.height <= 0) continue
        visible.push(b)
        if (b.hasText) {
            textNodes++
            if (b.contrast <= 0) unassessedContrast++
        }
    }
    const stats = new Map<string, int>()
    stats.set("nodes", boxes.length)
    stats.set("visibleNodes", visible.length)
    stats.set("textNodes", textNodes)
    stats.set("unassessedContrast", unassessedContrast)

    const violations: AestheticViolation[] = []
    const steps = spacingSteps.length > 0 ? spacingSteps : AestheticThresholds.DEFAULT_SPACING_STEPS

    const alignment = alignmentMetric(visible, violations, stats)
    const spacing = spacingMetric(visible, steps, violations, stats)
    const contrast = contrastMetric(visible, violations, stats)
    const balance = balanceMetric(visible, screenW, screenH, violations)
    const symmetry = symmetryMetric(visible, screenW, screenH, violations)
    const density = densityMetric(visible, screenW, screenH, violations)
    overlapMetric(visible, violations, stats)
    // Overflow runs over the FULL box list, not `visible`: a clipped child and
    // its 0-height parent are exactly the boxes `visible` drops, so measuring
    // overflow on the filtered set would always miss the bug.
    overflowMetric(boxes, violations, stats)

    return new GeometryAssessment(alignment, spacing, contrast, balance, symmetry, density, violations, stats)
}
