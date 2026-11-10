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

// Light kinds accepted by SceneGraph.addLight(). Values must match the native
// backend's mapping (0 = directional, 1 = point, 2 = spot).
export enum LightType {
    DIRECTIONAL = 0,
    POINT = 1,
    SPOT = 2,
}

// Procedural geometry kinds accepted by SceneGraph.createPrimitive(). Values
// must match the native backend's mapping.
export enum PrimitiveType {
    CUBE = 0,
    CONE = 1,
    CYLINDER = 2,
    SPHERE = 3,
}

// A 3D translation in scene units.
export class Position {
    x: float
    y: float
    z: float

    constructor(x: float, y: float, z: float) {
        this.x = x
        this.y = y
        this.z = z
    }

    static zero(): Position {
        return new Position(0, 0, 0)
    }
}

// A rotation expressed as a quaternion (x, y, z, w), matching the native
// setNodeRotation surface and the conventional scene-graph representation.
export class Rotation {
    x: float
    y: float
    z: float
    w: float

    constructor(x: float, y: float, z: float, w: float) {
        this.x = x
        this.y = y
        this.z = z
        this.w = w
    }

    static identity(): Rotation {
        return new Rotation(0, 0, 0, 1)
    }

    // Rotation about the Y axis (yaw) in radians — the common "spin a model"
    // case. A convenience over building the quaternion by hand.
    static fromYaw(yaw: float): Rotation {
        const half = yaw.toDouble() * 0.5
        return new Rotation(0, Math.sin(half).toFloat(), 0, Math.cos(half).toFloat())
    }

    // Composes two rotations — applies `a` first, then `b`.
    static compose(a: Rotation, b: Rotation): Rotation {
        return new Rotation(
            b.w * a.x + b.x * a.w + b.y * a.z - b.z * a.y,
            b.w * a.y - b.x * a.z + b.y * a.w + b.z * a.x,
            b.w * a.z + b.x * a.y - b.y * a.x + b.z * a.w,
            b.w * a.w - b.x * a.x - b.y * a.y - b.z * a.z
        )
    }

    // Builds a rotation from Euler angles in degrees, applied X (pitch), then
    // Y (yaw), then Z (roll). Degrees, not radians: the authoring surface
    // (a language model) thinks in degrees, not quaternions.
    static fromEulerDegrees(xDeg: float, yDeg: float, zDeg: float): Rotation {
        const half = (d: float): double => d.toDouble() * Math.PI / 360.0
        const hx = half(xDeg)
        const hy = half(yDeg)
        const hz = half(zDeg)
        const qx = new Rotation(Math.sin(hx).toFloat(), 0.0f, 0.0f, Math.cos(hx).toFloat())
        const qy = new Rotation(0.0f, Math.sin(hy).toFloat(), 0.0f, Math.cos(hy).toFloat())
        const qz = new Rotation(0.0f, 0.0f, Math.sin(hz).toFloat(), Math.cos(hz).toFloat())
        return Rotation.compose(Rotation.compose(qx, qy), qz)
    }
}

// A per-axis scale factor.
export class Scale {
    x: float
    y: float
    z: float

    constructor(x: float, y: float, z: float) {
        this.x = x
        this.y = y
        this.z = z
    }

    static uniform(s: float): Scale {
        return new Scale(s, s, s)
    }
}

// Clamps a float into [min, max].
export function clampf(value: float, min: float, max: float): float {
    if (value < min) return min
    if (value > max) return max
    return value
}

// Builds the node rotation that turns the reference emission direction
// (0, -1, 0) onto `direction`, so a directional light shines along it.
export function rotationFromDirection(direction: Position): Rotation {
    const length = Math.sqrt(
        direction.x.toDouble() * direction.x.toDouble()
            + direction.y.toDouble() * direction.y.toDouble()
            + direction.z.toDouble() * direction.z.toDouble()
    )
    if (length <= 0) return Rotation.identity()
    const nx = direction.x.toDouble() / length
    const ny = direction.y.toDouble() / length
    const nz = direction.z.toDouble() / length

    // forward = (0, -1, 0); axis = cross(forward, dir) = (-nz, 0, nx).
    const axisX = -nz
    const axisZ = nx
    const axisLength = Math.sqrt(axisX * axisX + axisZ * axisZ)
    if (axisLength <= 0) {
        // Parallel to the reference: identity when aligned, 180° about X when opposed.
        return ny < 0 ? Rotation.identity() : new Rotation(1.0f, 0.0f, 0.0f, 0.0f)
    }
    const dot = -ny
    const clamped = Math.max(-1.0, Math.min(1.0, dot))
    const halfAngle = Math.acos(clamped) * 0.5
    const sine = Math.sin(halfAngle)
    return new Rotation(
        (axisX / axisLength * sine).toFloat(),
        0.0f,
        (axisZ / axisLength * sine).toFloat(),
        Math.cos(halfAngle).toFloat()
    )
}
