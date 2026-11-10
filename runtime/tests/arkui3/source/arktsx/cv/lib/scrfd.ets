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
import { ScrfdDetector } from "./generated"
import { FaceBox, Point2D, Rect2D } from "./types"

const MAX_FACES: int = 16

// SCRFD face detector facade. Returns typed FaceBox objects with the 5 facial
// landmarks (left eye, right eye, nose, left mouth, right mouth).
export class ScrfdFaceDetector {
    private detector: ScrfdDetector
    private result: DirectBuffer
    private paramBuf: DirectBuffer | undefined = undefined
    private binBuf: DirectBuffer | undefined = undefined

    constructor() {
        this.detector = ScrfdDetector.create()
        this.result = new DirectBuffer(MAX_FACES * 15 * 4)
    }

    load(paramPath: string, binPath: string): boolean {
        const paramBuf = mapFileSync(paramPath)
        const binBuf = mapFileSync(binPath)
        if (this.detector.load(paramBuf.address(), paramBuf.length(), binBuf.address(), binBuf.length()) !== 0) {
            paramBuf.close()
            binBuf.close()
            return false
        }
        this.paramBuf = paramBuf
        this.binBuf = binBuf
        return true
    }

    detect(pixels: DirectBuffer, width: int, height: int, channels: int): FaceBox[] {
        const count = this.detector.detect(pixels.address(), width, height, channels, this.result.address(), MAX_FACES)
        const faces: FaceBox[] = []
        for (let i: int = 0; i < count; i++) {
            const base = i * 15
            const rect = new Rect2D(
                this.readCoord(base + 0),
                this.readCoord(base + 1),
                this.readCoord(base + 2),
                this.readCoord(base + 3))
            const confidence = (this.result.readInt32((base + 4) * 4).toFloat() / 1000000.0).toFloat()
            const landmarks: Point2D[] = []
            for (let k: int = 0; k < 5; k++) {
                landmarks.push(new Point2D(
                    this.readCoord(base + 5 + k * 2),
                    this.readCoord(base + 6 + k * 2)))
            }
            faces.push(new FaceBox(rect, confidence, landmarks))
        }
        return faces
    }

    close(): void {
        this.detector.close()
        if (this.paramBuf !== undefined) this.paramBuf!.close()
        if (this.binBuf !== undefined) this.binBuf!.close()
        this.paramBuf = undefined
        this.binBuf = undefined
    }

    private readCoord(intOffset: int): float {
        return (this.result.readInt32(intOffset * 4).toFloat() / 1000.0).toFloat()
    }
}
