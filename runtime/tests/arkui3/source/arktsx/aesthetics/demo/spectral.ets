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
 * Spectral playground — the math and the pictures, deliberately outside the
 * cascade: frames with KNOWN spectra (white noise, synthesized power laws,
 * gradients, our clean/cluttered UI pair) through the radial-PSD pipeline,
 * and box layouts with known graph structure (clusters, grid, chain,
 * scatter) through the Laplacian eigensolver. Renders log-log PSD curves
 * with their fits, eigenvalue decay, and Fiedler-vector scatter to
 * build/spectral-psd.png and build/spectral-graph.png, plus a console table.
 *
 *   cd arktsx/aesthetics && npm run compile:demo
 *   ../node_modules/.bin/arkts run demo/spectral.ets --no-build
 */

import { DirectBuffer, ensureDirSync, readFileBinarySync, readFileSync, writeBinarySync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import {
    ColorAlphaType,
    ColorType,
    Data,
    EncodedImageFormat,
    FontCollection,
    FontMgr,
    Image,
    ImageInfo,
    Paint,
    PaintMode,
    ParagraphBuilder,
    ParagraphStyle,
    Platform,
    Rect,
    SamplingMode,
    Surface,
    TextStyle,
    CanvasBase,
    FontCollection
} from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import { CaseFiles, collectCases } from "./convergence"
import {
    BadEnergyRegion,
    mushVersusCrispRaster,
    MeasuredBox,
    PixelFrame,
    WaveletProfile,
    badEnergyMap,
    cleanCardBoxes,
    cleanCardRaster,
    clutteredCardRaster,
    dumpToBoxes,
    misregisteredCardRaster,
    singleCardBoxes,
    blankRaster,
    PyramidDecomposition,
    decompose,
    frameToGrayDoubles,
    fft2d,
    graphSpectrum,
    pixelFrameFromPng,
    renderBadEnergyOverlayPng,
    spectralProfile,
    waveletProfile
} from "arktsx.aesthetics"

const FFT: int = 128
const COLOR_TEXT: int = 0xFF202020.toInt()
const COLOR_AXIS: int = 0xFF888888.toInt()
const COLOR_CURVE: int = 0xFF1F77B4.toInt()
const COLOR_FIT: int = 0xFFD62728.toInt()
const COLOR_DOT: int = 0xFF2CA02C.toInt()

/** In-place insertion sort (matches the lib's private helper). */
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

/** One shared font collection (diagram's FontRegistry pattern). */
let sharedFonts: FontCollection | undefined = undefined
function demoFonts(): FontCollection {
    if (sharedFonts === undefined) {
        const collection = FontCollection.make()
        collection.setDefaultFontManager(FontMgr.defaultMgr(), "sans-serif")
        sharedFonts = collection
    }
    return sharedFonts!
}

/** Deterministic Lehmer LCG — reproducible frames across runs. */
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

/** A named frame plus its computed profile — one demo row. */
class FrameCase {
    readonly name: string
    readonly frame: PixelFrame
    constructor(name: string, frame: PixelFrame) {
        this.name = name
        this.frame = frame
    }
}

/** Gray frame from a per-pixel generator (values clamped to 0..255). */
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

/** Frame whose radial PSD ~ frequency^(−target): random phases, 1/f^(t/2) amplitudes. */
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
    return rasterFromReal(re)
}

/** Real-valued array → gray frame (values rescaled into 10..245). */
function rasterFromReal(values: double[]): PixelFrame {
    let maxAbs: double = 0.0
    for (let i: int = 0; i < values.length; i++) {
        const v = Math.abs(values[i])
        if (v > maxAbs) maxAbs = v
    }
    const scale = maxAbs > 0.0 ? 117.0 / maxAbs : 0.0
    let index: int = 0
    return grayFrame(FFT, (_x: int, _y: int): double => {
        const value = 128.0 + values[index] * scale
        index++
        return value
    })
}

/** White-noise frame — flat spectrum, α ≈ 0. */
function whiteNoiseFrame(seed: double): PixelFrame {
    const random = new Lcg(seed)
    return grayFrame(FFT, (_x: int, _y: int): double => {
        return random.next() * 255.0
    })
}

/** Smooth diagonal gradient — steep spectrum. */
function gradientFrame(): PixelFrame {
    return grayFrame(FFT, (x: int, y: int): double => {
        return (x.toDouble() + y.toDouble()) / (2.0 * FFT.toDouble()) * 255.0
    })
}

const UI_W: int = 240
const UI_H: int = 400

function uiFrame(paint: (setPixel: (x: int, y: int, r: int, g: int, b: int) => void) => void): PixelFrame {
    const buffer = new DirectBuffer(UI_W * UI_H * 4)
    for (let i: int = 0; i < UI_W * UI_H; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    const setPixel = (x: int, y: int, r: int, g: int, b: int): void => {
        if (x < 0 || x >= UI_W || y < 0 || y >= UI_H) return
        const i = (y * UI_W + x) * 4
        buffer.writeInt8(i, r.toByte())
        buffer.writeInt8(i + 1, g.toByte())
        buffer.writeInt8(i + 2, b.toByte())
    }
    paint(setPixel)
    return new PixelFrame(buffer, UI_W, UI_H)
}

function card(setPixel: (x: int, y: int, r: int, g: int, b: int) => void, x: int, y: int, w: int, h: int): void {
    for (let j: int = y; j < y + h; j++) {
        for (let i: int = x; i < x + w; i++) {
            setPixel(i, j, 208, 208, 218)
        }
    }
}

function cleanUiFrame(): PixelFrame {
    return uiFrame((setPixel) => {
        for (let c: int = 0; c < 3; c++) {
            card(setPixel, 16 + c * 70, 40, 56, 120)
        }
        card(setPixel, 16, 200, 196, 100)
    })
}

function clutteredUiFrame(): PixelFrame {
    return uiFrame((setPixel) => {
        card(setPixel, 14, 38, 56, 120)
        card(setPixel, 89, 45, 56, 118)
        card(setPixel, 157, 33, 58, 122)
        card(setPixel, 21, 203, 190, 96)
    })
}

// ---------------------------------------------------------------------------
// Plot helpers (Surface + Paint + paragraph text)
// ---------------------------------------------------------------------------

function makePaint(color: int, mode: PaintMode, strokeWidth: float): Paint {
    const paint = Paint.make()
    paint.setColor(color)
    paint.setMode(mode)
    paint.setStrokeWidth(strokeWidth)
    return paint
}

function drawLabel(
    canvas: CanvasBase,
    fonts: FontCollection,
    text: string,
    x: float,
    y: float,
    size: float,
    color: int
): void {
    const style = TextStyle.make()
    style.setFontSize(size)
    style.setFontFamilies(Platform.defaultFontFamilies)
    style.setColor(color)
    const builder = ParagraphBuilder.make(ParagraphStyle.make(), fonts)
    const paragraph = builder.pushStyle(style).addText(text).popStyle().build()
    builder.close()
    paragraph.layout(4000f)
    paragraph.paint(canvas, x, y)
}

/** Map (px, py) data coordinates to canvas coordinates inside a plot rect. */
class PlotScale {
    readonly left: float
    readonly top: float
    readonly right: float
    readonly bottom: float
    readonly x0: double
    readonly x1: double
    readonly y0: double
    readonly y1: double

    constructor(left: float, top: float, right: float, bottom: float, x0: double, x1: double, y0: double, y1: double) {
        this.left = left
        this.top = top
        this.right = right
        this.bottom = bottom
        this.x0 = x0
        this.x1 = x1
        this.y0 = y0
        this.y1 = y1
    }

    x(value: double): float {
        const t = (value - this.x0) / (this.x1 - this.x0)
        return (this.left + t * (this.right - this.left)).toFloat()
    }

    y(value: double): float {
        const t = (value - this.y0) / (this.y1 - this.y0)
        return (this.bottom - t * (this.bottom - this.top)).toFloat()
    }
}

function drawAxes(canvas: CanvasBase, scale: PlotScale, font: FontCollection, xLabel: string, yLabel: string): void {
    const paint = makePaint(COLOR_AXIS, PaintMode.STROKE, 1f)
    canvas.drawLine(scale.left, scale.top, scale.left, scale.bottom, paint)
    canvas.drawLine(scale.left, scale.bottom, scale.right, scale.bottom, paint)
    drawLabel(canvas, font, xLabel, scale.right - 40f, scale.bottom + 4f, 11f, COLOR_AXIS)
    drawLabel(canvas, font, yLabel, scale.left + 2f, scale.top - 14f, 11f, COLOR_AXIS)
}

function drawThumbnail(canvas: CanvasBase, frame: PixelFrame, left: float, top: float, size: float): void {
    const info = ImageInfoExtMake(frame.width, frame.height)
    const image = Image.makeRaster(info, frame.rgba.asArrayBuffer(), frame.width * 4)
    const dst = Rect.create(left, top, left + size, top + size)
    canvas.drawImageRect(image, Rect.create(0f, 0f, frame.width.toFloat(), frame.height.toFloat()), dst, SamplingMode.empty(), undefined, false)
    image.close()
}

function ImageInfoExtMake(w: int, h: int): ImageInfo {
    return ImageInfoExt.make(w, h, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
}

// ---------------------------------------------------------------------------
// PSD figure
// ---------------------------------------------------------------------------

function renderPsdFigure(cases: FrameCase[], fonts: FontCollection): void {
    const rowHeight: float = 170f
    const width: float = 1000f
    const height = (rowHeight * cases.length.toFloat() + 30f).toFloat()
    const surface = Surface.makeRasterN32Premul(width.toInt(), height.toInt())
    try {
        const canvas = surface.getCanvas()
        canvas.drawRect(0f, 0f, width, height, fillPaint(0xFFFFFFFF.toInt()))
        drawLabel(canvas, fonts, "Radial PSD — log power vs log frequency (fit in red)", 16f, 10f, 15f, COLOR_TEXT)
        let rowTop: float = 34f
        for (let c: int = 0; c < cases.length; c++) {
            const testCase = cases[c]
            const profile = spectralProfile(testCase.frame, FFT)
            drawThumbnail(canvas, testCase.frame, 16f, rowTop, 128f)
            const left: float = 160f
            const scale = new PlotScale(left, rowTop + 6f, width - 20f, rowTop + 150f, 0.0, Math.log10(profile.frequencies[profile.frequencies.length - 1]), -2.0, 6.0)
            drawAxes(canvas, scale, fonts, "log f", "log P")
            const curvePaint = makePaint(COLOR_CURVE, PaintMode.STROKE, 1.5f)
            for (let i: int = 0; i < profile.frequencies.length; i++) {
                const fx = scale.x(Math.log10(profile.frequencies[i]))
                const fy = scale.y(Math.max(-2.0, Math.min(6.0, profile.logPower[i])))
                if (i > 0) {
                    const px = scale.x(Math.log10(profile.frequencies[i - 1]))
                    const py = scale.y(Math.max(-2.0, Math.min(6.0, profile.logPower[i - 1])))
                    canvas.drawLine(px, py, fx, fy, curvePaint)
                }
            }
            const fitPaint = makePaint(COLOR_FIT, PaintMode.STROKE, 1.5f)
            const fitX0 = Math.log10(2.0)
            const fitX1 = Math.log10((FFT / 4).toDouble())
            canvas.drawLine(
                scale.x(fitX0), scale.y(profile.fitIntercept - profile.alpha * fitX0),
                scale.x(fitX1), scale.y(profile.fitIntercept - profile.alpha * fitX1),
                fitPaint)
            drawLabel(canvas, fonts,
                `${testCase.name}   alpha=${profile.alpha.toFixed(2)}   bands lo ${(profile.lowBandFraction * 100).toFixed(0)}% / mid ${(profile.midBandFraction * 100).toFixed(0)}% / hi ${(profile.highBandFraction * 100).toFixed(0)}%`,
                left + 6f, rowTop - 4f, 12f, COLOR_TEXT)
            rowTop += rowHeight
        }
        savePng(surface, "build/spectral-psd.png")
    } finally {
        surface.close()
    }
}

// ---------------------------------------------------------------------------
// Graph figure
// ---------------------------------------------------------------------------

class LayoutCase {
    readonly name: string
    readonly boxes: MeasuredBox[]
    constructor(name: string, boxes: MeasuredBox[]) {
        this.name = name
        this.boxes = boxes
    }
}

function box(id: string, x: double, y: double, w: double, h: double): MeasuredBox {
    return new MeasuredBox(id, "Component", `root/${id}`, "root", x, y, w, h, true, false, "", "", "#111111", "#FFFFFF", 0.0)
}

function clusterLayout(): MeasuredBox[] {
    const boxes: MeasuredBox[] = []
    for (let g: int = 0; g < 2; g++) {
        for (let i: int = 0; i < 4; i++) {
            const x = 20 + g * 260 + (i % 2) * 70
            const y = 20 + (i / 2).toInt() * 70
            boxes.push(box(`c${g}-${i}`, x.toDouble(), y.toDouble(), 60, 60))
        }
    }
    return boxes
}

function gridLayout(): MeasuredBox[] {
    const boxes: MeasuredBox[] = []
    for (let r: int = 0; r < 4; r++) {
        for (let c: int = 0; c < 4; c++) {
            boxes.push(box(`g${r}-${c}`, (20 + c * 65).toDouble(), (20 + r * 65).toDouble(), 60, 60))
        }
    }
    return boxes
}

function chainLayout(): MeasuredBox[] {
    const boxes: MeasuredBox[] = []
    for (let i: int = 0; i < 10; i++) {
        boxes.push(box(`n${i}`, (20 + i * 62).toDouble(), 60.0, 60, 40))
    }
    return boxes
}

function scatterLayout(seed: double): MeasuredBox[] {
    const random = new Lcg(seed)
    const boxes: MeasuredBox[] = []
    for (let i: int = 0; i < 10; i++) {
        const x = 20 + random.next() * 500.0
        const y = 20 + random.next() * 300.0
        boxes.push(box(`s${i}`, x, y, 50, 36))
    }
    return boxes
}

/** Scale-energy bars + per-level concentration dots, one row per frame. */
function renderWaveletFigure(cases: FrameCase[], fonts: FontCollection): void {
    const rowHeight: float = 170f
    const width: float = 1000f
    const height = (rowHeight * cases.length.toFloat() + 30f).toFloat()
    const surface = Surface.makeRasterN32Premul(width.toInt(), height.toInt())
    try {
        const canvas = surface.getCanvas()
        canvas.drawRect(0f, 0f, width, height, fillPaint(0xFFFFFFFF.toInt()))
        drawLabel(canvas, fonts, "Haar pyramid — detail energy per scale (left), coefficient concentration per level (right)", 16f, 10f, 15f, COLOR_TEXT)
        let rowTop: float = 34f
        for (let c: int = 0; c < cases.length; c++) {
            const wavelet = waveletProfile(cases[c].frame, FFT)
            drawThumbnail(canvas, cases[c].frame, 16f, rowTop, 128f)

            // Left panel: energy fraction bars per level (fine -> coarse).
            const barLeft: float = 160f
            const barScale = new PlotScale(barLeft, rowTop + 6f, 540f, rowTop + 150f, 0.0, wavelet.levels.length.toDouble() + 1.0, 0.0, 1.0)
            drawAxes(canvas, barScale, fonts, "level", "E frac")
            const barPaint = makePaint(COLOR_CURVE, PaintMode.FILL, 1f)
            for (let l: int = 0; l < wavelet.levels.length; l++) {
                const level = wavelet.levels[l]
                const x0 = barScale.x(l.toDouble() + 0.7)
                const x1 = barScale.x(l.toDouble() + 1.3)
                const yTop = barScale.y(level.energyFraction)
                canvas.drawRect(x0, yTop, x1, barScale.bottom, barPaint)
            }

            // Right panel: concentration dots connected per level.
            const concScale = new PlotScale(580f, rowTop + 6f, width - 20f, rowTop + 150f, 0.0, wavelet.levels.length.toDouble() + 1.0, 0.0, 1.0)
            drawAxes(canvas, concScale, fonts, "level", "conc")
            const linePaint = makePaint(COLOR_FIT, PaintMode.STROKE, 1.5f)
            const dotPaint = makePaint(COLOR_DOT, PaintMode.FILL, 1f)
            for (let l: int = 0; l < wavelet.levels.length; l++) {
                const level = wavelet.levels[l]
                const px = concScale.x(l.toDouble() + 1.0)
                const py = concScale.y(level.concentration)
                if (l > 0) {
                    const prev = wavelet.levels[l - 1]
                    canvas.drawLine(concScale.x(l.toDouble()), concScale.y(prev.concentration), px, py, linePaint)
                }
                canvas.drawCircle(px, py, 3f, dotPaint)
            }
            drawLabel(canvas, fonts, cases[c].name, barLeft + 6f, rowTop - 4f, 12f, COLOR_TEXT)
            rowTop += rowHeight
        }
        savePng(surface, "build/spectral-wavelet.png")
    } finally {
        surface.close()
    }
}

function renderGraphFigure(layouts: LayoutCase[], fonts: FontCollection): void {
    const rowHeight: float = 190f
    const width: float = 1000f
    const height = (rowHeight * layouts.length.toFloat() + 30f).toFloat()
    const surface = Surface.makeRasterN32Premul(width.toInt(), height.toInt())
    try {
        const canvas = surface.getCanvas()
        canvas.drawRect(0f, 0f, width, height, fillPaint(0xFFFFFFFF.toInt()))
        drawLabel(canvas, fonts, "Layout graph spectrum — eigenvalue decay (left) and Fiedler vector vs x (right)", 16f, 10f, 15f, COLOR_TEXT)
        let rowTop: float = 34f
        for (let c: int = 0; c < layouts.length; c++) {
            const layout = layouts[c]
            const spectrum = graphSpectrum(layout.boxes)
            drawLabel(canvas, fonts,
                `${layout.name}   n=${spectrum.nodeCount}   lambda2=${spectrum.algebraicConnectivity.toFixed(3)}   gamma=${spectrum.spectrumExponent.toFixed(2)}`,
                16f, rowTop - 4f, 12f, COLOR_TEXT)

            // Eigenvalue decay: log lambda_k vs log k over nonzero values.
            const eigenScale = new PlotScale(20f, rowTop + 10f, 470f, rowTop + 160f, 0.0, Math.log10(spectrum.nodeCount.toDouble()), -2.0, Math.max(1.0, Math.log10(Math.max(1e-6, spectrum.eigenvalues[spectrum.eigenvalues.length - 1])) + 0.5))
            drawAxes(canvas, eigenScale, fonts, "log k", "log lambda")
            const eigenPaint = makePaint(COLOR_CURVE, PaintMode.STROKE, 1.5f)
            let started = false
            let previousX: float = 0f
            let previousY: float = 0f
            for (let k: int = 1; k < spectrum.eigenvalues.length; k++) {
                const value = spectrum.eigenvalues[k]
                if (value <= 1e-9) continue
                const fx = eigenScale.x(Math.log10(k.toDouble()))
                const fy = eigenScale.y(Math.max(-2.0, Math.log10(value)))
                if (started) {
                    canvas.drawLine(previousX, previousY, fx, fy, eigenPaint)
                }
                previousX = fx
                previousY = fy
                started = true
            }

            // Fiedler vector vs node x — the spectral embedding of the layout.
            const fiedlerScale = new PlotScale(520f, rowTop + 10f, width - 20f, rowTop + 160f, 0.0, 600.0, -1.2, 1.2)
            drawAxes(canvas, fiedlerScale, fonts, "box x", "psi2")
            let maxAbs: double = 1e-9
            for (let i: int = 0; i < spectrum.fiedlerVector.length; i++) {
                const v = Math.abs(spectrum.fiedlerVector[i])
                if (v > maxAbs) maxAbs = v
            }
            const dotPaint = makePaint(COLOR_DOT, PaintMode.FILL, 1f)
            for (let i: int = 0; i < spectrum.fiedlerVector.length; i++) {
                const px = fiedlerScale.x(layout.boxes[i].centerX())
                const py = fiedlerScale.y(spectrum.fiedlerVector[i] / maxAbs)
                canvas.drawCircle(px, py, 3f, dotPaint)
            }
            rowTop += rowHeight
        }
        savePng(surface, "build/spectral-graph.png")
    } finally {
        surface.close()
    }
}

function fillPaint(color: int): Paint {
    const paint = Paint.make()
    paint.setColor(color)
    paint.setMode(PaintMode.FILL)
    return paint
}

function savePng(surface: Surface, path: string): void {
    const image = surface.makeImageSnapshot()
    try {
        const data = image.encodeToData(EncodedImageFormat.PNG, 100)
        saveDataPng(data, path)
    } finally {
        image.close()
    }
}

function saveDataPng(data: Data | undefined, path: string): void {
    if (data === undefined) return
    const buffer = new DirectBuffer(data.writableData(), data.size, data)
    writeBinarySync(path, buffer)
    console.log(`[spectral-demo] wrote ${path} (${data.size} bytes)`)
    buffer.close()
}

// ---------------------------------------------------------------------------
// Haar pyramid tableau: the decomposition itself, per scale
// ---------------------------------------------------------------------------

const TABLEAU: int = 256

/** Fire colormap: t=0 black, through red/orange to pale yellow. */
function fireColor(t: double): int {
    const r = Math.min(255.0, t * 510.0).toInt()
    const g = Math.min(255.0, Math.max(0.0, (t - 0.35) * 470.0)).toInt()
    const b = Math.min(255.0, Math.max(0.0, (t - 0.75) * 620.0)).toInt()
    return (0xFF000000 | (r << 16) | (g << 8) | b).toInt()
}

/** Draw one detail tile: |coefficient| per-tile-normalized, fire colormap. */
function drawTile(buffer: DirectBuffer, dim: int, coefs: double[], ox: int, oy: int): double {
    let max: double = 0.0
    for (let i: int = 0; i < coefs.length; i++) {
        const a = Math.abs(coefs[i])
        if (a > max) max = a
    }
    if (max <= 0.0) {
        for (let y: int = 0; y < dim; y++) {
            for (let x: int = 0; x < dim; x++) {
                setRgba(buffer, ox + x, oy + y, 18, 18, 24)
            }
        }
        return 0.0
    }
    for (let y: int = 0; y < dim; y++) {
        for (let x: int = 0; x < dim; x++) {
            const c = coefs[y * dim + x]
            const argb = fireColor(Math.abs(c) / max)
            const i = ((oy + y) * TABLEAU + (ox + x)) * 4
            buffer.writeInt8(i, ((argb >> 16) & 0xFF).toByte())
            buffer.writeInt8(i + 1, ((argb >> 8) & 0xFF).toByte())
            buffer.writeInt8(i + 2, (argb & 0xFF).toByte())
            buffer.writeInt8(i + 3, 255)
        }
    }
    return max
}

function setRgba(buffer: DirectBuffer, x: int, y: int, r: int, g: int, b: int): void {
    const i = (y * TABLEAU + x) * 4
    buffer.writeInt8(i, r.toByte())
    buffer.writeInt8(i + 1, g.toByte())
    buffer.writeInt8(i + 2, b.toByte())
    buffer.writeInt8(i + 3, 255)
}

/** Recursive tableau placement: LL top-left, H/V/D in the other quadrants,
 *  approximation recursed into the top-left quadrant. */
function placeTiles(buffer: DirectBuffer, dec: PyramidDecomposition, x: int, y: int, size: int, level: int): void {
    if (level >= dec.bands.length) {
        // LL: mean-subtracted gray, re-centered on 128
        for (let r: int = 0; r < size; r++) {
            for (let c: int = 0; c < size; c++) {
                let v = dec.ll[r * size + c] + 128.0
                if (v < 0.0) v = 0.0
                if (v > 255.0) v = 255.0
                setRgba(buffer, x + c, y + r, v.toInt(), v.toInt(), v.toInt())
            }
        }
        return
    }
    const band = dec.bands[level]
    const half = size / 2
    drawTile(buffer, half, band.h, x + half, y)
    drawTile(buffer, half, band.v, x, y + half)
    drawTile(buffer, half, band.d, x + half, y + half)
    placeTiles(buffer, dec, x, y, half, level + 1)
}

/** One tableau figure for one frame: the 256x256 pyramid + energy shares. */
function renderPyramidFigure(
    frame: PixelFrame,
    name: string,
    path: string,
    fonts: FontCollection
): void {
    const grayRaster = frameToGrayDoubles(frame, TABLEAU)
    const dec = decompose(grayRaster, TABLEAU)
    const buffer = new DirectBuffer(TABLEAU * TABLEAU * 4)
    placeTiles(buffer, dec, 0, 0, TABLEAU, 0)

    const width: float = 300f
    const height: float = 330f
    const surface = Surface.makeRasterN32Premul(width.toInt(), height.toInt())
    try {
        const canvas = surface.getCanvas()
        canvas.drawRect(0f, 0f, width, height, fillPaint(0xFFFFFFFF.toInt()))
        const info = ImageInfoExt.make(TABLEAU, TABLEAU, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
        const image = Image.makeRaster(info, buffer.asArrayBuffer(), TABLEAU * 4)
        canvas.drawImageRect(
            image,
            Rect.create(0f, 0f, TABLEAU.toFloat(), TABLEAU.toFloat()),
            Rect.create(20f, 40f, 276f, 296f),
            SamplingMode.empty(),
            undefined,
            false
        )
        image.close()
        drawLabel(canvas, fonts, name, 20f, 14f, 15f, COLOR_TEXT)
        // Energy share per level, finest first.
        let text = "E% "
        let total: double = 0.0
        const energies: double[] = []
        const bandsList = dec.bands
        for (let i: int = 0; i < bandsList.length; i++) {
            energies.push(0.0)
        }
        for (let i: int = 0; i < bandsList.length; i++) {
            const band = bandsList[i]
            let e: double = 0.0
            for (let j: int = 0; j < band.h.length; j++) {
                e += band.h[j] * band.h[j] + band.v[j] * band.v[j] + band.d[j] * band.d[j]
            }
            energies[i] = e
            total += e
        }
        for (let i: int = 0; i < energies.length; i++) {
            text += (i > 0 ? "/" : "") + (total > 0.0 ? (energies[i] * 100.0 / total).toFixed(0) : "0")
        }
        drawLabel(canvas, fonts, text, 20f, 300f, 12f, COLOR_AXIS)
        savePng(surface, path)
    } finally {
        surface.close()
        buffer.close()
    }
}

// ---------------------------------------------------------------------------
// Entry
// ---------------------------------------------------------------------------

export function main(): void {
    Libc.initCrashHandlers()
    ensureDirSync("build")
    const fonts = demoFonts()

    const frames: FrameCase[] = [
        new FrameCase("white noise (alpha ~ 0)", whiteNoiseFrame(12345.0)),
        new FrameCase("synthesized 1/f^0.5", powerLawFrame(0.5, 777.0)),
        new FrameCase("synthesized 1/f^1", powerLawFrame(1.0, 888.0)),
        new FrameCase("synthesized 1/f^2 (natural-ish)", powerLawFrame(2.0, 999.0)),
        new FrameCase("smooth gradient", gradientFrame()),
        new FrameCase("clean UI grid", cleanUiFrame()),
        new FrameCase("cluttered UI", clutteredUiFrame())
    ]

    console.log("[spectral-demo] radial PSD (fit over bins 2..N/4):")
    for (let i: int = 0; i < frames.length; i++) {
        const profile = spectralProfile(frames[i].frame, FFT)
        console.log(
            `  ${frames[i].name.padEnd(32, " ")} alpha=${profile.alpha.toFixed(2).padStart(5, " ")}  lo=${(profile.lowBandFraction * 100).toFixed(0)}%  mid=${(profile.midBandFraction * 100).toFixed(0)}%  hi=${(profile.highBandFraction * 100).toFixed(0)}%`)
    }
    renderPsdFigure(frames, fonts)

    console.log("[spectral-demo] Haar wavelet pyramid (energy fraction per level; concentration per level):")
    for (let i: int = 0; i < frames.length; i++) {
        const wavelet = waveletProfile(frames[i].frame, FFT)
        let fractionText = ""
        let concentrationText = ""
        for (let l: int = 0; l < wavelet.levels.length; l++) {
            const level = wavelet.levels[l]
            fractionText += (l > 0 ? "/" : "") + (level.energyFraction * 100).toFixed(0)
            concentrationText += (l > 0 ? "/" : "") + level.concentration.toFixed(3)
        }
        console.log(
            `  ${frames[i].name.padEnd(32, " ")} E%: ${fractionText.padEnd(24, " ")} conc: ${concentrationText}  D=${wavelet.dirichletEnergy.toFixed(0)}`)
    }
    renderWaveletFigure(frames, fonts)

    const layouts: LayoutCase[] = [
        new LayoutCase("two clusters", clusterLayout()),
        new LayoutCase("4x4 grid", gridLayout()),
        new LayoutCase("chain (path graph)", chainLayout()),
        new LayoutCase("scatter", scatterLayout(4242.0))
    ]
    console.log("[spectral-demo] layout graph spectra:")
    for (let i: int = 0; i < layouts.length; i++) {
        const spectrum = graphSpectrum(layouts[i].boxes)
        console.log(
            `  ${layouts[i].name.padEnd(20, " ")} n=${spectrum.nodeCount}  lambda2=${spectrum.algebraicConnectivity.toFixed(3)}  gamma=${spectrum.spectrumExponent.toFixed(2)}`)
    }
    renderGraphFigure(layouts, fonts)

    // Bad-energy hotspots: where the visual load sits, weighted by local
    // roughness (mush ~2x crisp at equal energy). The tree contributes only
    // the per-zone leak signature.
    console.log("[spectral-demo] bad-energy hotspots (busyness x roughness):")
    const cleanCard = cleanCardRaster()
    const clutteredCard = clutteredCardRaster()
    const adriftCard = misregisteredCardRaster()
    const cardTree = cleanCardBoxes()
    const singleTree = singleCardBoxes()
    const cleanMap = badEnergyMap(cleanCard, cardTree)
    const clutteredMap = badEnergyMap(clutteredCard, cardTree)
    const adriftMap = badEnergyMap(adriftCard, singleTree)
    const blankMap = badEnergyMap(blankRaster(128))
    console.log(`  blank frame        → zones=${blankMap.regions.length} p95=${blankMap.busynessP95.toFixed(0)}`)
    console.log(`  aligned cards      → zones=${cleanMap.regions.length} p95=${cleanMap.busynessP95.toFixed(0)}`)
    console.log(`  jittered cards     → zones=${clutteredMap.regions.length} p95=${clutteredMap.busynessP95.toFixed(0)}`)
    console.log(`  card adrift        → zones=${adriftMap.regions.length} p95=${adriftMap.busynessP95.toFixed(0)}`)
    const mushFrame = mushVersusCrispRaster()
    const mushMap = badEnergyMap(mushFrame)
    console.log(`  mush vs crisp     → zones=${mushMap.regions.length}`)
    for (let i: int = 0; i < mushMap.regions.length; i++) {
        const r = mushMap.regions[i]
        console.log(
            `    zone ${i}: [${r.minX.toFixed(0)},${r.minY.toFixed(0)} ${r.width.toFixed(0)}x${r.height.toFixed(0)}] verdict=${r.verdict} rough=${r.roughness.toFixed(2)} rhythm=${r.rhythm.toFixed(2)}`)
    }
    mushFrame.rgba.close()
    for (let i: int = 0; i < adriftMap.regions.length; i++) {
        const r = adriftMap.regions[i]
        console.log(
            `    adrift zone ${i}: [${r.minX.toFixed(0)},${r.minY.toFixed(0)} ${r.width.toFixed(0)}x${r.height.toFixed(0)}] verdict=${r.verdict} rough=${r.roughness.toFixed(2)} rhythm=${r.rhythm.toFixed(2)}`)
    }
    saveDataPng(renderBadEnergyOverlayPng(cleanCard, cleanMap), "build/bad-energy-clean.png")
    saveDataPng(renderBadEnergyOverlayPng(adriftCard, adriftMap), "build/bad-energy-adrift.png")
    cleanCard.rgba.close()
    clutteredCard.rgba.close()
    adriftCard.rgba.close()

    // The pyramid itself: tableaus for the fixtures and the corpus slides —
    // look at the coefficients before judging them.
    const pyClean = cleanCardRaster()
    const pyJittered = clutteredCardRaster()
    const pyAdrift = misregisteredCardRaster()
    const pyBlank = blankRaster(240)
    renderPyramidFigure(pyClean, "aligned cards", "build/pyramid-aligned.png", fonts)
    renderPyramidFigure(pyJittered, "jittered cards", "build/pyramid-jittered.png", fonts)
    renderPyramidFigure(pyAdrift, "card adrift", "build/pyramid-adrift.png", fonts)
    renderPyramidFigure(pyBlank, "blank", "build/pyramid-blank.png", fonts)
    pyClean.rgba.close()
    pyJittered.rgba.close()
    pyAdrift.rgba.close()
    pyBlank.rgba.close()

    // Real-content sanity: preso golden corpus (PNG + hierarchy JSON). The
    // question this answers: do zones land on structure problems, or do they
    // blanket text (a suppression failure — glyph energy reading as leak)?
    runGoldenCorpus(fonts)

    for (let i: int = 0; i < frames.length; i++) {
        frames[i].frame.rgba.close()
    }
    console.log("[spectral-demo] done")
}

/** Fraction of a zone's area covered by leaf boxes (content zones). */
function leafCoverage(region: BadEnergyRegion, leaves: double[][]): double {
    let covered: double = 0.0
    for (let i: int = 0; i < leaves.length; i++) {
        const ow = Math.min(region.maxX, leaves[i][0] + leaves[i][2]) - Math.max(region.minX, leaves[i][0])
        const oh = Math.min(region.maxY, leaves[i][1] + leaves[i][3]) - Math.max(region.minY, leaves[i][1])
        if (ow > 0.0 && oh > 0.0) covered += ow * oh
    }
    const area = (region.maxX - region.minX) * (region.maxY - region.minY)
    return area > 0.0 ? Math.min(1.0, covered / area) : 0.0
}

function runGoldenCorpus(fonts: FontCollection): void {
    const corpusDir = "../preso/test/golden"
    const cases = collectCases(corpusDir)
    if (cases.length === 0) {
        console.log("[spectral-demo] no golden corpus at ../preso/test/golden — skipping real-content pass")
        return
    }
    console.log(`[spectral-demo] bad-energy on golden corpus (${cases.length} cases):`)
    // Deck baseline: the median slide's p95 busyness. With it as the
    // normalizer, zones mean deviation from the deck's typical load.
    const caseP95: double[] = []
    for (let c: int = 0; c < cases.length; c++) {
        const png = readFileBinarySync(cases[c].pngPath)
        const frame = pixelFrameFromPng(png)
        png.close()
        if (frame === undefined) continue
        caseP95.push(badEnergyMap(frame).busynessP95)
        frame.rgba.close()
    }
    const sortedP95 = caseP95.slice()
    sortDoubles(sortedP95)
    const deckBaseline = sortedP95.length > 0 ? sortedP95[sortedP95.length / 2] : 0.0
    console.log(`  deck baseline p95 (median of ${caseP95.length} slides): ${deckBaseline.toFixed(0)}`)
    for (let c: int = 0; c < cases.length; c++) {
        const png = readFileBinarySync(cases[c].pngPath)
        const frame = pixelFrameFromPng(png)
        png.close()
        if (frame === undefined) {
            console.log(`  ${cases[c].id}: not a decodable PNG, skipped`)
            continue
        }
        const boxes = dumpToBoxes(readFileSync(cases[c].jsonPath))
        const map = badEnergyMap(frame, boxes, 0.45, deckBaseline)
        // Leaf rects (frame px) for the coverage stat.
        const parentPaths = new Map<string, boolean>()
        for (let b: int = 0; b < boxes.length; b++) {
            parentPaths.set(boxes[b].parentPath, true)
        }
        const leaves: double[][] = []
        for (let b: int = 0; b < boxes.length; b++) {
            const box = boxes[b]
            if (!box.visible || box.width <= 0.0 || box.height <= 0.0) continue
            if (parentPaths.has(box.path)) continue
            leaves.push([box.x, box.y, box.width, box.height])
        }
        let coveredSum: double = 0.0
        for (let i: int = 0; i < map.regions.length; i++) {
            coveredSum += leafCoverage(map.regions[i], leaves)
        }
        const meanCoverage = map.regions.length > 0 ? coveredSum / map.regions.length.toDouble() : 0.0
        let centerOfMass = ""
        if (map.regions.length > 0) {
            let cx: double = 0.0
            let cy: double = 0.0
            let wsum: double = 0.0
            for (let i: int = 0; i < map.regions.length; i++) {
                const r = map.regions[i]
                const w = r.cells.toDouble()
                cx += ((r.minX + r.maxX) / 2.0) * w
                cy += ((r.minY + r.maxY) / 2.0) * w
                wsum += w
            }
            centerOfMass = ` centerOfMass=(${(cx / wsum).toFixed(0)},${(cy / wsum).toFixed(0)}) of ${frame.width}x${frame.height}`
        }
        let verdictTally = ""
        for (let i: int = 0; i < map.regions.length; i++) {
            if (i > 0) verdictTally += ","
            verdictTally += map.regions[i].verdict
        }
        console.log(`  ${cases[c].id}: zones=${map.regions.length} [${verdictTally}] leafCoverage=${(meanCoverage * 100).toFixed(0)}%${centerOfMass}`)
        const worst = map.regions.length > 0 ? map.regions[0] : undefined
        if (worst !== undefined) {
            console.log(`    worst: [${worst.minX.toFixed(0)},${worst.minY.toFixed(0)} ${worst.width.toFixed(0)}x${worst.height.toFixed(0)}] score=${worst.score.toFixed(2)} leak=${worst.leakEnergy.toFixed(0)} leafCov=${(leafCoverage(worst!, leaves) * 100).toFixed(0)}%`)
        }
        const overlay = renderBadEnergyOverlayPng(frame, map)
        if (overlay !== undefined) {
            let name = cases[c].id
            while (name.indexOf("/") >= 0) {
                name = name.replace("/", "-")
            }
            saveDataPng(overlay, `build/bad-energy-${name}.png`)
        }
        let caseName = cases[c].id
        while (caseName.indexOf("/") >= 0) {
            caseName = caseName.replace("/", "-")
        }
        const shortName = caseName.substring(caseName.lastIndexOf("-") + 1)
        renderPyramidFigure(frame, shortName, `build/pyramid-${shortName}.png`, fonts)
        frame.rgba.close()
    }
}
