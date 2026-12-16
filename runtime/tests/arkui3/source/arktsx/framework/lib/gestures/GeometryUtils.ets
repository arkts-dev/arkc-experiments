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

import { MultiPointerEvent, PointerEvent as CommonPointerEvent } from "arktsx.graphics"


/**
 * @internal
 *
 * Length of 2d vector
 */
export function length(x: number, y: number): number {
    return Math.sqrt(x * x + y * y)
}


/**
 * @internal
 *
 * Returns 2d vectors array each of which is shift of corresponding pointer
 */
export function pointersDifference(v1: CommonPointerEvent, v2: CommonPointerEvent) : Float32Array[] {
    if (v1 instanceof MultiPointerEvent && v2 instanceof MultiPointerEvent) {
        let v1_ = v1
        let v2_ = v2
        let count1 = v1_.count()
        let count2 = v2_.count()
        let minLen = min(count1, count2).toInt()
        let diff = new Array<Float32Array>(minLen, (i) => {
            let arr = new Float32Array(2)
            arr[0] = (v1_.xValue(i) - v2_.xValue(i)).toFloat()
            arr[1] = (v1_.yValue(i) - v2_.yValue(i)).toFloat()
            return arr
        })
        return diff
    } else {
        return [new Float32Array([v1.x - v2.x, v1.y - v2.y])]
    }
}


/**
 * @internal
 *
 * Dot product of two 2d vectors
 */
export function dotProduct(v1: Float32Array, v2: Float32Array) : number {
    let v1x = v1[0]; let v1y = v1[1]
    let v2x = v2[0]; let v2y = v2[1]
    return v1x * v2x + v1y * v2y
}

/**
 * @internal
 *
 * Determinant of two 2d vectors
 */
export function determinant(v1: Float32Array, v2: Float32Array) : number {
    let v1x = v1[0]; let v1y = v1[1]
    let v2x = v2[0]; let v2y = v2[1]
    return v1x * v2y - v1y * v2x
}

/** @internal */
export function mod360(angle: number): number {
    return (angle + 360) % 360
}

/**
 * @internal
 *
 * Returns angle between two 2d vectors in interval from 0 to 360 degrees
 */
export function angleBetween(v1: Float32Array, v2: Float32Array) : number | undefined {
    let v1x = v1[0]; let v1y = v1[1]
    let v2x = v2[0]; let v2y = v2[1]
    let l0 = length(v1x, v1y)
    let l1 = length(v2x, v2y)

    if (l0 != 0 && l1 != 0) {
        let angleDeg = fastAtan2(determinant(v1, v2), dotProduct(v1, v2))
        // @SuppressWarnings("implicit-truthiness")
        if (angleDeg) return mod360(angleDeg)
    }

    return undefined
}

/**
 * @internal
 *
 * Returns 2d vector between first two pointers in event
 */
export function relativeVector(event: MultiPointerEvent): Float32Array {
    let vector = new Float32Array(2)
    let dx = event.xValue(1) - event.xValue(0)
    let dy = event.yValue(1) - event.yValue(0)
    vector[0] = dx.toFloat()
    vector[1] = dy.toFloat()
    return vector
}

/**
 * @internal
 *
 * Check that angle1 is in range of angle2 with with error *deltaDegrees* value
 */
export function angleWithin(angle1: number, angle2: number): boolean {
    const deltaDegrees = 30

    let leftBorder  = mod360(angle2 - deltaDegrees)
    let rightBorder = mod360(angle2 + deltaDegrees)

    if (leftBorder > rightBorder) {
        return (leftBorder <= angle1 && angle1 < 360)
            || (0 <= angle1 && angle1 <= rightBorder)
    } else {
        return leftBorder <= angle1 && angle1 <= rightBorder
    }
}

function fastAtan2(y: number, x: number): number {
    if (y >= 0 && x >= 0) {
        if (x == 0 && y == 0) return 0
        if (x == 0) return 90
        if (y == 0) return 0

        let z = y / x

        if (z <= 1) return z * (45 - (z - 1) * (14 + 3.83 * z))
        else return 90 - fastAtan2(x, y)
    }
    else if (y >= 0 && x < 0) return 180 - fastAtan2(y, -x)
    else if (y < 0 && x < 0)  return 180 + fastAtan2(-y, -x)
    else if (y < 0 && x >= 0) return -fastAtan2(-y, x)

    return 0
}

/**
 * @iternal
 *
 * Return intersection of two 2d lines, each line is denifed by *startPoint* - starting point
 * and *lineVector* - vector along line. For each point *P* on line true that exists some *t*
 * such that `P = t * lineVector + startPoint`
 */
export function lineIntersection(
    startPoint0: Float32Array,
    lineVector0: Float32Array,
    startPoint1: Float32Array,
    lineVector1: Float32Array): Float32Array | undefined {

    let formula0 = toLineFormula(startPoint0, lineVector0)
    let a1 = formula0[0]; let b1 = formula0[1]; let c1 = formula0[2]
    let formula1 = toLineFormula(startPoint1, lineVector1)
    let a2 = formula1[0]; let b2 = formula1[1]; let c2 = formula1[2]

    let numX = b1 * c2 - b2 * c1
    let denX = a1 * b2 - a2 * b1

    if (denX == 0) return undefined

    let numY = c1 * a2 - c2 * a1
    let denY = a1 * b2 - a2 * b1

    if (denY == 0) return undefined

    let r = new Float32Array(2)

    r[0] = numX / denX
    r[1] = numY / denY

    return r
}

function toLineFormula(
    p: Float32Array,
    v: Float32Array) : Float32Array {

    let r = new Float32Array(3)
    let vx = v[0]; let vy = v[1]
    let px = p[0]; let py = p[1]
    r[0] = vy
    r[1] = -vx
    r[2] = vx * py - vy * px

    return r
}
