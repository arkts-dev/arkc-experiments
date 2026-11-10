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

import { FaceBox, GazeResult } from "./types"

// Coarse gaze estimator from SCRFD's 5 landmarks.
//
// SCRFD provides eye *centers* (not iris/pupil), so this estimates head pose
// (where the face points) rather than true eye gaze. The result is a normalized
// screen position (gazeX/gazeY in [0,1], 0.5 = center). The gain constants are
// approximate — tune for the camera geometry, and swap in an iris/face-mesh
// model + a calibration step for precise pupil tracking.
export class EyeTracker {
    estimate(face: FaceBox): GazeResult | undefined {
        if (face.landmarks.length < 5) return undefined

        const landmarks = face.landmarks
        const leftEye = landmarks[0]
        const rightEye = landmarks[1]
        const nose = landmarks[2]
        const mouthLeft = landmarks[3]
        const mouthRight = landmarks[4]

        const irisX = ((leftEye.x + rightEye.x) / 2.0).toFloat()
        const irisY = ((leftEye.y + rightEye.y) / 2.0).toFloat()
        const mouthY = ((mouthLeft.y + mouthRight.y) / 2.0).toFloat()

        const eyeDist = (rightEye.x - leftEye.x).toFloat()
        const faceH = (mouthY - irisY).toFloat()

        // Head yaw: nose offset from the eye midpoint, normalized by eye width.
        // ~0 when facing straight; positive = head turned right.
        const yaw = eyeDist > 0.0 ? ((nose.x - irisX) / eyeDist).toFloat() : 0.0f
        // Head pitch: nose position between the eye line (0) and mouth line (1).
        // ~0.5-0.6 when level; smaller = head tilted down, larger = tilted up.
        const pitch = faceH > 0.0 ? ((nose.y - irisY) / faceH).toFloat() : 0.5f

        // Map to screen [0,1]. Gains are rough; calibrate for the real setup.
        const screenX = (0.5 + yaw * 0.7).toFloat()
        // Head tilt up (pitch < 0.55) must map to screen up (screenY < 0.5).
        const screenY = (0.5 + (pitch - 0.55) * 1.5).toFloat()

        return new GazeResult(screenX, screenY, yaw, pitch, irisX, irisY, false, face.confidence)
    }
}
