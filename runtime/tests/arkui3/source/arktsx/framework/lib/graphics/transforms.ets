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

import { ValueType } from "./corners"
import { Mat33, Mat44, mat44, RotateOptions, ScaleOptions, TranslateOptions } from "arktsx.graphics"

/**
 * Interface for various matrix transformations.
 */
export interface VisualTransform {
    /**
     * Applies implemented transformation. Returns [Mat44].
     * @param width Width of the rectangle.
     * @param height Height of the rectangle.
     */
    apply(width: float, height: float): Mat44
}

export class Matrix44Transform implements VisualTransform {
    matrix: Mat44
    constructor(matrix: Mat44) { this.matrix = matrix }
    apply(width: float, height: float): Mat44 {
        return this.matrix
    }
} 
/**
 * Implementation of transformation of the rotation matrix.
 */
export class RotateTransform implements VisualTransform {
    options: TransformRotateOptions
    private undefinedOrZero(value?: float): boolean {
        return (value === undefined || value === 0)
    }
    private isNonVector(): boolean {
        return (this.undefinedOrZero(this.options.x) &&
            this.undefinedOrZero(this.options.y) &&
            this.undefinedOrZero(this.options.z))
    }
    constructor(options: TransformRotateOptions) {
        this.options = options
        if (this.isNonVector()) {
            this.options.z = 1
        }
    }
    /**
     * Applies rotation transformation to the identity matrix.
     * @param width Width of the rectangle.
     * @param height Height of the rectangle.
     * @returns Rotated matrix, [Mat44]
     */
    apply(width: float, height: float): Mat44 {
        const pivotX: float = this.options.type === ValueType.Pct
            ? width / 100 * (this.options.pivotX ?? 50)
            : this.options.pivotX ?? (width / 2)
        const pivotY: float = this.options.type === ValueType.Pct
            ? height / 100 * (this.options.pivotY ?? 50)
            : this.options.pivotY ?? (height / 2)

        return mat44().rotate({
            angle: this.options.angle,
            x: this.options.x,
            y: this.options.y,
            z: this.options.z,
            pivotX: pivotX,
            pivotY: pivotY,
            pivotZ: this.options.pivotZ
        })
    }
}

/**
 * Implementation of transformation of the scaling matrix.
 */
export class ScaleTransform implements VisualTransform {
    options: TransformScaleOptions
    constructor(options: TransformScaleOptions) { this.options = options }
    /**
     * Applies scaling transformation to the identity matrix.
     * @param width Width of the rectangle.
     * @param height Height of the rectangle.
     * @returns Scaled matrix, [Mat44]
     */
    apply(width: float, height: float): Mat44 {
        const translateX: float = this.options.type === ValueType.Pct
            ? width / 100 * (this.options.pivotX ?? 50)
            : this.options.pivotX ?? (width / 2)
        const translateY: float = this.options.type === ValueType.Pct
            ? height / 100 * (this.options.pivotY ?? 50)
            : this.options.pivotY ?? (height / 2)

        const scaleX: float = this.options.x ?? 1
        const scaleY: float = this.options.y ?? scaleX
        const scaleZ: float = this.options.z ?? 1
        return mat44().scale({
            x: scaleX,
            y: scaleY,
            z: scaleZ,
            pivotX: translateX,
            pivotY: translateY,
            pivotZ: this.options.pivotZ
        })
    }
}

/**
 * Implementation of transformation of the translation matrix.
 */
export class TranslateTransform implements VisualTransform {
    options: TransformTranslateOptions
    constructor(options: TransformTranslateOptions) { this.options = options }
    /**
     * Applies translation transformation to the identity matrix.
     * @param width Width of the rectangle.
     * @param height Height of the rectangle.
     * @returns Translated matrix, [Mat44]
     */
    apply(width: float, height: float): Mat44 {
        return mat44().translate(this.options)
    }
}

/**
 * Build matrix transformations.
 * @returns instance of the [VisualTransforms].
 */
export function transforms(transforms?: VisualTransform[]): VisualTransforms {
    return new VisualTransforms(transforms)
}

/**
 * Rotate transformation options.
 */
export interface TransformRotateOptions extends RotateOptions {
    // @SuppressWarnings("optional-interface-property")
    type?: ValueType,
}

/**
 * @param options - a set of options to copy
 * @returns another instance with all copied properties
 */
export function copyTransformRotateOptions(options?: TransformRotateOptions): TransformRotateOptions | undefined {
    return options === undefined ? undefined : {
        type: options.type,
        x: options.x,
        y: options.y,
        z: options.z,
        pivotX: options.x,
        pivotY: options.y,
        pivotZ: options.z,
    } as TransformRotateOptions
}

/**
 * Makes [VisualTransforms] with rotate transformation at the specified angle.
 */
export function rotateAt(value: float): VisualTransforms {
    return transforms().rotateAt(value)
}
/**
 * Makes [VisualTransforms] with rotate transformation with specified options.
 */
export function rotate(options: TransformRotateOptions): VisualTransforms {
    return transforms().rotate(options)
}

/**
 * Scale transformation options.
 */
export interface TransformScaleOptions extends ScaleOptions {
    // @SuppressWarnings("optional-interface-property")
    type?: ValueType,
}

/**
 * @param options - a set of options to copy
 * @returns another instance with all copied properties
 */
export function copyTransformScaleOptions(options?: TransformScaleOptions): TransformScaleOptions | undefined {
    return options === undefined ? undefined : {
        type: options.type,
        x: options.x,
        y: options.y,
        z: options.z,
        pivotX: options.x,
        pivotY: options.y,
        pivotZ: options.z,
    } as TransformScaleOptions
}

/**
 * Makes [VisualTransforms] with scale transformation horizontally and/or vertically.
 */
export function scaleAt(x: float, y?: float): VisualTransforms {
    return transforms().scaleAt(x, y)
}
/**
 * Makes [VisualTransforms] with scale transformation with specified options.
 */
export function scale(options: TransformScaleOptions): VisualTransforms {
    return transforms().scale(options)
}

/**
 * Translate transformation options.
 */
export interface TransformTranslateOptions extends TranslateOptions {}

/**
 * @param options - a set of options to copy
 * @returns another instance with all copied properties
 */
export function copyTransformTranslateOptions(options?: TransformTranslateOptions): TransformTranslateOptions | undefined {
    return options === undefined ? undefined : {
        x: options.x,
        y: options.y,
        z: options.z,
    } as TransformTranslateOptions
}

/**
 * Makes [VisualTransforms] with translate transformation at specified x and y.
 */
export function translateAt(x: float, y?: float, z?: float): VisualTransforms {
    return transforms().translateAt(x, y, z)
}
/**
 * Makes [VisualTransforms] with translate transformation with specified options.
 */
export function translate(options: TransformTranslateOptions): VisualTransforms {
    return transforms().translate(options)
}

/**
 * Makes [VisualTransforms] with matrix 4x4 transformation.
 */
export function matrix(value: Mat44): VisualTransforms {
    return transforms().matrix(value)
}

/**
 * Class for composing transforms into the matrix which will be applied to canvas.
 */
export class VisualTransforms {
    private _cachedMatrix44?: Mat44
    private _cachedMatrix33?: Mat33
    clearCache(): void {
        this._cachedMatrix44 = undefined
        this._cachedMatrix33 = undefined
    }

    /**
     * Gets the resulting transformation matrix as 4x4.
     */
    get matrix44(): Mat44 | undefined {
        if (this._cachedMatrix44)
        return this._cachedMatrix44
    }

    /**
     * Gets the resulting transformation matrix as 3x3.
     */
    get matrix33(): Mat33 | undefined {
        return this._cachedMatrix33
    }

    /**
     * Makes instance of [VisualTransform] to composing transforms.
     * @param transforms array of [VisualTransform]
     */
    constructor(transforms?: VisualTransform[]) {
        if (transforms) {
            this.transforms = transforms.slice()
        }
    }

    private _transforms: VisualTransform[] = []
    /** @internal */
    set transforms(value: VisualTransform[]) {
        this._transforms = value.slice()
    }
    /** @internal */
    get transforms(): VisualTransform[] {
        return this._transforms.slice()
    }

    /**
     * Checks if VisualTransforms does not contain transforms to apply.
     * @returns [true] if VisualTransforms does not contain any transforms to apply, otherwise [false]
     */
    isEmpty(): boolean {
        return this._transforms.length === 0
    }

    /**
     * Checks if VisualTransforms contains transforms to apply.
     * @returns [true] if VisualFilters transforms filters to apply, otherwise [false]
     */
    isNotEmpty(): boolean {
        return !this.isEmpty()
    }

    /**
     * Adds rotate transform with the specified angle.
     * @param value rotation angle in degrees
     * @returns current [VisualTransforms] instance.
     */
    rotateAt(value: float): VisualTransforms {
        this._transforms.push(new RotateTransform({ angle: value }))
        return this
    }
    /**
     * Adds rotate transform with the specified options.
     * @param value rotation options
     * @returns current [VisualTransforms] instance.
     */
    rotate(value: TransformRotateOptions): VisualTransforms {
        this._transforms.push(new RotateTransform(value))
        return this
    }

    /**
     * Adds scale transform with the specified x and y.
     * @param x scale coefficient by x axis
     * @param y scale coefficient by y axis
     * @returns current [VisualTransforms] instance.
     */
    scaleAt(x: float, y?: float, z?: float): VisualTransforms {
        this._transforms.push(new ScaleTransform({ x: x, y: y, z: z }))
        return this
    }
    /**
     * Adds scale transform with the specified options.
     * @param value scaling options
     * @returns current [VisualTransforms] instance.
     */
    scale(value: TransformScaleOptions): VisualTransforms {
        this._transforms.push(new ScaleTransform(value))
        return this
    }

    /**
     * Adds translate transform with the specified x and y.
     * @param x offset by x axis
     * @param y offset by y axis
     * @returns current [VisualTransforms] instance.
     */
    translateAt(x: float, y?: float, z?: float): VisualTransforms {
        this._transforms.push(new TranslateTransform({ x: x, y: y, z: z }))
        return this
    }
    /**
     * Adds translate transform with the specified options.
     * @param value translating options
     * @returns current [VisualTransforms] instance.
     */
    translate(value: TransformTranslateOptions): VisualTransforms {
        this._transforms.push(new TranslateTransform(value))
        return this
    }

    matrix(value: Mat44): VisualTransforms {
        this._transforms.push(new Matrix44Transform(value))
        return this
    }

    /** @internal */
    compose(width: float, height: float): void {
        if (this._cachedMatrix44 === undefined) {
            let matrix = mat44()
            for (const transform of this._transforms.slice()) {
                matrix = matrix.concat(transform.apply(width, height))
            }
            this._cachedMatrix44 = matrix
            this._cachedMatrix33 = matrix.asMatrix33()
        }
    }
}