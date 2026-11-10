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
import { GazeDetector as NativeGazeDetector } from "./generated"
import { FaceBox, GazeAngles } from "./types"

// Appearance-based gaze estimator facade. Wraps the native ncnn GazeDetector
// (idl/cv/GazeDetector.idl), which regresses eye-in-head gaze pitch/yaw from a
// face crop. Pair it with ScrfdFaceDetector: detect a face, then estimate gaze
// from that face's box. The resulting angles still need a calibration step to
// be mapped to screen coordinates.
export class GazeDetector {
    private detector: NativeGazeDetector
    private result: DirectBuffer
    private paramBuf: DirectBuffer | undefined = undefined
    private binBuf: DirectBuffer | undefined = undefined

    constructor() {
        this.detector = NativeGazeDetector.create()
        this.result = new DirectBuffer(3 * 4) // pitch, yaw, confidence as float32
    }

    load(paramPath: string, binPath: string): boolean {
        let paramBuf: DirectBuffer | undefined = undefined
        let binBuf: DirectBuffer | undefined = undefined
        try {
            paramBuf = mapFileSync(paramPath)
            binBuf = mapFileSync(binPath)
        } catch (e) {
            // Model file missing or unreadable — report failure so the caller
            // can fall back instead of throwing on the inference worker thread.
            return false
        }
        if (this.detector.load(paramBuf!.address(), paramBuf!.length(), binBuf!.address(), binBuf!.length()) !== 0) {
            paramBuf!.close()
            binBuf!.close()
            return false
        }
        this.paramBuf = paramBuf
        this.binBuf = binBuf
        return true
    }

    estimate(pixels: DirectBuffer, width: int, height: int, channels: int, face: FaceBox): GazeAngles | undefined {
        const rc = this.detector.estimate(
            pixels.address(), width, height, channels,
            face.rect.x.toInt(), face.rect.y.toInt(), face.rect.width.toInt(), face.rect.height.toInt(),
            this.result.address())
        if (rc !== 0) return undefined

        const pitch = this.result.readFloat32(0)
        const yaw = this.result.readFloat32(4)
        const confidence = this.result.readFloat32(8)
        return new GazeAngles(pitch, yaw, confidence)
    }

    close(): void {
        this.detector.close()
        if (this.paramBuf !== undefined) this.paramBuf!.close()
        if (this.binBuf !== undefined) this.binBuf!.close()
        this.paramBuf = undefined
        this.binBuf = undefined
    }
}
