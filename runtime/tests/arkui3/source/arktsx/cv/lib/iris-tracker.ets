/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { DirectBuffer, mapFileSync } from "arktsx.io"
import { IrisLandmark } from "./generated"
import { FaceBox, IrisGaze, Point2D } from "./types"

// Eye contour point indices in the model's 71-point output, per MediaPipe's
// iris landmark layout: 0 = outer corner, 8 = inner corner, 4 = lower lid,
// 12 = upper lid. The iris center follows the 71 contour points (index 71).
const EAR_OUTER_CORNER: int = 0
const EAR_INNER_CORNER: int = 8
const EAR_LOWER_LID: int = 4
const EAR_UPPER_LID: int = 12
const IRIS_LANDMARK_INDEX: int = 71

class EyeResult {
    irisX: float
    irisY: float
    aspectRatio: float
    constructor(irisX: float, irisY: float, aspectRatio: float) {
        this.irisX = irisX
        this.irisY = irisY
        this.aspectRatio = aspectRatio
    }
}

// Iris-based gaze estimator. Runs the MediaPipe iris-landmark model on each eye
// crop (from SCRFD's eye centers) and returns the normalized iris offset
// (eye-in-head direction) plus the per-eye aspect ratio for blink/wink detection.
export class IrisTracker {
    private detector: IrisLandmark = IrisLandmark.create()
    private result: DirectBuffer = new DirectBuffer(228 * 4)
    private paramBuf: DirectBuffer | undefined = undefined
    private binBuf: DirectBuffer | undefined = undefined

    load(paramPath: string, binPath: string): boolean {
        let paramBuf: DirectBuffer | undefined = undefined
        let binBuf: DirectBuffer | undefined = undefined
        try {
            paramBuf = mapFileSync(paramPath)
            binBuf = mapFileSync(binPath)
            if (this.detector.load(paramBuf.address(), paramBuf.length(), binBuf.address(), binBuf.length()) !== 0) {
                paramBuf.close()
                binBuf.close()
                return false
            }
            this.paramBuf = paramBuf
            this.binBuf = binBuf
            return true
        } catch (e) {
            // mapFileSync throws on a missing/unreadable model file. Release any
            // partial mapping so a later frame doesn't leak the mmap region.
            if (paramBuf !== undefined) paramBuf.close()
            if (binBuf !== undefined) binBuf.close()
            return false
        }
    }

    // Returns the normalized iris offset plus per-eye aspect ratios, or undefined
    // if either eye's inference failed — the caller must not treat a failure as a
    // closed eye (which would fabricate a blink/wink).
    estimate(pixels: DirectBuffer, width: int, height: int, face: FaceBox): IrisGaze | undefined {
        if (face.landmarks.length < 2) return undefined

        const leftEye = face.landmarks[0]
        const rightEye = face.landmarks[1]
        const dx = rightEye.x - leftEye.x
        const dy = rightEye.y - leftEye.y
        const interEye = Math.sqrt((dx * dx + dy * dy).toDouble()).toFloat()
        if (interEye <= 0.0f) return undefined

        const eyeRadius: int = (interEye * 0.22f).toInt()

        const left = this.findEye(pixels, width, height, leftEye, eyeRadius)
        const right = this.findEye(pixels, width, height, rightEye, eyeRadius)
        if (left === undefined || right === undefined) return undefined

        const offsetX = ((left.irisX - 32.0f) / 32.0f + (right.irisX - 32.0f) / 32.0f) / 2.0f
        const offsetY = ((left.irisY - 32.0f) / 32.0f + (right.irisY - 32.0f) / 32.0f) / 2.0f
        return new IrisGaze(offsetX, offsetY, left.aspectRatio, right.aspectRatio)
    }

    private findEye(pixels: DirectBuffer, width: int, height: int, eye: Point2D, radius: int): EyeResult | undefined {
        const rc = this.detector.estimate(pixels.address(), width, height, 4, eye.x.toInt(), eye.y.toInt(), radius, this.result.address(), this.result.length())
        if (rc !== 0) return undefined

        const irisX = this.result.readFloat32(IRIS_LANDMARK_INDEX * 3 * 4)
        const irisY = this.result.readFloat32(IRIS_LANDMARK_INDEX * 3 * 4 + 4)
        const aspectRatio = this.computeAspectRatio()
        return new EyeResult(irisX, irisY, aspectRatio)
    }

    private computeAspectRatio(): float {
        const upperX = this.result.readFloat32(EAR_UPPER_LID * 3 * 4)
        const upperY = this.result.readFloat32(EAR_UPPER_LID * 3 * 4 + 4)
        const lowerX = this.result.readFloat32(EAR_LOWER_LID * 3 * 4)
        const lowerY = this.result.readFloat32(EAR_LOWER_LID * 3 * 4 + 4)
        const outerX = this.result.readFloat32(EAR_OUTER_CORNER * 3 * 4)
        const outerY = this.result.readFloat32(EAR_OUTER_CORNER * 3 * 4 + 4)
        const innerX = this.result.readFloat32(EAR_INNER_CORNER * 3 * 4)
        const innerY = this.result.readFloat32(EAR_INNER_CORNER * 3 * 4 + 4)
        const hdx = upperX - lowerX
        const hdy = upperY - lowerY
        const wdx = outerX - innerX
        const wdy = outerY - innerY
        const height = Math.sqrt((hdx * hdx + hdy * hdy).toDouble()).toFloat()
        const width = Math.sqrt((wdx * wdx + wdy * wdy).toDouble()).toFloat()
        return width > 0.0f ? height / width : 0.0f
    }

    close(): void {
        this.detector.close()
        this.result.close()
        if (this.paramBuf !== undefined) this.paramBuf!.close()
        if (this.binBuf !== undefined) this.binBuf!.close()
        this.paramBuf = undefined
        this.binBuf = undefined
    }
}
