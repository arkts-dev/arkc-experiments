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
 * YOLOv8 UI-element detector (ncnn) — 21 UI classes trained by SPbU
 * (touch_target_size/yasirfaizahmed_yolov8), converted with the DFL+decode
 * head inlined: the graph emits (25, 8400) — rows 0..3 xywh in 640-space,
 * rows 4..24 per-class sigmoids. This facade adds the deployment-side
 * decode: square-640 letterbox in, class-aware NMS, boxes in original
 * pixel coordinates.
 *
 * Feeds planar float32 RGB /255 (built by the caller — same conversion as
 * the guideline ensemble, but 640x640 and bilinear letterbox).
 */

import { DirectBuffer, mapFileSync } from "arktsx.io"
import { InferenceSession } from "arktsx.cv"
import { PixelFrame } from "./pixel-frame"

const INPUT_SIZE: int = 640
const STRIDE_8: int = 8400          // 80*80 + 40*40 + 20*20 anchors
const ROWS: int = 25                // 4 box + 21 classes
const NMS_WH: double = 7680.0       // class-offset trick, matches ultralytics

/** One detected UI element, in original-frame pixel coordinates. */
export class UiElement {
    readonly x1: double
    readonly y1: double
    readonly x2: double
    readonly y2: double
    readonly confidence: double
    /** Index into UI_CLASSES (use uiClassName()). */
    readonly classId: int

    constructor(x1: double, y1: double, x2: double, y2: double, confidence: double, classId: int) {
        this.x1 = x1
        this.y1 = y1
        this.x2 = x2
        this.y2 = y2
        this.confidence = confidence
        this.classId = classId
    }

    get width(): double {
        return this.x2 - this.x1
    }

    get height(): double {
        return this.y2 - this.y1
    }

    get area(): double {
        return this.width * this.height
    }
}

/** 21 UI element classes, order = training head order. */
export const UI_CLASSES: string[] = [
    "BackgroundImage", "Bottom_Navigation", "Card", "CheckBox", "Checkbox",
    "CheckedTextView", "Drawer", "EditText", "Icon", "Image", "Map", "Modal",
    "Multi_Tab", "PageIndicator", "Remember", "Spinner", "Switch", "Text",
    "TextButton", "Toolbar", "UpperTaskBar"
]

export function uiClassName(classId: int): string {
    if (classId < 0 || classId >= UI_CLASSES.length) {
        return `class_${classId}`
    }
    return UI_CLASSES[classId]
}

/** Interactive classes counted for the affordance axis. */
/**
 * Interactive classes per the SPbU touch_target_size metric: main clickable
 * (TextButton 18, Bottom_Navigation 1, Multi_Tab 12, EditText 7, Spinner 15,
 * Card 2, Toolbar 19, UpperTaskBar 20) + small controls (CheckBox 3,
 * Checkbox 4, Switch 16, Remember 14, PageIndicator 13). Text/Image/Icon/
 * CheckedTextView are NOT touch targets in the SPbU YOLO contract.
 */
export const INTERACTIVE_CLASSES: int[] = [1, 2, 3, 4, 7, 12, 13, 14, 15, 16, 18, 19, 20]

export function isInteractiveClass(classId: int): boolean {
    return INTERACTIVE_CLASSES.indexOf(classId) >= 0
}

/**
 * The detector. load() maps {paramPath,binPath}; detect() letterboxes,
 * runs the session and decodes. Not loaded / inference failure -> empty
 * array (never fatal — the caller treats it as "no signal").
 */
export class Yolov8UiDetector {
    private session: InferenceSession | undefined = undefined
    private paramBuf: DirectBuffer | undefined = undefined
    private binBuf: DirectBuffer | undefined = undefined
    private letterboxed: DirectBuffer | undefined = undefined   // RGBA 640
    private planar: DirectBuffer | undefined = undefined        // f32 planar 640
    private output: DirectBuffer | undefined = undefined        // 25*8400 f32

    load(paramPath: string, binPath: string): boolean {
        if (this.session !== undefined) {
            return true
        }
        let paramBuf: DirectBuffer | undefined = undefined
        let binBuf: DirectBuffer | undefined = undefined
        try {
            paramBuf = mapFileSync(paramPath)
            binBuf = mapFileSync(binPath)
            const session = InferenceSession.create()
            session.setUseGpu(0) // CPU: host servers have no Vulkan; on-device callers may opt back in
            session.setFp16(0)   // fp32 path — parity contract (fp16 drifts + is nondeterministic when packed)
            session.setNumThreads(2)
            if (session.loadParam(paramBuf.address(), paramBuf.length()) !== 0) {
                session.close()
                return false
            }
            if (session.loadModel(binBuf.address(), binBuf.length()) !== 0) {
                session.close()
                return false
            }
            this.session = session
            this.paramBuf = paramBuf
            this.binBuf = binBuf
            this.letterboxed = new DirectBuffer(INPUT_SIZE * INPUT_SIZE * 4)
            this.planar = new DirectBuffer(INPUT_SIZE * INPUT_SIZE * 3 * 4)
            this.output = new DirectBuffer(ROWS * STRIDE_8 * 4)
            return true
        } catch (unreadable) {
            if (paramBuf !== undefined) paramBuf.close()
            if (binBuf !== undefined) binBuf.close()
            return false
        }
    }

    isAvailable(): boolean {
        return this.session !== undefined
    }

    /**
     * Detect UI elements. conf/iou mirror the SPbU contract (0.25 / 0.5).
     * Returns [] when unloaded or the frame cannot be letterboxed.
     */
    detect(frame: PixelFrame, conf: double = 0.25, iou: double = 0.5): UiElement[] {
        const session = this.session
        const letterboxed = this.letterboxed
        const planar = this.planar
        const output = this.output
        if (session === undefined || letterboxed === undefined || planar === undefined || output === undefined) {
            return []
        }
        let scale: double
        let padLeft: int
        let padTop: int
        try {
            const geom = letterboxInto(frame, letterboxed)
            scale = geom[0]
            padLeft = geom[1].toInt()
            padTop = geom[2].toInt()
        } catch (rejected) {
            return []
        }
        rgbaToPlanarRgbF32(letterboxed, planar)
        if (session.setInput(planar.address(), INPUT_SIZE, INPUT_SIZE, 3) !== 0) {
            return []
        }
        const written = session.run(output.address(), output.length())
        if (written <= 0) {
            return []
        }
        return decode(output, frame.width, frame.height, scale, padLeft, padTop, conf, iou)
    }

    close(): void {
        if (this.session !== undefined) {
            this.session!.close()
            this.session = undefined
        }
        if (this.letterboxed !== undefined) {
            this.letterboxed!.close()
            this.letterboxed = undefined
        }
        if (this.planar !== undefined) {
            this.planar!.close()
            this.planar = undefined
        }
        if (this.output !== undefined) {
            this.output!.close()
            this.output = undefined
        }
        if (this.paramBuf !== undefined) {
            this.paramBuf!.close()
            this.paramBuf = undefined
        }
        if (this.binBuf !== undefined) {
            this.binBuf!.close()
            this.binBuf = undefined
        }
    }
}

/**
 * Square 640 letterbox with 114 padding, CENTER-ALIGNED BILINEAR resize —
 * the ultralytics LetterBox contract (cv2.INTER_LINEAR family). The parity
 * reference is generated with the identical float formula, so the framework
 * matches the reference by construction (cv2's fixed-point rounding differs
 * by at most 1/255 on <1% of pixels — noise for box decoding).
 * Returns [scale, padLeft, padTop].
 */
function letterboxInto(frame: PixelFrame, out: DirectBuffer): double[] {
    const srcW = frame.width
    const srcH = frame.height
    if (srcW <= 0 || srcH <= 0) {
        throw new Error("FrameOps: letterbox source is empty")
    }
    const scale = Math.min(INPUT_SIZE.toDouble() / srcW.toDouble(), INPUT_SIZE.toDouble() / srcH.toDouble())
    const nw: int = Math.round(srcW.toDouble() * scale).toInt()
    const nh: int = Math.round(srcH.toDouble() * scale).toInt()
    if (nw <= 0 || nh <= 0 || nw > INPUT_SIZE || nh > INPUT_SIZE) {
        throw new Error("FrameOps: letterbox geometry degenerate")
    }
    // fill with 114 (opaque): every byte 114 except alpha stays 255
    const total = INPUT_SIZE * INPUT_SIZE * 4
    for (let i: int = 0; i < total; i += 4) {
        out.writeInt8(i, 114)
        out.writeInt8(i + 1, 114)
        out.writeInt8(i + 2, 114)
        out.writeInt8(i + 3, -1) // 0xFF
    }
    const padLeft: int = (INPUT_SIZE - nw) / 2
    const padTop: int = (INPUT_SIZE - nh) / 2
    const rgba = frame.rgba

    // precompute the x taps once (shared by every row)
    const x0: int[] = []
    const x1: int[] = []
    const fx: double[] = []
    for (let dx: int = 0; dx < nw; dx++) {
        const sx = (dx.toDouble() + 0.5) * (srcW.toDouble() / nw.toDouble()) - 0.5
        let ix0 = Math.floor(sx).toInt()
        let t = sx - ix0.toDouble()
        if (ix0 < 0) { ix0 = 0; t = 0.0 }
        if (ix0 > srcW - 1) { ix0 = srcW - 1; t = 0.0 }
        let ix1 = ix0 + 1
        if (ix1 > srcW - 1) { ix1 = srcW - 1 }
        x0.push(ix0)
        x1.push(ix1)
        fx.push(t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t))
    }

    for (let dy: int = 0; dy < nh; dy++) {
        const sy = (dy.toDouble() + 0.5) * (srcH.toDouble() / nh.toDouble()) - 0.5
        let iy0 = Math.floor(sy).toInt()
        let ty = sy - iy0.toDouble()
        if (iy0 < 0) { iy0 = 0; ty = 0.0 }
        if (iy0 > srcH - 1) { iy0 = srcH - 1; ty = 0.0 }
        let iy1 = iy0 + 1
        if (iy1 > srcH - 1) { iy1 = srcH - 1 }
        const fy = ty < 0.0 ? 0.0 : (ty > 1.0 ? 1.0 : ty)
        const row0 = iy0 * srcW * 4
        const row1 = iy1 * srcW * 4
        const dstRow = ((padTop + dy) * INPUT_SIZE + padLeft) * 4
        for (let dx: int = 0; dx < nw; dx++) {
            const ax = x0[dx] * 4
            const bx = x1[dx] * 4
            const wx = fx[dx]
            const o = dstRow + dx * 4
            for (let c: int = 0; c < 3; c++) {
                const p00 = (rgba.readInt8(row0 + ax + c) & 0xff).toDouble()
                const p01 = (rgba.readInt8(row0 + bx + c) & 0xff).toDouble()
                const p10 = (rgba.readInt8(row1 + ax + c) & 0xff).toDouble()
                const p11 = (rgba.readInt8(row1 + bx + c) & 0xff).toDouble()
                const v = p00 * (1.0 - wx) * (1.0 - fy) + p01 * wx * (1.0 - fy)
                    + p10 * (1.0 - wx) * fy + p11 * wx * fy
                // round-half-up on the accumulated double
                out.writeInt8(o + c, clamp255(Math.floor(v + 0.5)).toInt())
            }
            out.writeInt8(o + 3, -1) // opaque alpha
        }
    }
    return [scale, padLeft, padTop]
}

function clamp255(v: double): double {
    if (v < 0.0) return 0.0
    if (v > 255.0) return 255.0
    return v
}

/** Interleaved RGBA -> planar float32 RGB /255 (CHW). */
function rgbaToPlanarRgbF32(rgba: DirectBuffer, out: DirectBuffer): void {
    const pixels: int = INPUT_SIZE * INPUT_SIZE
    const planeBytes: int = pixels * 4
    for (let i: int = 0; i < pixels; i++) {
        const src = i * 4
        const r = (rgba.readInt8(src) & 0xff).toDouble() / 255.0
        const g = (rgba.readInt8(src + 1) & 0xff).toDouble() / 255.0
        const b = (rgba.readInt8(src + 2) & 0xff).toDouble() / 255.0
        out.writeFloat32(i * 4, r.toFloat())
        out.writeFloat32(planeBytes + i * 4, g.toFloat())
        out.writeFloat32(2 * planeBytes + i * 4, b.toFloat())
    }
}

/** xywh rows + class sigmoids -> NMS'd boxes in original coordinates. */
function decode(output: DirectBuffer, frameW: int, frameH: int, scale: double,
                padLeft: int, padTop: int, conf: double, iou: double): UiElement[] {
    const n = STRIDE_8
    const boxes: double[][] = []
    const scores: double[] = []
    const classes: int[] = []
    for (let a: int = 0; a < n; a++) {
        // column max over the 21 class rows
        let best: double = 0.0
        let bestCls: int = -1
        for (let c: int = 0; c < 21; c++) {
            const v = output.readFloat32(((4 + c) * n + a) * 4).toDouble()
            if (v > best) {
                best = v
                bestCls = c
            }
        }
        if (best < conf) {
            continue
        }
        const cx = output.readFloat32((0 * n + a) * 4).toDouble()
        const cy = output.readFloat32((1 * n + a) * 4).toDouble()
        const w = output.readFloat32((2 * n + a) * 4).toDouble()
        const h = output.readFloat32((3 * n + a) * 4).toDouble()
        // xywh (640 space) -> xyxy original space
        const x1 = (cx - w / 2.0 - padLeft.toDouble()) / scale
        const y1 = (cy - h / 2.0 - padTop.toDouble()) / scale
        const x2 = (cx + w / 2.0 - padLeft.toDouble()) / scale
        const y2 = (cy + h / 2.0 - padTop.toDouble()) / scale
        boxes.push([x1, y1, x2, y2])
        scores.push(best)
        classes.push(bestCls)
    }
    const keep = nmsClassAware(boxes, scores, classes, iou)
    const out: UiElement[] = []
    for (let i: int = 0; i < keep.length; i++) {
        const k = keep[i]
        out.push(new UiElement(
            clamp(boxes[k][0], 0.0, frameW.toDouble()),
            clamp(boxes[k][1], 0.0, frameH.toDouble()),
            clamp(boxes[k][2], 0.0, frameW.toDouble()),
            clamp(boxes[k][3], 0.0, frameH.toDouble()),
            scores[k],
            classes[k]
        ))
    }
    return out
}

/** Greedy class-aware NMS (offset boxes per class). */
function nmsClassAware(boxes: double[][], scores: double[], classes: int[], iouThr: double): int[] {
    const n = boxes.length
    const order: int[] = []
    for (let i: int = 0; i < n; i++) order.push(i)
    // sort desc by score (simple insertion — candidate counts are small)
    for (let i: int = 1; i < n; i++) {
        const key = order[i]
        let j = i - 1
        while (j >= 0 && scores[order[j]] < scores[key]) {
            order[j + 1] = order[j]
            j--
        }
        order[j + 1] = key
    }
    const suppressed: boolean[] = []
    for (let i: int = 0; i < n; i++) suppressed.push(false)
    const keep: int[] = []
    for (let ii: int = 0; ii < n; ii++) {
        const i = order[ii]
        if (suppressed[i]) continue
        keep.push(i)
        for (let jj: int = ii + 1; jj < n; jj++) {
            const j = order[jj]
            if (suppressed[j]) continue
            if (classes[j] !== classes[i]) continue
            if (iouBoxes(boxes[i], boxes[j]) > iouThr) {
                suppressed[j] = true
            }
        }
    }
    return keep
}

function iouBoxes(a: double[], b: double[]): double {
    const x1 = Math.max(a[0], b[0])
    const y1 = Math.max(a[1], b[1])
    const x2 = Math.min(a[2], b[2])
    const y2 = Math.min(a[3], b[3])
    const iw = Math.max(0.0, x2 - x1)
    const ih = Math.max(0.0, y2 - y1)
    const inter = iw * ih
    const areaA = (a[2] - a[0]) * (a[3] - a[1])
    const areaB = (b[2] - b[0]) * (b[3] - b[1])
    const union = areaA + areaB - inter
    if (union <= 0.0) return 0.0
    return inter / union
}

function clamp(v: double, lo: double, hi: double): double {
    if (v < lo) return lo
    if (v > hi) return hi
    return v
}
