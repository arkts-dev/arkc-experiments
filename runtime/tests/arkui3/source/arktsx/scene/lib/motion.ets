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

// Engine-neutral keyframe animation for scene primitives. A track is a flat
// list of floats (times.length * width values) keyed by times, so a single
// evaluator serves scalars (light intensity, camera fov) and vectors (node
// position/scale/rotation). Rotation tracks are slerp-approximated by a
// lerp + normalize — visually fine for the short, smooth moves this targets.

/** What a track animates. Width is implied by the property. */
export enum MotionProperty {
    POSITION = 0, // vec3 — node position, or camera eye
    ROTATION = 1, // quat (x,y,z,w) — node rotation
    SCALE = 2,    // vec3 — node scale
    INTENSITY = 3, // scalar — light intensity
    COLOR = 4,    // vec3 — light color (linear RGB)
    FOVY = 5,     // scalar — camera vertical field of view
}

/** How values between two keyframes are produced. */
export enum Interpolation {
    LINEAR = 0,
    STEP = 1,
}

/** The number of floats each MotionProperty keyframe carries. */
export function motionWidth(property: MotionProperty): int {
    switch (property) {
        case MotionProperty.POSITION: return 3
        case MotionProperty.ROTATION: return 4
        case MotionProperty.SCALE: return 3
        case MotionProperty.INTENSITY: return 1
        case MotionProperty.COLOR: return 3
        case MotionProperty.FOVY: return 1
    }
    return 3
}

/**
 * A single keyframed channel: `target` names a scene object (a node id, a
 * light id, or the literal "camera"), `property` says what to drive, and the
 * parallel `times` / `values` arrays hold the keyframes. `values` is flat with
 * `width` floats per keyframe.
 */
export class KeyframeTrack {
    target: string = ""
    property: MotionProperty = MotionProperty.POSITION
    width: int = 3
    times: float[] = []
    values: float[] = []
    interpolation: Interpolation = Interpolation.LINEAR

    /** Samples the track at `time`, returning a fresh width-length array. */
    sample(time: float): float[] {
        const out = new Array<float>()
        for (let i = 0; i < this.width; i++) {
            out.push(0.0f)
        }
        this.sampleInto(time, out)
        return out
    }

    /**
     * Samples the track at `time` into a caller-provided `out` of at least
     * `width` floats. Lets the animation path reuse one buffer instead of
     * allocating per track per frame.
     */
    sampleInto(time: float, out: float[]): void {
        const count = this.times.length
        if (count === 0) {
            for (let i = 0; i < this.width; i++) {
                out[i] = 0.0f
            }
            return
        }

        if (count === 1 || time <= this.times[0]) {
            this.copyKeyframe(0, out)
            return
        }
        if (time >= this.times[count - 1]) {
            this.copyKeyframe(count - 1, out)
            return
        }

        // Linear scan for the surrounding segment; track counts are small
        // (tens of keyframes) so a binary search is not worth the complexity.
        let upper = 1
        while (upper < count && this.times[upper] < time) {
            upper++
        }
        const startTime = this.times[upper - 1]
        const span = this.times[upper] - startTime
        const local = span <= 0 ? 0.0f : (time - startTime) / span
        const amount = this.interpolation === Interpolation.STEP ? 0.0f : local
        const baseFrom = (upper - 1) * this.width
        const baseTo = upper * this.width
        for (let i = 0; i < this.width; i++) {
            out[i] = (this.values[baseFrom + i]
                + (this.values[baseTo + i] - this.values[baseFrom + i]) * amount).toFloat()
        }
        if (this.property === MotionProperty.ROTATION) {
            normalizeQuat(out)
        }
    }

    private copyKeyframe(index: int, out: float[]): void {
        const base = index * this.width
        for (let i = 0; i < this.width; i++) {
            out[i] = this.values[base + i]
        }
    }
}

/** A collection of tracks that together animate one scene. */
export class SceneMotion {
    duration: float = 0.0f
    tracks: KeyframeTrack[] = []

    /** Wraps `time` into [0, duration) so the motion loops when duration > 0. */
    static wrap(time: float, duration: float): float {
        if (duration <= 0) return time
        let wrapped = time.toDouble() % duration.toDouble()
        if (wrapped < 0) wrapped += duration.toDouble()
        return wrapped.toFloat()
    }
}

function normalizeQuat(quat: float[]): void {
    const squared = quat[0].toDouble() * quat[0].toDouble()
        + quat[1].toDouble() * quat[1].toDouble()
        + quat[2].toDouble() * quat[2].toDouble()
        + quat[3].toDouble() * quat[3].toDouble()
    const length = Math.sqrt(squared)
    if (length <= 0) return
    for (let i = 0; i < 4; i++) {
        quat[i] = (quat[i].toDouble() / length).toFloat()
    }
}
