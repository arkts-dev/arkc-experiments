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
 * Bad-energy localization: turn the Haar pyramid into *where does this
 * screen carry its visual load, and how rough is it* — the spatial companion
 * to the wavelet profile's global numbers.
 *
 * Zones are hotspots of detail energy, weighted by local roughness:
 *
 * - **busyness** — the smoothed per-cell detail energy, normalized by the
 *   slide's own 95th percentile. This tracks the slide body: text blocks,
 *   graphics, dense areas light up; blank space stays dark. A zone always
 *   means "there is the visual mass", which is what an overlay must
 *   correlate with first.
 * - **roughness** — 1 minus the neighborhood concentration of that energy
 *   over a 5×5-cell window. Crisp structure (an isolated card edge, a
 *   divider) concentrates into few cells and reads calm; smeared mush
 *   (dense text, noise patches, dither) spreads and reads rough. At equal
 *   energy a rough cell scores ~2× a crisp one.
 *
 * A tree, when supplied, no longer gates anything — gating on the tree's
 * claims collapsed on real decks (layout bounds are not visual bounds, and
 * a dense template leaves only its fixed whitespace gaps unclaimed, zoning
 * the same center rect on every slide). It contributes a per-zone
 * **signature** instead: leak energy (axis energy beyond the predicted box
 * edges), diagonal share, orientation coherence.
 */

import { MeasuredBox } from "./types"
import { PixelFrame } from "./pixel-frame"
import { hexToColor } from "./dump"
import { frameToGrayDoubles, pyramidBands } from "./spectral"

/** Pyramid side (power of two); non-square frames are anisotropically resampled. */
const PYRAMID_SIZE: int = 256
/** Pyramid pixels per analysis cell → 32×32 grid. */
const CELL_PX: int = 8
/** Level-2 coefficients count half weight: coarser, less certain. */
const LEVEL2_WEIGHT: double = 0.5
/** Normalized cell score that flags a cell. */
const DEFAULT_THRESHOLD: double = 0.45
/** Regions below this many cells are noise, not zones. */
const MIN_REGION_CELLS: int = 4
/** Slack on the predicted edge energy before energy counts as leaked. */
const LEAK_SLACK: double = 1.5
/** Luma steps below this are invisible edges — not worth predicting. */
const MIN_EDGE_STEP: double = 10.0
/** Gain of an ideal step edge of height s crossing one cell:
 *  4 level-1 coefficients × s² plus 2 level-2 × s² × 0.5 weighting. */
const EDGE_GAIN: double = 5.0
/**
 * Absolute busyness floor: below this smoothed energy a cell is blank
 * however it compares to the slide's percentile — near-empty frames must
 * not normalize their rounding noise into zones.
 */
const ENERGY_FLOOR: double = 1500.0
/** Crisp floor of the roughness modulation: busy-but-crisp still counts, at ~half weight. */
const CRISP_FLOOR: double = 0.45
/**
 * The outermost cell ring is window chrome (rounded capture corners, edge
 * shadows) — never the app's doing, so never judged.
 */
const CHROME_CELLS: int = 2
const EPS: double = 1e-9

/** One flagged zone: a connected component of bad cells, in frame pixels. */
export class BadEnergyRegion {
    readonly minX: double
    readonly minY: double
    readonly maxX: double
    readonly maxY: double
    /** Max normalized cell score inside the region (0..1). */
    readonly score: double
    readonly cells: int
    /** Σd² / (Σaxis + Σd²) over the region — non-axis share. */
    readonly diagRatio: double
    /** Mean (1 − orientation coherence) — smeared/isotropic share. */
    readonly noiseRatio: double
    /** Observed energy the tree failed to explain (0 without boxes). */
    readonly leakEnergy: double
    /** Up to three overlapping component ids, largest overlap first. */
    readonly componentIds: string[]
    /** Mean per-cell roughness (1 − neighborhood concentration): mush share. */
    readonly roughness: double
    /**
     * Edge-position regularity along the zone's axes (1 = peaks periodic or
     * few; 0 = smeared aperiodic clutter). max of the x- and y-projections.
     */
    readonly rhythm: double
    /** Peak smoothed energy inside the zone, in raw energy units. */
    readonly busynessMax: double
    /**
     * The judgment: "heavy" (load far beyond the baseline), "unstructured"
     * (rough AND aperiodic), "crowded" (touching a neighboring zone), or
     * "content" (present, organized, unremarkable). Assigned by
     * assignVerdicts after the zone exists — mutable by design.
     */
    verdict: string

    constructor(
        minX: double,
        minY: double,
        maxX: double,
        maxY: double,
        score: double,
        cells: int,
        diagRatio: double,
        noiseRatio: double,
        leakEnergy: double,
        componentIds: string[],
        roughness: double,
        rhythm: double,
        busynessMax: double,
        verdict: string
    ) {
        this.minX = minX
        this.minY = minY
        this.maxX = maxX
        this.maxY = maxY
        this.score = score
        this.cells = cells
        this.diagRatio = diagRatio
        this.noiseRatio = noiseRatio
        this.leakEnergy = leakEnergy
        this.componentIds = componentIds
        this.roughness = roughness
        this.rhythm = rhythm
        this.busynessMax = busynessMax
        this.verdict = verdict
    }

    get width(): double { return this.maxX - this.minX }
    get height(): double { return this.maxY - this.minY }
}

/** Cell grid of badness plus the regions extracted from it. */
export class BadEnergyMap {
    readonly width: int
    readonly height: int
    readonly cols: int
    readonly rows: int
    /** Cell side in frame pixels (x and y differ on non-square frames). */
    readonly cellW: double
    readonly cellH: double
    /** Normalized cell scores, rows × cols row-major (0..1). */
    readonly scores: double[]
    /** The slide's 95th-percentile busyness — the normalizer scores divide by. */
    readonly busynessP95: double
    readonly regions: BadEnergyRegion[]
    /** Whether the tree-based leak detector ran (boxes were supplied). */
    readonly usedTree: boolean

    constructor(
        width: int,
        height: int,
        cols: int,
        rows: int,
        cellW: double,
        cellH: double,
        scores: double[],
        busynessP95: double,
        regions: BadEnergyRegion[],
        usedTree: boolean
    ) {
        this.width = width
        this.height = height
        this.cols = cols
        this.rows = rows
        this.cellW = cellW
        this.cellH = cellH
        this.scores = scores
        this.busynessP95 = busynessP95
        this.regions = regions
        this.usedTree = usedTree
    }

    scoreAt(col: int, row: int): double {
        if (col < 0 || col >= this.cols || row < 0 || row >= this.rows) return 0.0
        return this.scores[row * this.cols + col]
    }
}

/** In-place insertion sort (no comparator-array sort in this runtime). */
function sortDoubles(values: double[]): void {
    for (let i: int = 1; i < values.length; i++) {
        const v = values[i]
        let j: int = i - 1
        while (j >= 0 && values[j] > v) {
            values[j + 1] = values[j]
            j--
        }
        values[j + 1] = v
    }
}

/** Int clamp (Math.max/min mix int literals into Double overloads). */
function clampInt(v: int, lo: int, hi: int): int {
    if (v < lo) return lo
    if (v > hi) return hi
    return v
}

/** Luma of a hex color, walking the ancestor chain over transparent boxes. */
function effectiveLuma(chain: MeasuredBox[], fallback: double): double {
    for (let i: int = chain.length - 1; i >= 0; i--) {
        const color = hexToColor(chain[i].background)
        if (color !== undefined) {
            return 0.2126 * color.red.toDouble() + 0.7152 * color.green.toDouble() + 0.0722 * color.blue.toDouble()
        }
    }
    return fallback
}

/**
 * The bad-energy map of a frame: 32×32 normalized cell scores plus the
 * regions thresholded out of them. Boxes (optional) enable the leak
 * detector and content suppression; without them only raster-local
 * detectors (noise, diagonal) run.
 */
export function badEnergyMap(
    frame: PixelFrame,
    boxes?: MeasuredBox[],
    threshold: double = DEFAULT_THRESHOLD,
    baselineP95: double = 0.0
): BadEnergyMap {
    const cols = PYRAMID_SIZE / CELL_PX
    const rows = cols
    const cellCount = cols * rows

    const gray = frameToGrayDoubles(frame, PYRAMID_SIZE)
    const bands = pyramidBands(gray, PYRAMID_SIZE)
    // Level 1: dim 128, each coefficient covers 2 pyramid px → cell = coef / 4.
    // Level 2: dim 64, 4 px → cell = coef / 2.
    const hh: double[] = []
    const vv: double[] = []
    const dd: double[] = []
    for (let i: int = 0; i < cellCount; i++) {
        hh.push(0.0)
        vv.push(0.0)
        dd.push(0.0)
    }
    const b1 = bands[0]
    for (let cy: int = 0; cy < b1.dim; cy++) {
        for (let cx: int = 0; cx < b1.dim; cx++) {
            const i = cy * b1.dim + cx
            const cell = (cy / 4) * cols + (cx / 4)
            hh[cell] += b1.h[i] * b1.h[i]
            vv[cell] += b1.v[i] * b1.v[i]
            dd[cell] += b1.d[i] * b1.d[i]
        }
    }
    const b2 = bands[1]
    for (let cy: int = 0; cy < b2.dim; cy++) {
        for (let cx: int = 0; cx < b2.dim; cx++) {
            const i = cy * b2.dim + cx
            const cell = (cy / 2) * cols + (cx / 2)
            hh[cell] += LEVEL2_WEIGHT * b2.h[i] * b2.h[i]
            vv[cell] += LEVEL2_WEIGHT * b2.v[i] * b2.v[i]
            dd[cell] += LEVEL2_WEIGHT * b2.d[i] * b2.d[i]
        }
    }

    // Tree side (optional): predicted box-edge energy for the leak
    // SIGNATURE only — nothing is gated on it (see the header note).
    const expected: double[] = []
    for (let i: int = 0; i < cellCount; i++) {
        expected.push(0.0)
    }
    const hasTree = boxes !== undefined && boxes!.length > 0
    const treeBoxes: MeasuredBox[] = []
    if (hasTree) {
        const supplied = boxes!
        for (let i: int = 0; i < supplied.length; i++) {
            treeBoxes.push(supplied[i])
        }
        applyTree(treeBoxes, cols, rows, frame.width, frame.height, expected)
    }

    const cellW = frame.width.toDouble() / cols.toDouble()
    const cellH = frame.height.toDouble() / rows.toDouble()

    // Per-cell total detail energy and orientation coherence (signature).
    const energy: double[] = []
    const leak: double[] = []
    const coherence: double[] = []
    for (let i: int = 0; i < cellCount; i++) {
        energy.push(hh[i] + vv[i] + dd[i])
        leak.push(0.0)
        coherence.push(0.0)
    }
    for (let i: int = 0; i < cellCount; i++) {
        const axis = hh[i] + vv[i]
        coherence[i] = Math.abs(hh[i] - vv[i]) / (axis + EPS)
        if (hasTree) {
            leak[i] = Math.max(0.0, axis - LEAK_SLACK * expected[i])
        }
    }

    // Busyness: 3×3-smoothed energy — single-cell spikes must not fragment
    // regions, and a hotspot is an area, not a pixel.
    const smoothE: double[] = []
    for (let i: int = 0; i < cellCount; i++) {
        smoothE.push(0.0)
    }
    for (let row: int = 0; row < rows; row++) {
        for (let col: int = 0; col < cols; col++) {
            let sum: double = 0.0
            let count: double = 0.0
            for (let dy: int = -1; dy <= 1; dy++) {
                for (let dx: int = -1; dx <= 1; dx++) {
                    const r = row + dy
                    const c = col + dx
                    if (r < 0 || r >= rows || c < 0 || c >= cols) continue
                    sum += energy[r * cols + c]
                    count += 1.0
                }
            }
            smoothE[row * cols + col] = sum / count
        }
    }

    // Roughness: 1 - concentration of energy over a 5×5-cell window.
    // (max·N/Σ − 1)/(N − 1) is 1 when one cell holds everything (crisp
    // isolated structure) and ~0 when the window is uniformly busy (mush).
    const rough: double[] = []
    for (let i: int = 0; i < cellCount; i++) {
        rough.push(0.0)
    }
    for (let row: int = 0; row < rows; row++) {
        for (let col: int = 0; col < cols; col++) {
            let max: double = 0.0
            let sum: double = 0.0
            let n: int = 0
            for (let dy: int = -2; dy <= 2; dy++) {
                for (let dx: int = -2; dx <= 2; dx++) {
                    const r = row + dy
                    const c = col + dx
                    if (r < 0 || r >= rows || c < 0 || c >= cols) continue
                    const e = energy[r * cols + c]
                    sum += e
                    if (e > max) max = e
                    n++
                }
            }
            const count = n.toDouble()
            let conc: double = 0.0
            if (sum > 0.0 && max > 0.0 && count > 1.0) {
                conc = (max * count / sum - 1.0) / (count - 1.0)
            }
            rough[row * cols + col] = 1.0 - conc
        }
    }

    // Robust normalizer: the slide's own 95th-percentile busyness, so zones
    // are relative to THIS slide's load. Chrome cells are never scored.
    const sorted = smoothE.slice()
    sortDoubles(sorted)
    const p95Index = clampInt((sorted.length.toDouble() * 0.95).toInt(), 0, sorted.length - 1)
    const p95 = sorted.length > 0 ? sorted[p95Index] : 0.0

    const scores: double[] = []
    let maxScore: double = 0.0
    for (let row: int = 0; row < rows; row++) {
        for (let col: int = 0; col < cols; col++) {
            const i = row * cols + col
            const chrome = row < CHROME_CELLS || row >= rows - CHROME_CELLS || col < CHROME_CELLS || col >= cols - CHROME_CELLS
            let score: double = 0.0
            if (!chrome && p95 > 0.0) {
                score = (smoothE[i] / p95) * (CRISP_FLOOR + (1.0 - CRISP_FLOOR) * rough[i])
                if (score > 1.0) score = 1.0
            }
            scores.push(score)
            if (score > maxScore) maxScore = score
        }
    }

    // Zone membership rides on busyness alone (score orders zones; the
    // roughness modulation is a judgment, not a membership rule). The
    // normalizer is the DECK baseline when supplied: zones then mean
    // "deviates from the deck's typical load" instead of "this slide's
    // own busiest parts" — presence becomes deviation.
    const normalizer = baselineP95 > 0.0 ? baselineP95 : p95
    const flagFloor = Math.max(threshold * normalizer, ENERGY_FLOOR)
    const regions = extractRegions(smoothE, scores, flagFloor, hh, vv, dd, leak, coherence, rough, cellW, cellH, normalizer, treeBoxes)

    return new BadEnergyMap(
        frame.width,
        frame.height,
        cols,
        rows,
        cellW,
        cellH,
        scores,
        p95,
        regions,
        hasTree
    )
}

/**
 * Paint the tree's predicted box-edge energies into the cell grid — the
 * reference the per-zone leak signature is measured against. Nothing is
 * gated on it.
 */
function applyTree(
    boxes: MeasuredBox[],
    cols: int,
    rows: int,
    frameW: int,
    frameH: int,
    expected: double[]
): void {
    const byPath = new Map<string, MeasuredBox>()
    const isParent = new Map<string, boolean>()
    for (let i: int = 0; i < boxes.length; i++) {
        byPath.set(boxes[i].path, boxes[i])
        isParent.set(boxes[i].parentPath, true)
    }
    const scaleX = PYRAMID_SIZE.toDouble() / frameW.toDouble()
    const scaleY = PYRAMID_SIZE.toDouble() / frameH.toDouble()
    const cellW = frameW.toDouble() / cols.toDouble()
    const cellH = frameH.toDouble() / rows.toDouble()

    // Predicted edges: a visible box boundary is a step of |ΔL| between the
    // box's own background and its container's effective background.
    for (let i: int = 0; i < boxes.length; i++) {
        const box = boxes[i]
        if (!box.visible || box.width <= 0.0 || box.height <= 0.0) continue
        const own = hexToColor(box.background)
        if (own === undefined) continue
        const ownLuma = 0.2126 * own.red.toDouble() + 0.7152 * own.green.toDouble() + 0.0722 * own.blue.toDouble()
        const chain: MeasuredBox[] = []
        let cursor: string | undefined = box.parentPath
        while (cursor !== undefined && chain.length < 16) {
            const parent = byPath.get(cursor)
            if (parent === undefined) break
            chain.push(parent)
            cursor = parent.parentPath
        }
        const step = Math.abs(ownLuma - effectiveLuma(chain, 255.0))
        if (step < MIN_EDGE_STEP) continue

        const x0 = box.x * scaleX
        const x1 = (box.x + box.width) * scaleX
        const y0 = box.y * scaleY
        const y1 = (box.y + box.height) * scaleY
        const gain = EDGE_GAIN * step * step

        // Layout bounds are not visual bounds: padding, corner radius and
        // insets place the rendered edge up to a cell away from the box
        // line, and the resample smears it further. Edges are therefore
        // credited over a ±1-cell band perpendicular to the predicted line —
        // drift beyond one cell (a real misplacement) still leaks, while
        // inset rendering and halos stay dark.
        for (let e: int = 0; e < 2; e++) {
            const ex = e === 0 ? x0 : x1
            const colA = clampInt(Math.floor((ex - CELL_PX) / CELL_PX).toInt(), 0, cols - 1)
            const colB = clampInt(Math.floor((ex + CELL_PX) / CELL_PX).toInt(), 0, cols - 1)
            const rowA = clampInt(Math.floor(y0 / CELL_PX).toInt(), 0, rows - 1)
            const rowB = clampInt(Math.ceil(y1 / CELL_PX - 1.0).toInt(), 0, rows - 1)
            for (let row: int = rowA; row <= rowB; row++) {
                for (let col: int = colA; col <= colB; col++) {
                    expected[row * cols + col] += gain
                }
            }
        }
        for (let e: int = 0; e < 2; e++) {
            const ey = e === 0 ? y0 : y1
            const rowA = clampInt(Math.floor((ey - CELL_PX) / CELL_PX).toInt(), 0, rows - 1)
            const rowB = clampInt(Math.floor((ey + CELL_PX) / CELL_PX).toInt(), 0, rows - 1)
            const colA = clampInt(Math.floor(x0 / CELL_PX).toInt(), 0, cols - 1)
            const colB = clampInt(Math.ceil(x1 / CELL_PX - 1.0).toInt(), 0, cols - 1)
            for (let row: int = rowA; row <= rowB; row++) {
                for (let col: int = colA; col <= colB; col++) {
                    expected[row * cols + col] += gain
                }
            }
        }
    }
}

/** Threshold + connected components over the smoothed raw grid; `scores`
 *  (normalized) only label the output regions. */
function extractRegions(
    smooth: double[],
    scores: double[],
    flagFloor: double,
    hh: double[],
    vv: double[],
    dd: double[],
    leak: double[],
    coherence: double[],
    rough: double[],
    cellW: double,
    cellH: double,
    baseline: double,
    boxes: MeasuredBox[]
): BadEnergyRegion[] {
    const cols = PYRAMID_SIZE / CELL_PX
    const rows = cols
    const cellCount = cols * rows
    const visited: boolean[] = []
    for (let i: int = 0; i < cellCount; i++) {
        visited.push(false)
    }
    const stack: int[] = []
    const regions: BadEnergyRegion[] = []
    // Edge-position projections for the rhythm statistic: V energy per
    // column (where vertical structure sits along x), H energy per row.
    const colV: double[] = []
    const rowH: double[] = []
    for (let c: int = 0; c < cols; c++) {
        colV.push(0.0)
    }
    for (let r: int = 0; r < rows; r++) {
        rowH.push(0.0)
    }
    for (let row: int = 0; row < rows; row++) {
        for (let col: int = 0; col < cols; col++) {
            const i = row * cols + col
            colV[col] += vv[i]
            rowH[row] += hh[i]
        }
    }
    for (let seed: int = 0; seed < cellCount; seed++) {
        if (visited[seed] || smooth[seed] < flagFloor) continue
        stack.length = 0
        stack.push(seed)
        visited[seed] = true
        let minCol = cols
        let maxCol = -1
        let minRow = rows
        let maxRow = -1
        let best: double = 0.0
        let axisSum: double = 0.0
        let diagSum: double = 0.0
        let leakSum: double = 0.0
        let noiseSum: double = 0.0
        let noiseCells: int = 0
        let roughSum: double = 0.0
        let busyMax: double = 0.0
        let cellCountRegion: int = 0
        while (stack.length > 0) {
            const popped = stack.pop()
            if (popped === undefined) break
            const cell: int = popped
            const col = cell % cols
            const row = cell / cols
            cellCountRegion++
            if (col < minCol) minCol = col
            if (col > maxCol) maxCol = col
            if (row < minRow) minRow = row
            if (row > maxRow) maxRow = row
            if (scores[cell] > best) best = scores[cell]
            if (smooth[cell] > busyMax) busyMax = smooth[cell]
            const axis = hh[cell] + vv[cell]
            axisSum += axis
            diagSum += dd[cell]
            leakSum += leak[cell]
            roughSum += rough[cell]
            if (axis > EPS) {
                noiseSum += 1.0 - coherence[cell]
                noiseCells++
            }
            if (col > 0 && !visited[cell - 1] && smooth[cell - 1] >= flagFloor) {
                visited[cell - 1] = true
                stack.push(cell - 1)
            }
            if (col < cols - 1 && !visited[cell + 1] && smooth[cell + 1] >= flagFloor) {
                visited[cell + 1] = true
                stack.push(cell + 1)
            }
            if (row > 0 && !visited[cell - cols] && smooth[cell - cols] >= flagFloor) {
                visited[cell - cols] = true
                stack.push(cell - cols)
            }
            if (row < rows - 1 && !visited[cell + cols] && smooth[cell + cols] >= flagFloor) {
                visited[cell + cols] = true
                stack.push(cell + cols)
            }
        }
        if (cellCountRegion < MIN_REGION_CELLS) continue
        const minX = minCol.toDouble() * cellW
        const minY = minRow.toDouble() * cellH
        const maxX = (maxCol + 1).toDouble() * cellW
        const maxY = (maxRow + 1).toDouble() * cellH
        const colSlice: double[] = []
        for (let c: int = minCol; c <= maxCol; c++) {
            colSlice.push(colV[c])
        }
        const rowSlice: double[] = []
        for (let r: int = minRow; r <= maxRow; r++) {
            rowSlice.push(rowH[r])
        }
        const rhythm = Math.max(projectionRhythm(colSlice), projectionRhythm(rowSlice))
        const roughness = roughSum / cellCountRegion.toDouble()
        const region = new BadEnergyRegion(
            minX,
            minY,
            maxX,
            maxY,
            best,
            cellCountRegion,
            diagSum / (axisSum + diagSum + EPS),
            noiseCells > 0 ? noiseSum / noiseCells.toDouble() : 0.0,
            leakSum,
            overlappingComponents(boxes, minX, minY, maxX, maxY),
            roughness,
            rhythm,
            busyMax,
            "content"
        )
        regions.push(region)
    }
    assignVerdicts(regions, baseline, Math.min(cellW, cellH))
    // Largest score first — the worst zone leads the report.
    const ordered: BadEnergyRegion[] = []
    const pool = regions.slice()
    while (pool.length > 0) {
        let bestIndex: int = 0
        for (let i: int = 1; i < pool.length; i++) {
            if (pool[i].score > pool[bestIndex].score) bestIndex = i
        }
        ordered.push(pool[bestIndex])
        pool.splice(bestIndex, 1)
    }
    return ordered
}

/**
 * Concentration of a 1-D edge-position projection: (max·N/Σ − 1)/(N − 1).
 * Peaky = structure (energy on few strong lines — card edges, baselines,
 * columns); flat = mush (noise and low-contrast soup integrate to similar
 * totals everywhere — gap-regularity cannot see this, flatness can).
 */
function projectionRhythm(values: double[]): double {
    let max: double = 0.0
    let sum: double = 0.0
    for (let i: int = 0; i < values.length; i++) {
        const v = values[i]
        sum += v
        if (v > max) max = v
    }
    const n = values.length.toDouble()
    if (max <= 0.0 || sum <= 0.0 || n < 2.0) return 1.0
    return (max * n / sum - 1.0) / (n - 1.0)
}

/** Verdict thresholds (calibration targets, not laws). */
const ROUGH_VERDICT_MIN: double = 0.55
const RHYTHM_VERDICT_MAX: double = 0.4
const HEAVY_FACTOR: double = 1.5
const CROWD_GAP_FACTOR: double = 0.5

/** Label each zone: the judgment layer over presence. */
function assignVerdicts(regions: BadEnergyRegion[], baseline: double, minCell: double): void {
    for (let i: int = 0; i < regions.length; i++) {
        const r = regions[i]
        let verdict = "content"
        if (r.roughness >= ROUGH_VERDICT_MIN && r.rhythm <= RHYTHM_VERDICT_MAX) {
            verdict = "unstructured"
        } else if (baseline > 0.0 && r.busynessMax >= HEAVY_FACTOR * baseline) {
            verdict = "heavy"
        } else {
            const crowdGap = CROWD_GAP_FACTOR * minCell
            for (let j: int = 0; j < regions.length; j++) {
                if (j == i) continue
                const o = regions[j]
                const gapX = Math.max(r.minX - o.maxX, o.minX - r.maxX, 0.0)
                const gapY = Math.max(r.minY - o.maxY, o.minY - r.maxY, 0.0)
                const gap = Math.max(gapX, gapY)
                if (gap <= crowdGap) {
                    verdict = "crowded"
                    break
                }
            }
        }
        r.verdict = verdict
    }
}

/** Up to three component ids overlapping the region, largest overlap first. */
function overlappingComponents(boxes: MeasuredBox[], minX: double, minY: double, maxX: double, maxY: double): string[] {
    const ids: string[] = []
    const areas: double[] = []
    for (let i: int = 0; i < boxes.length; i++) {
        const box = boxes[i]
        if (!box.visible || box.width <= 0.0 || box.height <= 0.0) continue
        const ow = Math.min(maxX, box.x + box.width) - Math.max(minX, box.x)
        const oh = Math.min(maxY, box.y + box.height) - Math.max(minY, box.y)
        if (ow <= 0.0 || oh <= 0.0) continue
        ids.push(box.id)
        areas.push(ow * oh)
    }
    const top: string[] = []
    while (top.length < 3 && ids.length > 0) {
        let bestIndex: int = 0
        for (let i: int = 1; i < ids.length; i++) {
            if (areas[i] > areas[bestIndex]) bestIndex = i
        }
        top.push(ids[bestIndex])
        ids.splice(bestIndex, 1)
        areas.splice(bestIndex, 1)
    }
    return top
}

/** Report-dialect serialization: summary + regions (grid stays internal). */
export function badEnergyToJSON(map: BadEnergyMap): string {
    const root = new jsonx.JsonElement()
    root.setElement("width", jsonx.JsonElement.createInteger(map.width))
    root.setElement("height", jsonx.JsonElement.createInteger(map.height))
    root.setElement("cols", jsonx.JsonElement.createInteger(map.cols))
    root.setElement("rows", jsonx.JsonElement.createInteger(map.rows))
    root.setElement("cellW", jsonx.JsonElement.createDouble(map.cellW))
    root.setElement("cellH", jsonx.JsonElement.createDouble(map.cellH))
    root.setElement("busynessP95", jsonx.JsonElement.createDouble(map.busynessP95))
    root.setElement("usedTree", jsonx.JsonElement.createBoolean(map.usedTree))
    root.setElement("regionCount", jsonx.JsonElement.createInteger(map.regions.length))
    const items: jsonx.JsonElement[] = []
    for (let i: int = 0; i < map.regions.length; i++) {
        const region = map.regions[i]
        const item = new jsonx.JsonElement()
        item.setElement("minX", jsonx.JsonElement.createDouble(region.minX))
        item.setElement("minY", jsonx.JsonElement.createDouble(region.minY))
        item.setElement("maxX", jsonx.JsonElement.createDouble(region.maxX))
        item.setElement("maxY", jsonx.JsonElement.createDouble(region.maxY))
        item.setElement("score", jsonx.JsonElement.createDouble(region.score))
        item.setElement("cells", jsonx.JsonElement.createInteger(region.cells))
        item.setElement("diagRatio", jsonx.JsonElement.createDouble(region.diagRatio))
        item.setElement("noiseRatio", jsonx.JsonElement.createDouble(region.noiseRatio))
        item.setElement("leakEnergy", jsonx.JsonElement.createDouble(region.leakEnergy))
        item.setElement("roughness", jsonx.JsonElement.createDouble(region.roughness))
        item.setElement("rhythm", jsonx.JsonElement.createDouble(region.rhythm))
        item.setElement("busynessMax", jsonx.JsonElement.createDouble(region.busynessMax))
        item.setElement("verdict", jsonx.JsonElement.createString(region.verdict))
        const ids: jsonx.JsonElement[] = []
        for (let c: int = 0; c < region.componentIds.length; c++) {
            ids.push(jsonx.JsonElement.createString(region.componentIds[c]))
        }
        item.setElement("componentIds", jsonx.JsonElement.createArray(ids))
        items.push(item)
    }
    root.setElement("regions", jsonx.JsonElement.createArray(items))
    return JSON.stringifyJsonElement(root)
}
