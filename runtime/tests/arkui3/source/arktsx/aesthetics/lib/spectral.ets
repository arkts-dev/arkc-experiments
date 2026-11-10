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
 * Spectral prototypes — the math half of the dual-domain proposal, kept out
 * of the cascade and the feature vector on purpose: nothing here ships until
 * it discriminates known preferences on real screens (the validation suite is
 * the gatekeeper; see the module note's "fridge" discussion).
 *
 * Continuous domain: radially-averaged power spectral density of the frame
 * (2D FFT → radial bins → log-log slope α). A pure white-noise frame has
 * α ≈ 0; natural images cluster around α ≈ 2 in this power convention; the
 * UI-specific band is unknown until measured on a corpus.
 *
 * Discrete domain: proximity graph over laid-out boxes, its Graph Laplacian
 * (L = D − A), and the low spectrum — λ₂ (algebraic connectivity: how
 * balkanized the layout is), the Fiedler vector (the 1-D spectral embedding
 * whose sign split is the natural bisection), and the eigenvalue decay
 * exponent β (structure vs. sterility vs. chaos).
 */

import { DirectBuffer } from "arktsx.io"
import { FrameOps } from "arktsx.cv"
import { MeasuredBox } from "./types"
import { PixelFrame } from "./pixel-frame"

// ---------------------------------------------------------------------------
// Continuous domain: 2D FFT + radial PSD
// ---------------------------------------------------------------------------

/** Radial PSD of one frame: the curve, the fitted slope, the band split. */
export class SpectralProfile {
    /** Fitted power-law exponent: power ~ frequency^(−alpha). */
    readonly alpha: double
    /** Intercept of the log-log fit (plotting aid). */
    readonly fitIntercept: double
    /** AC-energy fraction below N/8 cycles (macro balance). */
    readonly lowBandFraction: double
    /** AC-energy fraction between N/8 and N/3 (structure). */
    readonly midBandFraction: double
    /** AC-energy fraction above N/3 (fine detail / noise). */
    readonly highBandFraction: double
    /** Radial bin frequencies (1..size/2), one per logPower entry — for plots. */
    readonly frequencies: double[]
    /** log10 of the radial PSD per bin — for plots. */
    readonly logPower: double[]
    /** FFT side length the profile was computed at. */
    readonly fftSize: int

    constructor(
        alpha: double,
        fitIntercept: double,
        lowBandFraction: double,
        midBandFraction: double,
        highBandFraction: double,
        frequencies: double[],
        logPower: double[],
        fftSize: int
    ) {
        this.alpha = alpha
        this.fitIntercept = fitIntercept
        this.lowBandFraction = lowBandFraction
        this.midBandFraction = midBandFraction
        this.highBandFraction = highBandFraction
        this.frequencies = frequencies
        this.logPower = logPower
        this.fftSize = fftSize
    }
}

/**
 * In-place iterative radix-2 FFT on a square double[] pair. `size` must be a
 * power of two; `inverse` flips the twiddle sign and scales by 1/size² on
 * 2D use (callers apply the 2D scaling — fft2d does).
 */
export function fft1d(re: double[], im: double[], offset: int, stride: int, n: int, inverse: boolean): void {
    // Bit-reversal permutation.
    let j: int = 0
    for (let i: int = 0; i < n; i++) {
        if (i < j) {
            const ti = re[offset + i * stride]
            re[offset + i * stride] = re[offset + j * stride]
            re[offset + j * stride] = ti
            const tj = im[offset + i * stride]
            im[offset + i * stride] = im[offset + j * stride]
            im[offset + j * stride] = tj
        }
        let m: int = n >> 1
        while (m >= 2 && j >= m) {
            j -= m
            m = m >> 1
        }
        j += m
    }
    for (let len: int = 2; len <= n; len = len << 1) {
        const ang = (inverse ? 2.0 : -2.0) * Math.PI / len.toDouble()
        const wLenRe = Math.cos(ang)
        const wLenIm = Math.sin(ang)
        const half = len >> 1
        for (let i: int = 0; i < n; i += len) {
            let wRe: double = 1.0
            let wIm: double = 0.0
            for (let k: int = 0; k < half; k++) {
                const aIndex = offset + (i + k) * stride
                const bIndex = offset + (i + k + half) * stride
                const uRe = re[aIndex]
                const uIm = im[aIndex]
                const vRe = re[bIndex] * wRe - im[bIndex] * wIm
                const vIm = re[bIndex] * wIm + im[bIndex] * wRe
                re[aIndex] = uRe + vRe
                im[aIndex] = uIm + vIm
                re[bIndex] = uRe - vRe
                im[bIndex] = uIm - vIm
                const nextWRe = wRe * wLenRe - wIm * wLenIm
                wIm = wRe * wLenIm + wIm * wLenRe
                wRe = nextWRe
            }
        }
    }
    if (inverse) {
        for (let i: int = 0; i < n; i++) {
            re[offset + i * stride] /= n.toDouble()
            im[offset + i * stride] /= n.toDouble()
        }
    }
}

/**
 * 2D FFT of a square size×size double[] pair, in place. Each fft1d pass
 * applies its own 1/n on inverse, so rows+cols already yield the 1/n² the
 * 2-D inverse needs — no extra scaling here (a second 1/n² silently broke
 * the round-trip; the max-normalized synthesis had masked it).
 */
export function fft2d(re: double[], im: double[], size: int, inverse: boolean): void {
    for (let r: int = 0; r < size; r++) {
        fft1d(re, im, r * size, 1, size, inverse)
    }
    for (let c: int = 0; c < size; c++) {
        fft1d(re, im, c, size, size, inverse)
    }
}

/** Frame luminance resampled to size×size, mean-subtracted. */
export function frameToGrayDoubles(frame: PixelFrame, size: int): double[] {
    const resized = new DirectBuffer(size * size * 4)
    const gray = new DirectBuffer(size * size)
    const values: double[] = []
    let mean: double = 0.0
    try {
        FrameOps.resizeRgba(frame.rgba, frame.width, frame.height, resized, size, size)
        FrameOps.grayscale(resized, size, size, gray)
        // Typed-array views are snapshots — take them after the native writes.
        const grayBytes = new Uint8Array(gray.asArrayBuffer())
        for (let i: int = 0; i < size * size; i++) {
            mean += grayBytes[i].toDouble()
        }
        mean /= (size * size).toDouble()
        for (let i: int = 0; i < size * size; i++) {
            values.push(grayBytes[i].toDouble() - mean)
        }
    } finally {
        resized.close()
        gray.close()
    }
    return values
}

/**
 * Radial PSD of a frame's luminance: resize to size×size (power of two),
 * subtract the mean, FFT, bin |F|² by radial frequency, fit the log-log
 * slope over the mid band (bins 2..size/4 — DC excluded, Nyquist edge
 * excluded), and split AC energy into low/mid/high bands.
 */
export function spectralProfile(frame: PixelFrame, size: int = 128): SpectralProfile {
    const re = frameToGrayDoubles(frame, size)
    const im: double[] = []
    for (let i: int = 0; i < re.length; i++) {
        im.push(0.0)
    }
    fft2d(re, im, size, false)

    const half = size >> 1
    // Filled by push: the Array(n) constructor is not a pre-sized fill in
    // this runtime, and indexed writes past a sparse array throw.
    const binSum: double[] = []
    const binCount: int[] = []
    for (let b: int = 0; b <= half; b++) {
        binSum.push(0.0)
        binCount.push(0)
    }
    let totalAc: double = 0.0
    let lowEnergy: double = 0.0
    let midEnergy: double = 0.0
    let highEnergy: double = 0.0
    for (let y: int = 0; y < size; y++) {
        const fy = y < half ? y.toDouble() : (y - size).toDouble()
        for (let x: int = 0; x < size; x++) {
            const fx = x < half ? x.toDouble() : (x - size).toDouble()
            const i = y * size + x
            const power = re[i] * re[i] + im[i] * im[i]
            if (x === 0 && y === 0) continue
            totalAc += power
            const radius = Math.sqrt(fx * fx + fy * fy).toInt()
            const bin = radius > half ? half : radius
            binSum[bin] = binSum[bin] + power
            binCount[bin] = binCount[bin] + 1
            // Band totals use the un-binned radius for exactness.
            const rExact = Math.sqrt(fx * fx + fy * fy)
            if (rExact <= half.toDouble() / 4.0) {
                lowEnergy += power
            } else if (rExact <= half.toDouble() / 1.5) {
                midEnergy += power
            } else {
                highEnergy += power
            }
        }
    }

    const frequencies: double[] = []
    const logPower: double[] = []
    for (let bin: int = 1; bin <= half; bin++) {
        if (binCount[bin] === 0 || binSum[bin] <= 0.0) continue
        frequencies.push(bin.toDouble())
        // The MEAN per annulus, not the sum: annuli hold ~f bins, so the sum
        // would smuggle a +1 slope into every spectrum.
        logPower.push(Math.log10(binSum[bin] / binCount[bin].toDouble()))
    }

    // Least squares of logPower vs log(frequency) over bins 2..size/4.
    let slope: double = 0.0
    let intercept: double = 0.0
    let fitCount: int = 0
    let sumX: double = 0.0
    let sumY: double = 0.0
    for (let i: int = 0; i < frequencies.length; i++) {
        if (frequencies[i] < 2.0 || frequencies[i] > (size / 4).toDouble()) continue
        sumX += Math.log10(frequencies[i])
        sumY += logPower[i]
        fitCount++
    }
    if (fitCount >= 2) {
        const meanX = sumX / fitCount.toDouble()
        const meanY = sumY / fitCount.toDouble()
        let num: double = 0.0
        let den: double = 0.0
        for (let i: int = 0; i < frequencies.length; i++) {
            if (frequencies[i] < 2.0 || frequencies[i] > (size / 4).toDouble()) continue
            const dx = Math.log10(frequencies[i]) - meanX
            num += dx * (logPower[i] - meanY)
            den += dx * dx
        }
        if (den > 0.0) {
            slope = num / den
            intercept = meanY - slope * meanX
        }
    }

    const total = totalAc > 0.0 ? totalAc : 1.0
    return new SpectralProfile(
        -slope,
        intercept,
        lowEnergy / total,
        midEnergy / total,
        highEnergy / total,
        frequencies,
        logPower,
        size
    )
}

// ---------------------------------------------------------------------------
// Space-scale domain: 2-D Haar wavelet pyramid
// ---------------------------------------------------------------------------

/** One decomposition level: oriented detail energies + concentration. */
export class WaveletLevel {
    /** 1 = finest (single-pixel differences); grows coarser by one per level. */
    readonly level: int
    /** Side length of this level's coefficient maps. */
    readonly size: int
    readonly energyH: double
    readonly energyV: double
    readonly energyD: double
    /** This level's total detail energy ÷ total across levels. */
    readonly energyFraction: double
    /**
     * 0 = coefficients uniform (energy smeared), 1 = all energy in one
     * coefficient (maximally peaked). Periodic structure concentrates;
     * jitter flattens — the statistic the global PSD cannot express.
     */
    readonly concentration: double

    constructor(
        level: int,
        size: int,
        energyH: double,
        energyV: double,
        energyD: double,
        energyFraction: double,
        concentration: double
    ) {
        this.level = level
        this.size = size
        this.energyH = energyH
        this.energyV = energyV
        this.energyD = energyD
        this.energyFraction = energyFraction
        this.concentration = concentration
    }
}

/** Haar pyramid summary: scale profile, concentration, Dirichlet grid. */
export class WaveletProfile {
    readonly levels: WaveletLevel[]
    /** Sum of detail energies over all levels (≈ frame variance). */
    readonly totalDetailEnergy: double
    /** Level-1 total detail energy — the discrete Dirichlet energy. */
    readonly dirichletEnergy: double
    /** Level-1 combined |coefficient| map, (size/2)² row-major — the
     *  co-localization grid for "contrast spikes belong on interactives". */
    readonly detailGrid: double[]
    readonly gridSize: int

    constructor(levels: WaveletLevel[], totalDetailEnergy: double, dirichletEnergy: double, detailGrid: double[], gridSize: int) {
        this.levels = levels
        this.totalDetailEnergy = totalDetailEnergy
        this.dirichletEnergy = dirichletEnergy
        this.detailGrid = detailGrid
        this.gridSize = gridSize
    }

    levelAt(level: int): WaveletLevel | undefined {
        for (let i: int = 0; i < this.levels.length; i++) {
            if (this.levels[i].level === level) return this.levels[i]
        }
        return undefined
    }
}

/** One level's oriented detail coefficient maps (dim×dim, row-major). */
export class HaarBands {
    /** 1 = finest (2×2 blocks); grows coarser by one per level. */
    readonly level: int
    /** Side length of each coefficient map. */
    readonly dim: int
    readonly h: double[]
    readonly v: double[]
    readonly d: double[]
    constructor(level: int, dim: int, h: double[], v: double[], d: double[]) {
        this.level = level
        this.dim = dim
        this.h = h
        this.v = v
        this.d = d
    }
}

/**
 * Full Haar decomposition of a square raster (orthonormal 2×2 lifting:
 * LL + H + V + D preserve energy exactly), exposing the raw per-level
 * coefficient maps that localized analyses (bad-energy regions) consume.
 */
/** Full decomposition: detail bands plus the final coarsest averages (LL). */
export class PyramidDecomposition {
    readonly bands: HaarBands[]
    /** Coarsest approximation (mean-subtracted gray), llDim × llDim. */
    readonly ll: double[]
    readonly llDim: int

    constructor(bands: HaarBands[], ll: double[], llDim: int) {
        this.bands = bands
        this.ll = ll
        this.llDim = llDim
    }
}

/** Decompose and keep the LL — what the pyramid tableau displays. */
export function decompose(gray: double[], size: int): PyramidDecomposition {
    let current = gray
    let currentSize = size
    const bands: HaarBands[] = []
    let levelIndex: int = 0
    while (currentSize >= 4) {
        const nextSize = currentSize >> 1
        const h: double[] = []
        const v: double[] = []
        const d: double[] = []
        const averages: double[] = []
        for (let y: int = 0; y < nextSize; y++) {
            for (let x: int = 0; x < nextSize; x++) {
                const a = current[(2 * y) * currentSize + 2 * x]
                const b = current[(2 * y) * currentSize + 2 * x + 1]
                const c = current[(2 * y + 1) * currentSize + 2 * x]
                const e = current[(2 * y + 1) * currentSize + 2 * x + 1]
                h.push((a + b - c - e) / 2.0)
                v.push((a - b + c - e) / 2.0)
                d.push((a - b - c + e) / 2.0)
                averages.push((a + b + c + e) / 2.0)
            }
        }
        bands.push(new HaarBands(levelIndex + 1, nextSize, h, v, d))
        current = averages
        currentSize = nextSize
        levelIndex++
    }
    return new PyramidDecomposition(bands, current, currentSize)
}

export function pyramidBands(gray: double[], size: int): HaarBands[] {
    let current = gray
    let currentSize = size
    const bands: HaarBands[] = []
    let levelIndex: int = 0
    while (currentSize >= 4) {
        const nextSize = currentSize >> 1
        const h: double[] = []
        const v: double[] = []
        const d: double[] = []
        const averages: double[] = []
        for (let y: int = 0; y < nextSize; y++) {
            for (let x: int = 0; x < nextSize; x++) {
                const a = current[(2 * y) * currentSize + 2 * x]
                const b = current[(2 * y) * currentSize + 2 * x + 1]
                const c = current[(2 * y + 1) * currentSize + 2 * x]
                const e = current[(2 * y + 1) * currentSize + 2 * x + 1]
                h.push((a + b - c - e) / 2.0)
                v.push((a - b + c - e) / 2.0)
                d.push((a - b - c + e) / 2.0)
                averages.push((a + b + c + e) / 2.0)
            }
        }
        bands.push(new HaarBands(levelIndex + 1, nextSize, h, v, d))
        current = averages
        currentSize = nextSize
        levelIndex++
    }
    return bands
}

/**
 * 2-D Haar pyramid of the frame's luminance (orthonormal 2×2 lifting:
 * LL + H + V + D preserve energy exactly). The global PSD answers "what
 * frequencies"; this answers "where, at which scale, how coherently" —
 * the space-frequency view non-stationary UIs actually need.
 */
export function waveletProfile(frame: PixelFrame, size: int = 128): WaveletProfile {
    const bands = pyramidBands(frameToGrayDoubles(frame, size), size)
    const energies: double[] = []
    const levelStats: WaveletLevel[] = []
    let dirichlet: double = 0.0
    const detailGrid: double[] = []
    let gridSize: int = 0

    for (let i: int = 0; i < bands.length; i++) {
        const band = bands[i]
        let energyH: double = 0.0
        let energyV: double = 0.0
        let energyD: double = 0.0
        let maxAbs: double = 0.0
        let sumAbs: double = 0.0
        for (let j: int = 0; j < band.h.length; j++) {
            const ch = band.h[j]
            const cv = band.v[j]
            const cd = band.d[j]
            energyH += ch * ch
            energyV += cv * cv
            energyD += cd * cd
            const absH = Math.abs(ch)
            const absV = Math.abs(cv)
            const absD = Math.abs(cd)
            sumAbs += absH + absV + absD
            if (absH > maxAbs) maxAbs = absH
            if (absV > maxAbs) maxAbs = absV
            if (absD > maxAbs) maxAbs = absD
        }
        const total = energyH + energyV + energyD
        energies.push(total)
        const count = (3 * band.dim * band.dim).toDouble()
        let concentration: double = 0.0
        if (sumAbs > 0.0 && maxAbs > 0.0 && count > 1.0) {
            concentration = (maxAbs * count / sumAbs - 1.0) / (count - 1.0)
        }
        levelStats.push(new WaveletLevel(band.level, band.dim, energyH, energyV, energyD, 0.0, concentration))
        if (i === 0) {
            dirichlet = total
            gridSize = band.dim
            for (let j: int = 0; j < band.h.length; j++) {
                detailGrid.push(Math.sqrt(band.h[j] * band.h[j] + band.v[j] * band.v[j]))
            }
        }
    }

    let totalDetail: double = 0.0
    for (let i: int = 0; i < energies.length; i++) {
        totalDetail += energies[i]
    }
    const levels: WaveletLevel[] = []
    for (let i: int = 0; i < levelStats.length; i++) {
        const stat = levelStats[i]
        levels.push(new WaveletLevel(
            stat.level, stat.size, stat.energyH, stat.energyV, stat.energyD,
            totalDetail > 0.0 ? energies[i] / totalDetail : 0.0,
            stat.concentration))
    }
    return new WaveletProfile(levels, totalDetail, dirichlet, detailGrid, gridSize)
}

// ---------------------------------------------------------------------------
// Discrete domain: box-graph Laplacian spectrum
// ---------------------------------------------------------------------------

/** Eigenstructure of the layout's proximity graph. */
export class GraphSpectrum {
    /** Eigenvalues of L = D − A, ascending. */
    readonly eigenvalues: double[]
    /** The Fiedler vector (ψ₂): the eigenvector of the 2nd smallest eigenvalue. */
    readonly fiedlerVector: double[]
    /** λ₂ — algebraic connectivity; ~0 for disconnected/balkanized layouts. */
    readonly algebraicConnectivity: double
    /** Growth exponent: slope of log λ_k vs log k over nonzero interior
     *  eigenvalues (unnormalized L grows with k). Grids ≈ +1 (2-D mesh),
     *  chains ≈ +2 (1-D), clumped mixes read lower. */
    readonly spectrumExponent: double
    readonly nodeCount: int
    /** True when the box set was truncated to the largest maxNodes boxes. */
    readonly truncated: boolean

    constructor(
        eigenvalues: double[],
        fiedlerVector: double[],
        algebraicConnectivity: double,
        spectrumExponent: double,
        nodeCount: int,
        truncated: boolean
    ) {
        this.eigenvalues = eigenvalues
        this.fiedlerVector = fiedlerVector
        this.algebraicConnectivity = algebraicConnectivity
        this.spectrumExponent = spectrumExponent
        this.nodeCount = nodeCount
        this.truncated = truncated
    }
}

/** Eigen-decomposition of a small symmetric matrix (cyclic Jacobi). */
export class JacobiResult {
    readonly values: double[]
    /** Column v corresponds to values[vIndex]. */
    readonly vectors: double[][]

    constructor(values: double[], vectors: double[][]) {
        this.values = values
        this.vectors = vectors
    }
}

export function jacobiEigenvalues(matrix: double[][], maxSweeps: int = 50): JacobiResult {
    const n = matrix.length
    const a: double[][] = []
    for (let i: int = 0; i < n; i++) {
        const row: double[] = []
        for (let j: int = 0; j < n; j++) {
            row.push(matrix[i][j])
        }
        a.push(row)
    }
    const v: double[][] = []
    for (let i: int = 0; i < n; i++) {
        const row: double[] = []
        for (let j: int = 0; j < n; j++) {
            row.push(i === j ? 1.0 : 0.0)
        }
        v.push(row)
    }
    for (let sweep: int = 0; sweep < maxSweeps; sweep++) {
        let off: double = 0.0
        for (let p: int = 0; p < n - 1; p++) {
            for (let q: int = p + 1; q < n; q++) {
                off += a[p][q] * a[p][q]
            }
        }
        if (off < 1e-18) break
        for (let p: int = 0; p < n - 1; p++) {
            for (let q: int = p + 1; q < n; q++) {
                if (Math.abs(a[p][q]) < 1e-15) continue
                const theta = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
                const thetaSign = theta >= 0.0 ? 1.0 : -1.0
                const t = thetaSign / (Math.abs(theta) + Math.sqrt(theta * theta + 1.0))
                const c = 1.0 / Math.sqrt(t * t + 1.0)
                const s = t * c
                for (let k: int = 0; k < n; k++) {
                    const akp = a[k][p]
                    const akq = a[k][q]
                    a[k][p] = c * akp - s * akq
                    a[k][q] = s * akp + c * akq
                }
                for (let k: int = 0; k < n; k++) {
                    const apk = a[p][k]
                    const aqk = a[q][k]
                    a[p][k] = c * apk - s * aqk
                    a[q][k] = s * apk + c * aqk
                }
                for (let k: int = 0; k < n; k++) {
                    const vkp = v[k][p]
                    const vkq = v[k][q]
                    v[k][p] = c * vkp - s * vkq
                    v[k][q] = s * vkp + c * vkq
                }
            }
        }
    }
    const order: int[] = []
    for (let i: int = 0; i < n; i++) order.push(i)
    order.sort((x: int, y: int): int => a[x][x] < a[y][y] ? -1 : (a[x][x] > a[y][y] ? 1 : 0))
    const values: double[] = []
    for (let i: int = 0; i < n; i++) {
        values.push(a[order[i]][order[i]])
    }
    const vectors: double[][] = []
    for (let col: int = 0; col < n; col++) {
        const column: double[] = []
        for (let row: int = 0; row < n; row++) {
            column.push(v[row][order[col]])
        }
        vectors.push(column)
    }
    return new JacobiResult(values, vectors)
}

/**
 * Spectrum of the proximity graph over laid-out boxes. Nodes: visible boxes
 * (largest maxNodes by area when truncated). Edges: expanded bounds
 * (padded by ~a quarter of the mean box extent) intersect; isolated nodes
 * are stitched to their nearest centroid neighbor so λ₂ stays meaningful.
 */
export function graphSpectrum(boxes: MeasuredBox[], maxNodes: int = 64): GraphSpectrum {
    let nodes: MeasuredBox[] = []
    for (let i: int = 0; i < boxes.length; i++) {
        if (boxes[i].visible) {
            nodes.push(boxes[i])
        }
    }
    let truncated = false
    if (nodes.length > maxNodes) {
        truncated = true
        const sorted = nodes.slice()
        sorted.sort((x: MeasuredBox, y: MeasuredBox): int => y.area() > x.area() ? 1 : (y.area() < x.area() ? -1 : 0))
        nodes = []
        for (let i: int = 0; i < maxNodes; i++) {
            nodes.push(sorted[i])
        }
    }
    const n = nodes.length
    if (n < 2) {
        return new GraphSpectrum([0.0], [0.0], 0.0, 0.0, n, truncated)
    }

    let meanExtent: double = 0.0
    for (let i: int = 0; i < n; i++) {
        meanExtent += (nodes[i].width + nodes[i].height) / 2.0
    }
    meanExtent /= n.toDouble()
    const pad = Math.max(meanExtent * 0.25, 4.0)

    const adjacency: boolean[][] = []
    for (let i: int = 0; i < n; i++) {
        const row: boolean[] = []
        for (let j: int = 0; j < n; j++) {
            row.push(false)
        }
        adjacency.push(row)
    }
    for (let i: int = 0; i < n; i++) {
        for (let j: int = i + 1; j < n; j++) {
            const a = nodes[i]
            const b = nodes[j]
            const overlap = a.x - pad < b.x + b.width + pad &&
                b.x - pad < a.x + a.width + pad &&
                a.y - pad < b.y + b.height + pad &&
                b.y - pad < a.y + a.height + pad
            if (overlap) {
                adjacency[i][j] = true
                adjacency[j][i] = true
            }
        }
    }
    // Stitch isolated nodes to their nearest centroid neighbor.
    for (let i: int = 0; i < n; i++) {
        let degree: int = 0
        for (let j: int = 0; j < n; j++) {
            if (adjacency[i][j]) degree++
        }
        if (degree > 0) continue
        let bestJ: int = -1
        let bestDistance: double = 0.0
        for (let j: int = 0; j < n; j++) {
            if (j === i) continue
            const dx = nodes[i].centerX() - nodes[j].centerX()
            const dy = nodes[i].centerY() - nodes[j].centerY()
            const distance = dx * dx + dy * dy
            if (bestJ < 0 || distance < bestDistance) {
                bestJ = j
                bestDistance = distance
            }
        }
        if (bestJ >= 0) {
            adjacency[i][bestJ] = true
            adjacency[bestJ][i] = true
        }
    }

    const laplacian: double[][] = []
    for (let i: int = 0; i < n; i++) {
        const row: double[] = []
        let degree: int = 0
        for (let j: int = 0; j < n; j++) {
            if (adjacency[i][j]) degree++
        }
        for (let j: int = 0; j < n; j++) {
            if (i === j) {
                row.push(degree.toDouble())
            } else if (adjacency[i][j]) {
                row.push(-1.0)
            } else {
                row.push(0.0)
            }
        }
        laplacian.push(row)
    }

    const result = jacobiEigenvalues(laplacian)
    const fiedler = n >= 2 ? result.vectors[1] : [0.0]
    const lambda2 = n >= 2 ? result.values[1] : 0.0

    // Spectrum growth fit: log(lambda_k) vs log(k) over nonzero interior values.
    let exponent: double = 0.0
    let count: int = 0
    let sumX: double = 0.0
    let sumY: double = 0.0
    for (let i: int = 1; i < n; i++) {
        if (result.values[i] <= 1e-9) continue
        sumX += Math.log10((i + 1).toDouble())
        sumY += Math.log10(result.values[i])
        count++
    }
    if (count >= 2) {
        const meanX = sumX / count.toDouble()
        const meanY = sumY / count.toDouble()
        let num: double = 0.0
        let den: double = 0.0
        for (let i: int = 1; i < n; i++) {
            if (result.values[i] <= 1e-9) continue
            const dx = Math.log10((i + 1).toDouble()) - meanX
            num += dx * (Math.log10(result.values[i]) - meanY)
            den += dx * dx
        }
        if (den > 0.0) {
            exponent = num / den
        }
    }

    return new GraphSpectrum(result.values, fiedler, lambda2, exponent, n, truncated)
}
