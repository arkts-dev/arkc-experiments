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

export class Point2D {
    x: float
    y: float

    constructor(x: float, y: float) {
        this.x = x
        this.y = y
    }
}

export class Rect2D {
    x: float
    y: float
    width: float
    height: float

    constructor(x: float, y: float, width: float, height: float) {
        this.x = x
        this.y = y
        this.width = width
        this.height = height
    }
}

export class FaceBox {
    rect: Rect2D
    confidence: float
    landmarks: Point2D[]

    constructor(rect: Rect2D, confidence: float, landmarks: Point2D[]) {
        this.rect = rect
        this.confidence = confidence
        this.landmarks = landmarks
    }
}

// Coarse head-pose gaze from SCRFD's 5 landmarks. gazeX/gazeY are the mapped
// screen position; yaw/pitch are the raw head-pose angles (yaw ~0 straight,
// positive = head turned right; pitch ~0.5 level, smaller = head tilted down).
export class GazeResult {
    gazeX: float
    gazeY: float
    yaw: float
    pitch: float
    irisX: float
    irisY: float
    blink: boolean
    confidence: float

    constructor(gazeX: float, gazeY: float, yaw: float, pitch: float, irisX: float, irisY: float, blink: boolean, confidence: float) {
        this.gazeX = gazeX
        this.gazeY = gazeY
        this.yaw = yaw
        this.pitch = pitch
        this.irisX = irisX
        this.irisY = irisY
        this.blink = blink
        this.confidence = confidence
    }
}

// Appearance-based gaze direction in degrees, as regressed by GazeDetector.
// Not yet mapped to screen coordinates — that's the calibration step.
export class GazeAngles {
    pitch: float   // degrees; negative = looking down
    yaw: float     // degrees; negative = looking left
    confidence: float

    constructor(pitch: float, yaw: float, confidence: float) {
        this.pitch = pitch
        this.yaw = yaw
        this.confidence = confidence
    }
}

// Iris-based gaze: the normalized iris offset (eye-in-head direction) plus the
// per-eye aspect ratios used for blink/wink detection.
export class IrisGaze {
    offsetX: float
    offsetY: float
    leftEAR: float
    rightEAR: float

    constructor(offsetX: float, offsetY: float, leftEAR: float, rightEAR: float) {
        this.offsetX = offsetX
        this.offsetY = offsetY
        this.leftEAR = leftEAR
        this.rightEAR = rightEAR
    }
}
