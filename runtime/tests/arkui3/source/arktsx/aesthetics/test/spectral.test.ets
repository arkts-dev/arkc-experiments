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

import { Assert, suite, test } from "@koalaui/harness"
import { DirectBuffer } from "arktsx.io"
import { FrameOps } from "arktsx.cv"
import {
    MeasuredBox,
    PixelFrame,
    fft2d,
    graphSpectrum,
    jacobiEigenvalues,
    spectralProfile,
    waveletProfile
} from "arktsx.aesthetics"

const FFT: int = 128

class Lcg {
    private state: double
    constructor(seed: double) {
        this.state = seed
    }
    next(): double {
        this.state = (this.state * 16807.0) % 2147483647.0
        return this.state / 2147483647.0
    }
}

function grayFrame(size: int, sample: (x: int, y: int) => double): PixelFrame {
    const buffer = new DirectBuffer(size * size * 4)
    for (let y: int = 0; y < size; y++) {
        for (let x: int = 0; x < size; x++) {
            let value = sample(x, y)
            if (value < 0.0) value = 0.0
            if (value > 255.0) value = 255.0
            const g = value.toInt().toByte()
            const i = (y * size + x) * 4
            buffer.writeInt8(i, g)
            buffer.writeInt8(i + 1, g)
            buffer.writeInt8(i + 2, g)
            buffer.writeInt8(i + 3, 255)
        }
    }
    return new PixelFrame(buffer, size, size)
}

function powerLawFrame(target: double, seed: double): PixelFrame {
    const random = new Lcg(seed)
    const re: double[] = []
    const im: double[] = []
    for (let i: int = 0; i < FFT * FFT; i++) {
        re.push(0.0)
        im.push(0.0)
    }
    for (let y: int = 0; y < FFT; y++) {
        const fy = y < FFT / 2 ? y.toDouble() : (y - FFT).toDouble()
        for (let x: int = 0; x < FFT; x++) {
            const fx = x < FFT / 2 ? x.toDouble() : (x - FFT).toDouble()
            const radius = Math.sqrt(fx * fx + fy * fy)
            if (radius < 1.0) continue
            const amplitude = Math.pow(radius, -target / 2.0)
            const phase = 2.0 * Math.PI * random.next()
            const i = y * FFT + x
            re[i] = amplitude * Math.cos(phase)
            im[i] = amplitude * Math.sin(phase)
        }
    }
    fft2d(re, im, FFT, true)
    let maxAbs: double = 0.0
    for (let i: int = 0; i < re.length; i++) {
        const v = Math.abs(re[i])
        if (v > maxAbs) maxAbs = v
    }
    const scale = maxAbs > 0.0 ? 117.0 / maxAbs : 0.0
    let index: int = 0
    return grayFrame(FFT, (_x: int, _y: int): double => {
        const value = 128.0 + re[index] * scale
        index++
        return value
    })
}

function cardFrame(jitter: boolean): PixelFrame {
    const width: int = 240
    const height: int = 400
    const buffer = new DirectBuffer(width * height * 4)
    for (let i: int = 0; i < width * height; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    const setPixel = (x: int, y: int, r: int, g: int, b: int): void => {
        if (x < 0 || x >= width || y < 0 || y >= height) return
        const i = (y * width + x) * 4
        buffer.writeInt8(i, r.toByte())
        buffer.writeInt8(i + 1, g.toByte())
        buffer.writeInt8(i + 2, b.toByte())
    }
    const card = (x: int, y: int, w: int, h: int): void => {
        for (let j: int = y; j < y + h; j++) {
            for (let i: int = x; i < x + w; i++) {
                setPixel(i, j, 208, 208, 218)
            }
        }
    }
    if (jitter) {
        card(14, 38, 56, 120)
        card(89, 45, 56, 118)
        card(157, 33, 58, 122)
        card(21, 203, 190, 96)
    } else {
        for (let c: int = 0; c < 3; c++) {
            card(16 + c * 70, 40, 56, 120)
        }
        card(16, 200, 196, 100)
    }
    return new PixelFrame(buffer, width, height)
}

export function main(): void {
    suite("FFT and radial PSD") {
        test("FFT round-trips to the original raster") {
            const size: int = 8
            const random = new Lcg(42.0)
            const re: double[] = []
            const im: double[] = []
            let original: double[] = []
            for (let i: int = 0; i < size * size; i++) {
                const value = random.next() * 100.0 - 50.0
                re.push(value)
                im.push(0.0)
                original.push(value)
            }
            fft2d(re, im, size, false)
            fft2d(re, im, size, true)
            let maxError: double = 0.0
            for (let i: int = 0; i < re.length; i++) {
                const error = Math.abs(re[i] - original[i])
                if (error > maxError) maxError = error
            }
            Assert.isTrue(maxError < 1e-9)
        }
        test("known spectra are recovered: white ~0, power laws within tolerance") {
            const random = new Lcg(7.0)
            const white = grayFrame(FFT, (_x: int, _y: int): double => {
                return random.next() * 255.0
            })
            const whiteAlpha = spectralProfile(white, FFT).alpha
            Assert.isTrue(Math.abs(whiteAlpha) < 0.35)
            const alphaHalf = spectralProfile(powerLawFrame(0.5, 777.0), FFT).alpha
            Assert.isTrue(Math.abs(alphaHalf - 0.5) < 0.15)
            const alphaOne = spectralProfile(powerLawFrame(1.0, 888.0), FFT).alpha
            Assert.isTrue(Math.abs(alphaOne - 1.0) < 0.15)
            const alphaTwo = spectralProfile(powerLawFrame(2.0, 999.0), FFT).alpha
            Assert.isTrue(Math.abs(alphaTwo - 2.0) < 0.15)
        }
    }
    suite("Haar wavelet pyramid") {
        test("detail energy obeys the Parseval bound against raster variance") {
            const frame = powerLawFrame(1.0, 1234.0)
            const wavelet = waveletProfile(frame, FFT)
            const variance = estimateGrayVariance(frame, FFT)
            // Orthonormal lift: variance == all detail energies + coarsest
            // LL², so detail <= variance exactly, and most of a 1/f frame's
            // variance is detail (LL is small).
            Assert.isTrue(wavelet.totalDetailEnergy <= variance + 1e-6)
            Assert.isTrue(wavelet.totalDetailEnergy > variance * 0.4)
        }
        test("constant frame has no detail energy") {
            const frame = grayFrame(FFT, (_x: int, _y: int): double => {
                return 137.0
            })
            const wavelet = waveletProfile(frame, FFT)
            Assert.isTrue(wavelet.totalDetailEnergy < 1e-6)
            Assert.isTrue(wavelet.levels[0].concentration === 0.0)
        }
        test("clean beats cluttered on mean concentration and Dirichlet energy") {
            // The on-record prediction: periodic edges concentrate their
            // detail coefficients; jitter smears them at equal content.
            const clean = waveletProfile(cardFrame(false), FFT)
            const cluttered = waveletProfile(cardFrame(true), FFT)
            let cleanMean: double = 0.0
            let clutteredMean: double = 0.0
            for (let l: int = 0; l < clean.levels.length; l++) {
                cleanMean += clean.levels[l].concentration
                clutteredMean += cluttered.levels[l].concentration
            }
            cleanMean /= clean.levels.length.toDouble()
            clutteredMean /= cluttered.levels.length.toDouble()
            Assert.isTrue(cleanMean > clutteredMean)
            Assert.isTrue(cluttered.dirichletEnergy > clean.dirichletEnergy)
            // The global PSD cannot see this pair (documented fridge datum).
            const cleanAlpha = spectralProfile(cardFrame(false), FFT).alpha
            const clutteredAlpha = spectralProfile(cardFrame(true), FFT).alpha
            Assert.isTrue(Math.abs(cleanAlpha - clutteredAlpha) < 0.2)
        }
    }
    suite("Graph Laplacian spectrum") {
        test("Jacobi recovers a known diagonal matrix") {
            const matrix: double[][] = [
                [1.0, 0.0],
                [0.0, 3.0]
            ]
            const result = jacobiEigenvalues(matrix)
            Assert.equal(result.values[0], 1.0)
            Assert.equal(result.values[1], 3.0)
        }
        test("chain layout matches the path-graph closed form for lambda_2") {
            const boxes: MeasuredBox[] = []
            for (let i: int = 0; i < 10; i++) {
                boxes.push(newMeasuredBox(`n${i}`, (20 + i * 62).toDouble(), 60.0, 60, 40))
            }
            const spectrum = graphSpectrum(boxes)
            const expected = 2.0 * (1.0 - Math.cos(Math.PI / 10.0))
            Assert.isTrue(Math.abs(spectrum.algebraicConnectivity - expected) < 1e-3)
            Assert.isTrue(Math.abs(spectrum.spectrumExponent - 2.0) < 0.4)
        }
        test("two separated clusters read as disconnected (lambda_2 ~ 0)") {
            const boxes: MeasuredBox[] = []
            for (let g: int = 0; g < 2; g++) {
                for (let i: int = 0; i < 4; i++) {
                    const x = 20 + g * 260 + (i % 2) * 70
                    const y = 20 + (i / 2).toInt() * 70
                    boxes.push(newMeasuredBox(`c${g}-${i}`, x.toDouble(), y.toDouble(), 60, 60))
                }
            }
            const spectrum = graphSpectrum(boxes)
            Assert.isTrue(Math.abs(spectrum.algebraicConnectivity) < 1e-6)
        }
    }
}

function newMeasuredBox(id: string, x: double, y: double, w: double, h: double): MeasuredBox {
    return new MeasuredBox(id, "Component", `root/${id}`, "root", x, y, w, h, true, false, "", "", "#111111", "#FFFFFF", 0.0)
}

/** Variance of the same 128x128 gray raster the pyramid runs on. */
function estimateGrayVariance(frame: PixelFrame, size: int): double {
    const resized = new DirectBuffer(size * size * 4)
    const gray = new DirectBuffer(size * size)
    let variance: double = 0.0
    try {
        FrameOps.resizeRgba(frame.rgba, frame.width, frame.height, resized, size, size)
        FrameOps.grayscale(resized, size, size, gray)
        const grayBytes = new Uint8Array(gray.asArrayBuffer())
        let mean: double = 0.0
        for (let i: int = 0; i < size * size; i++) {
            mean += grayBytes[i].toDouble()
        }
        mean /= (size * size).toDouble()
        for (let i: int = 0; i < size * size; i++) {
            const d = grayBytes[i].toDouble() - mean
            variance += d * d
        }
    } finally {
        resized.close()
        gray.close()
    }
    return variance
}
