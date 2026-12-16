/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { Matrix33, Matrix44, Point3 } from "./generated"

export interface RotateOptions {
    // @SuppressWarnings("optional-interface-property")
    angle?: float
    // @SuppressWarnings("optional-interface-property")
    x?: float
    // @SuppressWarnings("optional-interface-property")
    y?: float
    // @SuppressWarnings("optional-interface-property")
    z?: float
    // @SuppressWarnings("optional-interface-property")
    pivotX?: float
    // @SuppressWarnings("optional-interface-property")
    pivotY?: float
    // @SuppressWarnings("optional-interface-property")
    pivotZ?: float
}

export interface ScaleOptions {
    // @SuppressWarnings("optional-interface-property")
    x?: float
    // @SuppressWarnings("optional-interface-property")
    y?: float
    // @SuppressWarnings("optional-interface-property")
    z?: float
    // @SuppressWarnings("optional-interface-property")
    pivotX?: float
    // @SuppressWarnings("optional-interface-property")
    pivotY?: float
    // @SuppressWarnings("optional-interface-property")
    pivotZ?: float
}

export interface TranslateOptions {
    // @SuppressWarnings("optional-interface-property")
    x?: float
    // @SuppressWarnings("optional-interface-property")
    y?: float
    // @SuppressWarnings("optional-interface-property")
    z?: float
}

export function mat33(array?: ValueArray<float>): Mat33 {
    return (array == undefined) ? Mat33.zero() : new Mat33(array)
}

export function mat44(array?: ValueArray<float>): Mat44 {
    return (array == undefined)? new Mat44() : new Mat44(array)
}

export function subtract(source: Point3, value: Point3): Point3 {
    return new Point3(
        source.x - value.x,
        source.y - value.y,
        source.z - value.z
    )
}

export function cross(source: Point3, value: Point3): Point3 {
    return new Point3(
        source.y * value.z - source.z * value.y,
        source.z * value.x - source.x * value.z,
        source.x * value.y - source.y * value.x
    )
}

export function normalize(source: Point3): Point3 {
    const mag = Math.sqrt(source.x * source.x + source.y * source.y + source.z * source.z).toFloat()
    const tolerance = (1.0 / (1 << 12))
    if (mag < tolerance) {
        // This semicolon after return this is a workaround for ArkTS bug
        return source;
    }
    return new Point3(source.x / mag, source.y / mag, source.z /  mag)
}

const tolerance: float = Double.toFloat(1.0 / (1 << 12))

export class Mat44 extends Matrix44 {
    constructor(array: ValueArray<float> = [
        1.0f, 0.0f, 0.0f, 0.0f,
        0.0f, 1.0f, 0.0f, 0.0f,
        0.0f, 0.0f, 1.0f, 0.0f,
        0.0f, 0.0f, 0.0f, 1.0f
    ]) {
        super(array, 0)
    }

    public static identity(): Mat44 {
        return mat44()
    }

    static zero(): Mat44 {
        return mat44([
            0.0f, 0.0f, 0.0f, 0.0f,
            0.0f, 0.0f, 0.0f, 0.0f,
            0.0f, 0.0f, 0.0f, 0.0f,
            0.0f, 0.0f, 0.0f, 0.0f,
        ])
    }

    public static lookAt(eye: Point3, center: Point3, up: Point3): Mat44 {
        let f = subtract(center, eye)
        f = normalize(f)
        let u = normalize(up)
        let s = cross(f, u)
        s = normalize(s)
        let sf = cross(s, f)
        return mat44([
            s.x, sf.x, -f.x, eye.x,
            s.y, sf.y, -f.y, eye.y,
            s.z, sf.z, -f.z, eye.z,
            0f,   0f,     0f,   1f,
        ]).invert()
    }

    public static perspective(depth: float): Mat44 {
        return mat44([
            1.0f, 0.0f, 0.0f, 0.0f,
            0.0f, 1.0f, 0.0f, 0.0f,
            0.0f, 0.0f, 1.0f, 0.0f,
            0.0f, 0.0f, -1.0f / depth, 1.0f,
        ])
    }

    public static perspectiveFov(fov: float, near: float, far: float): Mat44 {
        const denomInv = (far - near)
        const halfAngle = fov * 0.5f;
        const cot = Math.cos(halfAngle) / Math.sin(halfAngle)
        return mat44([
            cot.toFloat(), 0.0f, 0.0f, 0.0f,
            0.0f, cot.toFloat(), 0.0f, 0.0f,
            0.0f, 0.0f, (far + near) * denomInv, 2 * far * near * denomInv,
            0.0f, 0.0f, -1.0f, 0.0f,
        ])
    }

    /**
     * Returns new matrix, made from Matrix33.
     *
     * @param matrix - 3x3 matrix
     * @returns the new instance of Matrix44
     *
     */
    public static makeFromMatrix33(matrix: Matrix33): Mat44{
        return mat44([
            matrix.a11, matrix.a12, 0.0f, matrix.a13,
            matrix.a21, matrix.a22, 0.0f, matrix.a23,
            0.0f,       0.0f,       1.0f, 0.0f,
            matrix.a31, matrix.a32, 0.0f, matrix.a33
        ])
    }

    /**
     * Returns new 3x3 matrix, made from this matrix by dropping the third row and the third column.
     *
     * @returns the new instance of Matrix33
     *
     */
    public asMatrix33(): Mat33{
        return mat33([
            this.a11, this.a12, this.a14,
            this.a21, this.a22, this.a24,
            this.a41, this.a42, this.a44
        ])
    }

    public copy(): Mat44 {
        return mat44([
            this.a11, this.a12, this.a13, this.a14,
            this.a21, this.a22, this.a23, this.a24,
            this.a31, this.a32, this.a33, this.a34,
            this.a41, this.a42, this.a43, this.a44
        ])
    }

    concat(matrix: Matrix44): Mat44 {
        const result: ValueArray<float> = [
            1.0f, 0.0f, 0.0f, 0.0f,
            0.0f, 1.0f, 0.0f, 0.0f,
            0.0f, 0.0f, 1.0f, 0.0f,
            0.0f, 0.0f, 0.0f, 1.0f,
        ]
        const current = this.toBuffer()
        const source = matrix.toBuffer()
        for (let row = 0; row < 4; row++) {
            for (let col = 0; col < 4; col++) {
                let num: float = 0
                for (let k = 0; k < 4; k++) {
                    num += current[row * 4 + k] * source[col + 4 * k]
                }
                result[row * 4 + col] = num
            }
        }
        this.a11 = result[0]
        this.a12 = result[1]
        this.a13 = result[2]
        this.a14 = result[3]
        this.a21 = result[4]
        this.a22 = result[5]
        this.a23 = result[6]
        this.a24 = result[7]
        this.a31 = result[8]
        this.a32 = result[9]
        this.a33 = result[10]
        this.a34 = result[11]
        this.a41 = result[12]
        this.a42 = result[13]
        this.a43 = result[14]
        this.a44 = result[15]
        return this
    }

    public scale(options: ScaleOptions): Mat44 {
        const scaled = mat44()
        scaled.a11 = options.x ?? 1.0f
        scaled.a22 = options.y ?? 1.0f
        scaled.a33 = options.z ?? 1.0f

        this.translate({
            x: -(options.pivotX ?? 0.0f) * (options.x ?? 1.0f) + (options.pivotX ?? 0.0f),
            y: -(options.pivotY ?? 0.0f) * (options.y ?? 1.0f) + (options.pivotY ?? 0.0f),
        }).concat(scaled)

        return this
    }

    public rotate(options: RotateOptions): Mat44 {
        const translationToPivot = mat44().translate({
            x: (options.pivotX ?? 0.0f),
            y: (options.pivotY ?? 0.0f),
            z: (options.pivotZ ?? 0.0f),
        })
        const translationToBack = mat44().translate({
            x: -(options.pivotX ?? 0.0f),
            y: -(options.pivotY ?? 0.0f),
            z: -(options.pivotZ ?? 0.0f),
        })

        let vec = new Point3(options.x ?? 0.0f, options.y ?? 0.0f, options.z ?? 0.0f)
        vec = normalize(vec)
        const rads = (options.angle ?? 0.0f) * Math.PI / 180f
        let c = Math.cos(rads)
        let s = Math.sin(rads)
        const tolerance = (1.0 / (1 << 12))
        if (Math.abs(s) <= tolerance) s = 0.0f
        if (Math.abs(c) <= tolerance) c = 0.0f
        let t = 1f - c
        const x = vec.x
        const y = vec.y
        const z = vec.z

        const rotation = mat44()
        rotation.a11 = (t * x * x + c).toFloat()
        rotation.a12 = (t * x * y - s * z).toFloat()
        rotation.a13 = (t * x * z + s * y).toFloat()
        rotation.a14 = (0).toFloat()
        rotation.a21 = (t * x * y + s * z).toFloat()
        rotation.a22 = (t * y * y + c).toFloat()
        rotation.a23 = (t * y * z - s * x).toFloat()
        rotation.a24 = (0).toFloat()
        rotation.a31 = (t * x * z - s * y).toFloat()
        rotation.a32 = (t * y * z + s * x).toFloat()
        rotation.a33 = (t * z * z + c).toFloat()
        rotation.a34 = (0).toFloat()
        rotation.a41 = (0).toFloat()
        rotation.a42 = (0).toFloat()
        rotation.a43 = (0).toFloat()
        rotation.a44 = (1).toFloat()

        this.concat(translationToPivot).concat(rotation).concat(translationToBack)

        return this
    }

    public translate(options: TranslateOptions): Mat44 {
        this.a14 = options.x ?? 0.0f
        this.a24 = options.y ?? 0.0f
        this.a34 = options.z ?? 0.0f
        return this
    }

    public invert(): Mat44 {
        const result: ValueArray<float> = new ValueArray<float>(16)

        let a00 = this.a11
        let a01 = this.a12
        let a02 = this.a13
        let a03 = this.a14
        let a10 = this.a21
        let a11 = this.a22
        let a12 = this.a23
        let a13 = this.a24
        let a20 = this.a31
        let a21 = this.a32
        let a22 = this.a33
        let a23 = this.a34
        let a30 = this.a41
        let a31 = this.a42
        let a32 = this.a43
        let a33 = this.a44

        let b00 = a00 * a11 - a01 * a10
        let b01 = a00 * a12 - a02 * a10
        let b02 = a00 * a13 - a03 * a10
        let b03 = a01 * a12 - a02 * a11
        let b04 = a01 * a13 - a03 * a11
        let b05 = a02 * a13 - a03 * a12
        let b06 = a20 * a31 - a21 * a30
        let b07 = a20 * a32 - a22 * a30
        let b08 = a20 * a33 - a23 * a30
        let b09 = a21 * a32 - a22 * a31
        let b10 = a21 * a33 - a23 * a31
        let b11 = a22 * a33 - a23 * a32

        let determinant = b00 * b11 - b01 * b10 + b02 * b09 + b03 * b08 - b04 * b07 + b05 * b06
        let invdet = 1.0 / determinant
        b00 = (b00 * invdet).toFloat()
        b01 = (b01 * invdet).toFloat()
        b02 = (b02 * invdet).toFloat()
        b03 = (b03 * invdet).toFloat()
        b04 = (b04 * invdet).toFloat()
        b05 = (b05 * invdet).toFloat()
        b06 = (b06 * invdet).toFloat()
        b07 = (b07 * invdet).toFloat()
        b08 = (b08 * invdet).toFloat()
        b09 = (b09 * invdet).toFloat()
        b10 = (b10 * invdet).toFloat()
        b11 = (b11 * invdet).toFloat()

        result[0]  = a11 * b11 - a12 * b10 + a13 * b09
        result[1]  = a02 * b10 - a01 * b11 - a03 * b09
        result[2]  = a31 * b05 - a32 * b04 + a33 * b03
        result[3]  = a22 * b04 - a21 * b05 - a23 * b03
        result[4]  = a12 * b08 - a10 * b11 - a13 * b07
        result[5]  = a00 * b11 - a02 * b08 + a03 * b07
        result[6]  = a32 * b02 - a30 * b05 - a33 * b01
        result[7]  = a20 * b05 - a22 * b02 + a23 * b01
        result[8]  = a10 * b10 - a11 * b08 + a13 * b06
        result[9]  = a01 * b08 - a00 * b10 - a03 * b06
        result[10] = a30 * b04 - a31 * b02 + a33 * b00
        result[11] = a21 * b02 - a20 * b04 - a23 * b00
        result[12] = a11 * b07 - a10 * b09 - a12 * b06
        result[13] = a00 * b09 - a01 * b07 + a02 * b06
        result[14] = a31 * b01 - a30 * b03 - a32 * b00
        result[15] = a20 * b03 - a21 * b01 + a22 * b00

        // If 1/det overflows to infinity (i.e. det is denormalized) or any of the inverted matrix
        // values is non-finite, return zero to indicate a non-invertible matrix.
        let prod = 0
        for (let i = 0; i < result.length; ++i) {
            prod = (prod.toFloat() * result[i]).toInt()
        }
        // At this point, prod will either be NaN or 0
        // if prod is NaN, this check will return false
        if (prod == 0) {
            this.a11 = result[0]
            this.a12 = result[1]
            this.a13 = result[2]
            this.a14 = result[3]
            this.a21 = result[4]
            this.a22 = result[5]
            this.a23 = result[6]
            this.a24 = result[7]
            this.a31 = result[8]
            this.a32 = result[9]
            this.a33 = result[10]
            this.a34 = result[11]
            this.a41 = result[12]
            this.a42 = result[13]
            this.a43 = result[14]
            this.a44 = result[15]
        }
        return this
    }

    public transpose(): Mat44 {
        const result: ValueArray<float> = new ValueArray<float>(16)

        result[0] = this.a11
        result[1] = this.a21
        result[2] = this.a31
        result[3] = this.a41
        result[4] = this.a12
        result[5] = this.a22
        result[6] = this.a32
        result[7] = this.a42
        result[8] = this.a13
        result[9] = this.a23
        result[10] = this.a33
        result[11] = this.a43
        result[12] = this.a14
        result[13] = this.a24
        result[14] = this.a34
        result[15] = this.a44

        this.a11 = result[0]
        this.a12 = result[1]
        this.a13 = result[2]
        this.a14 = result[3]
        this.a21 = result[4]
        this.a22 = result[5]
        this.a23 = result[6]
        this.a24 = result[7]
        this.a31 = result[8]
        this.a32 = result[9]
        this.a33 = result[10]
        this.a34 = result[11]
        this.a41 = result[12]
        this.a42 = result[13]
        this.a43 = result[14]
        this.a44 = result[15]

        return this
    }

    public skew(x?: float, y?: float): Mat44 {
        this.a12 += x ?? 0.0f
        this.a21 += y ?? 0.0f
        return this
    }

    toString(): string {
        return `[
    ${this.a11} ${this.a12} ${this.a13} ${this.a14}
    ${this.a21} ${this.a22} ${this.a23} ${this.a24}
    ${this.a31} ${this.a32} ${this.a33} ${this.a34}
    ${this.a41} ${this.a42} ${this.a43} ${this.a44}
        ]`
    }
}

export class Mat33 extends Matrix33 {
    constructor(array: ValueArray<float> = [
        1.0f, 0.0f, 0.0f,
        0.0f, 1.0f, 0.0f,
        0.0f, 0.0f, 1.0f
    ]) {
        super(array, 0)
    }

    public static identity(): Mat33 {
        return mat33()
    }

    static zero(): Mat33 {
        return new Mat33([0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f])
    }

    static makeTranslate(dx: float, dy: float): Mat33 {
        return new Mat33([
            1.0f, 0.0f, dx,
            0.0f, 1.0f, dy,
            0.0f, 0.0f, 1.0f
        ])
    }

    static makeScale(dx: float, dy: float = dx): Mat33 {
        return new Mat33([
            dx, 0.0f, 0.0f,
            0.0f, dy, 0.0f,
            0.0f, 0.0f, 1.0f
        ])
    }

    static makeRotate(degrees: float, pivotX?: float, pivotY?: float): Mat33 {
        let rads = degrees * Math.PI / 180f
        let cos = Math.cos(rads).toFloat()
        let sin = Math.sin(rads).toFloat()
        if (Math.abs(sin) <= tolerance) sin = 0.0f
        if (Math.abs(cos) <= tolerance) cos = 0.0f
        if (pivotX !== undefined && pivotY != undefined) {
            let dx = pivotX - pivotX * cos + pivotY * sin
            let dy = pivotY - pivotY * cos - pivotX * sin
            return new Mat33([cos, -sin, dx, sin, cos, dy, 0.0f, 0.0f, 1.0f])
        } else {
            return new Mat33([cos, -sin, 0.0f, sin, cos, 0.0f, 0.0f, 0.0f, 1.0f])
        }
    }

    static makeSkew(sx: float, sy: float): Mat33 {
        return new Mat33([1.0f, sx, 0.0f, sy, 1.0f, 0.0f, 0.0f, 0.0f, 1.0f])
    }

    makeConcat(rhs: Matrix33): Mat33 {
        return new Mat33([
            this.a11 * rhs.a11 + this.a12 * rhs.a21 + this.a13 * rhs.a31,
            this.a11 * rhs.a12 + this.a12 * rhs.a22 + this.a13 * rhs.a32,
            this.a11 * rhs.a13 + this.a12 * rhs.a23 + this.a13 * rhs.a33,
            this.a21 * rhs.a11 + this.a22 * rhs.a21 + this.a23 * rhs.a31,
            this.a21 * rhs.a12 + this.a22 * rhs.a22 + this.a23 * rhs.a32,
            this.a21 * rhs.a13 + this.a22 * rhs.a23 + this.a23 * rhs.a33,
            this.a31 * rhs.a11 + this.a32 * rhs.a21 + this.a33 * rhs.a31,
            this.a31 * rhs.a12 + this.a32 * rhs.a22 + this.a33 * rhs.a32,
            this.a31 * rhs.a13 + this.a32 * rhs.a23 + this.a33 * rhs.a33,
        ])
    }

    makeTranspose(): Mat33 {
        return new Mat33([
            this.a11, this.a21, this.a31,
            this.a12, this.a22, this.a32,
            this.a13, this.a23, this.a33
        ])
    }
    public copy(): Mat33 {
        return mat33([
            this.a11, this.a12, this.a13,
            this.a21, this.a22, this.a23,
            this.a31, this.a32, this.a33
        ])
    }

    toString(): string {
        return `[
    ${this.a11} ${this.a12} ${this.a13}
    ${this.a21} ${this.a22} ${this.a23}
    ${this.a31} ${this.a32} ${this.a33}
        ]`
    }
}