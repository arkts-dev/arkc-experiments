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

// 3x3 perspective transform (homography) for QR code rectification.
// Perspective (homography) transform for QR code detection.
//
// The matrix is stored as 9 doubles in row-major order:
//   [a11, a12, a13, a21, a22, a23, a31, a32, a33]
//
// Coordinate convention:
//   out[0] = (a11*x + a12*y + a13) / (a31*x + a32*y + a33)
//   out[1] = (a21*x + a22*y + a23) / (a31*x + a32*y + a33)

export class PerspectiveTransform {
    val: double[]

    constructor(v: double[]) {
        this.val = v
    }

    // Transform a single point. Result is written into out[0] (x) and out[1] (y).
    transformPoint(x: double, y: double, out: double[]): void {
        const v: double[] = this.val
        const w: double = v[6] * x + v[7] * y + v[8]
        out[0] = (v[0] * x + v[1] * y + v[2]) / w
        out[1] = (v[3] * x + v[4] * y + v[5]) / w
    }

    // Create a transform that maps the unit square (0,0)-(1,0)-(1,1)-(0,1)
    // to an arbitrary quadrilateral defined by four points.
    // Points are: (x0,y0)=top-left, (x1,y1)=top-right, (x2,y2)=bottom-right, (x3,y3)=bottom-left
    static squareToQuad(x0: double, y0: double, x1: double, y1: double,
        x2: double, y2: double, x3: double, y3: double): PerspectiveTransform {
        const dx3: double = x0 - x1 + x2 - x3
        const dy3: double = y0 - y1 + y2 - y3
        if (dx3 === 0.0 && dy3 === 0.0) {
            // Affine case
            return new PerspectiveTransform([
                x1 - x0, x2 - x1, x0,
                y1 - y0, y2 - y1, y0,
                0.0, 0.0, 1.0
            ])
        }
        const dx1: double = x1 - x2
        const dy1: double = y1 - y2
        const dx2: double = x3 - x2
        const dy2: double = y3 - y2
        const denom: double = dx1 * dy2 - dx2 * dy1
        const a13: double = (dx3 * dy2 - dx2 * dy3) / denom
        const a23: double = (dx1 * dy3 - dx3 * dy1) / denom
        return new PerspectiveTransform([
            x1 - x0 + a13 * x1, x3 - x0 + a23 * x3, x0,
            y1 - y0 + a13 * y1, y3 - y0 + a23 * y3, y0,
            a13, a23, 1.0
        ])
    }

    // Create a transform that maps an arbitrary quadrilateral to the unit square.
    static quadToSquare(x0: double, y0: double, x1: double, y1: double,
        x2: double, y2: double, x3: double, y3: double): PerspectiveTransform {
        return PerspectiveTransform.squareToQuad(x0, y0, x1, y1, x2, y2, x3, y3).buildAdjoint()
    }

    // Create a transform that maps one quadrilateral to another.
    // Source quad: (sx0,sy0), (sx1,sy1), (sx2,sy2), (sx3,sy3)
    // Destination quad: (dx0,dy0), (dx1,dy1), (dx2,dy2), (dx3,dy3)
    static quadToQuad(sx0: double, sy0: double, sx1: double, sy1: double,
        sx2: double, sy2: double, sx3: double, sy3: double,
        dx0: double, dy0: double, dx1: double, dy1: double,
        dx2: double, dy2: double, dx3: double, dy3: double): PerspectiveTransform {
        const q2s: PerspectiveTransform = PerspectiveTransform.quadToSquare(
            sx0, sy0, sx1, sy1, sx2, sy2, sx3, sy3)
        const s2d: PerspectiveTransform = PerspectiveTransform.squareToQuad(
            dx0, dy0, dx1, dy1, dx2, dy2, dx3, dy3)
        return s2d.times(q2s)
    }

    // Matrix multiplication: this * other
    times(other: PerspectiveTransform): PerspectiveTransform {
        const a: double[] = this.val
        const b: double[] = other.val
        const r: double[] = new Array<double>(9)
        for (let i: int = 0; i < 3; i++) {
            for (let j: int = 0; j < 3; j++) {
                let sum: double = 0.0
                for (let k: int = 0; k < 3; k++) {
                    sum += a[i * 3 + k] * b[k * 3 + j]
                }
                r[i * 3 + j] = sum
            }
        }
        return new PerspectiveTransform(r)
    }

    // Build the adjoint (classical adjugate) of this 3x3 matrix.
    // Used to invert the transform (inverse = adjoint / det).
    buildAdjoint(): PerspectiveTransform {
        const v: double[] = this.val
        return new PerspectiveTransform([
            v[4] * v[8] - v[5] * v[7], v[2] * v[7] - v[1] * v[8], v[1] * v[5] - v[2] * v[4],
            v[5] * v[6] - v[3] * v[8], v[0] * v[8] - v[2] * v[6], v[2] * v[3] - v[0] * v[5],
            v[3] * v[7] - v[4] * v[6], v[1] * v[6] - v[0] * v[7], v[0] * v[4] - v[1] * v[3]
        ])
    }
}
