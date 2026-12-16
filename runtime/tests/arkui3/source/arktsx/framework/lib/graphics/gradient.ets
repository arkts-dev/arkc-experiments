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

import { Paint, Rectangle, Shader, GradientStyle, FilterTileMode, Matrix33 } from 'arktsx.graphics'
import { clamp } from '../utils'
import { Color } from './color'

/**
 * A gradient applicable to a Paint in a rectangle.
 */
export interface Gradient {
    applyToPaint(paint: Paint, rect: Rectangle): void
    /** True when every colour stop is fully opaque (alpha 0xFF). */
    isOpaque(): boolean
    close(): void
}

function one(): Matrix33 {
    return Matrix33.create(
        1.0f, 0.0f, 0.0f,
        0.0f, 1.0f, 0.0f,
        0.0f, 0.0f, 1.0f
    )
}

const DEFAULT_GRADIENT_STYLE = new GradientStyle(FilterTileMode.CLAMP, false, one())
const DEFAULT_REPEATING_GRADIENT_STYLE = new GradientStyle(FilterTileMode.REPEAT, false, one())

/** @internal */
export abstract class GradientBase implements Gradient {
    protected colors: Int32Array
    protected positions?: Float32Array
    protected gradientSize: number = 1.0
    protected x: number = 0
    protected y: number = 0
    protected width: number = 0
    protected height: number = 0

    private shader?: Shader
    protected repeating: boolean

    constructor(colors: Color[], colorStops?: number[], repeating: boolean = false) {
        this.repeating = repeating
        this.colors = flattenColors(colors)
        this.positions = makeColorStops(colorStops)

        // @SuppressWarnings("implicit-truthiness")
        if (repeating && this.positions) {
            let size: number = 0
            for (let i = 0; i < this.positions!.length; i++) {
                let pos = this.positions![i]
                if (pos > size) {
                    size = pos
                }
            }

            if (size > 0) {
                this.gradientSize = size
                for (let i = 0; i < this.positions!.length; i++) {
                    this.positions![i] /= size
                }
            }
        }
    }

    public applyToPaint(paint: Paint, rect: Rectangle): void {
        paint.shader = this.makeShader(rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top)
        paint.color = Color.Black.value // Prevent color blending
    }

    public isOpaque(): boolean {
        for (let i = 0; i < this.colors.length; i++) {
            if (((this.colors[i].toLong() >> 24) & 0xFF) != 0xFF) {
                return false
            }
        }
        return true
    }

    public close(): void {
        this.shader?.close()
        this.shader = undefined
    }

    private makeShader(x: number, y: number, width: number, height: number) {
        if (!this.shader || this.willChange(x, y, width, height)) {
            this.x = x
            this.y = y
            this.width = width
            this.height = height
            this.shader?.close()
            this.shader = this.buildShader()
        }

        return this.shader!
    }

    protected willChange(x: number, y: number, width: number, height: number): boolean {
        return this.x !== x || this.y !== y || this.width !== width || this.height !== height
    }

    protected get defaultGradientStyle(): GradientStyle {
        return this.repeating ? DEFAULT_REPEATING_GRADIENT_STYLE : DEFAULT_GRADIENT_STYLE
    }

    protected abstract buildShader(): Shader;
}

function flattenColors(colors: Color[]): Int32Array {
    let array = new Int32Array(colors.length)
    for (let i = 0; i < colors.length; i++) {
        array[i] = colors[i].value
    }

    return array
}

function makeColorStops(colorStops?: number[]): Float32Array | undefined {
    if (!colorStops || colorStops.length === 0) return undefined

    let result = new Float32Array(colorStops.length);
    for (let i = 0; i < colorStops.length; i++) {
        result[i] = clamp(colorStops[i], 0, 1).toFloat()
    }

    return result
}
