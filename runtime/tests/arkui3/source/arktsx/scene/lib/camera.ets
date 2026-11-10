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

import { Position, clampf } from "./types"

// Radians an orbit drag pans the camera per pixel of pointer travel.
const ORBIT_RAD_PER_PIXEL: float = 0.008f
// Pitch clamp, radians — keeps the camera from flipping over the poles.
const MIN_PITCH: float = -1.45f
const MAX_PITCH: float = 1.45f
// Min/max orbit distance.
const MIN_DISTANCE: float = 0.4f
const MAX_DISTANCE: float = 40.0f

// Constant world-up vector; up() returns it directly so the per-frame camera
// apply in SceneViewState does not allocate a fresh Position every tick.
const WORLD_UP = new Position(0.0f, 1.0f, 0.0f)

/**
 * Orbit-camera state and pointer mapping. The camera sits at a yaw/pitch
 * position on a sphere of `distance` radius around `target`, looking at the
 * target with a fixed up vector. Pointers mutate the state; the caller reads
 * eye()/target/up() each rendered frame and applies them via
 * Scene.setCameraLookAt. `autoRotate` advances yaw every stepAutoRotate().
 */
export class OrbitCamera {
    target: Position = Position.zero()
    yaw: float = 0.0f
    pitch: float = 0.35f
    distance: float = 3.5f
    fovY: float = 45.0f
    autoRotate: boolean = true
    autoRotateSpeed: float = 0.008f

    private dragging: boolean = false
    private anchorX: float = 0.0f
    private anchorY: float = 0.0f
    private anchorYaw: float = 0.0f
    private anchorPitch: float = 0.0f

    /** Eye position on the orbit sphere (the camera's location). */
    eye(): Position {
        const cosPitch = Math.cos(this.pitch.toDouble())
        const sinPitch = Math.sin(this.pitch.toDouble())
        const sinYaw = Math.sin(this.yaw.toDouble())
        const cosYaw = Math.cos(this.yaw.toDouble())
        const d = this.distance.toDouble()
        return new Position(
            (this.target.x.toDouble() + d * cosPitch * sinYaw).toFloat(),
            (this.target.y.toDouble() + d * sinPitch).toFloat(),
            (this.target.z.toDouble() + d * cosPitch * cosYaw).toFloat()
        )
    }

    /** World up vector (shared constant; do not mutate). */
    up(): Position {
        return WORLD_UP
    }

    /** Begins an orbit drag, anchoring at the pointer position. */
    onPointerDown(x: float, y: float): void {
        this.dragging = true
        this.anchorX = x
        this.anchorY = y
        this.anchorYaw = this.yaw
        this.anchorPitch = this.pitch
    }

    /** Updates yaw/pitch from the pointer delta during a drag. */
    onPointerMove(x: float, y: float): void {
        if (!this.dragging) return
        this.yaw = this.anchorYaw + (x - this.anchorX) * ORBIT_RAD_PER_PIXEL
        this.pitch = clampf(
            this.anchorPitch + (y - this.anchorY) * ORBIT_RAD_PER_PIXEL,
            MIN_PITCH,
            MAX_PITCH
        )
    }

    /** Ends an orbit drag. */
    onPointerUp(): void {
        this.dragging = false
    }

    /** Zooms by a wheel/trackpad scroll delta. */
    onScroll(deltaY: float): void {
        const factor = Math.exp(deltaY.toDouble() * 0.0015)
        this.distance = clampf((this.distance.toDouble() * factor).toFloat(), MIN_DISTANCE, MAX_DISTANCE)
    }

    /** Advances auto-rotation; call once per rendered frame. */
    stepAutoRotate(): void {
        if (this.autoRotate) {
            this.yaw += this.autoRotateSpeed
        }
    }
}
