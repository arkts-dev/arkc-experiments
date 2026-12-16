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

import { clamp } from '../utils'
import { Color } from "./color"
import { ColorFilter, ImageFilter, InversionMode, IRect, Paint, TileMode } from "arktsx.graphics"

function identityImageFilter(): ImageFilter {
    return ImageFilter.makeArithmetic(0.0f, 0.0f, 0.0f, 0.0f, false, undefined, undefined, new IRect(0, 0, Int.MAX_VALUE, Int.MAX_VALUE))
}

export enum FilterType {
    Opacity,
    Grayscale,
    Brightness,
    Saturate,
    Contrast,
    Invert,
    Sepia,
    ColorBlend,
    HueRotate,
    Blur
}


export interface VisualFilterType {
    /**
     * Applies the transparency effect to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    opacity?: number
    /**
     * Converts the content colors to grayscale.
     */
    // @SuppressWarnings("optional-interface-property")
    grayscale?: number
    /**
     * Inverts the content colors.
     */
    // @SuppressWarnings("optional-interface-property")
    invert?: number
    /**
     * Applies a brightness to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    brightness?: number
    /**
     * Applies the saturation effect to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    saturate?: number
    /**
     * Applies the contrast effect to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    contrast?: number
    /**
     * Converts the content colors to sepia.
     */
    // @SuppressWarnings("optional-interface-property")
    sepia?: number
    /**
     * Applies the color blend effect to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    colorBlend?: Color
    /**
     * Applies the hue rotation effect to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    hueRotate?: number
    /**
     * Applies the content blur effect to the current component.
     */
    // @SuppressWarnings("optional-interface-property")
    blur?: number
}

function visualFilterInfo(value: number | Color, id: FilterType) {
    return new VisualFilterInfo(value, id)
}

export class VisualFilterInfo {
    public value: number | Color
    public id: FilterType
    constructor(value: number | Color, id: FilterType) {
        this.value = value
        this.id = id
    }
}

/**
 * Builds color filter.
 * @param partial specifies filters for applying in the basic order.
 * @returns instance of the [VisualFilter].
 */
export function filters(partial?: VisualFilterType): VisualFilters {
    // @SuppressWarnings("implicit-truthiness")
    if (partial) {
        return VisualFilters.parse(partial)
    }
    return new VisualFilters()
}

/**
 * Makes VisualFilters with opacity effect.
 * @param value opacity ratio, 0.0 - makes the content completely transparent
 * and 1.0 leaves the content unchanged. Default value is 1.0.
 * @returns instance of the [VisualFilters] with the opacity effect.
 */
export function opacity(value: number): VisualFilters {
    return filters().opacity(value)
}

/**
 * Makes VisualFilters with grayscale effect.
 * @param value grayscale ratio, 1.0 - makes the content completely grayscale
 * and 0.0 leaves the content unchanged. Default value is 0.0.
 * @returns instance of the [VisualFilters] with the grayscale effect.
 */
export function grayscale(value: number): VisualFilters {
    return filters().grayscale(value)
}

/**
 * Makes VisualFilters with brightness effect.
 * @param value brightness ratio, values lower than 1.0 - makes the content darker,
 * 1.0 leaves the content unchanged
 * and values higher than 1.0 makes content brighter. Default value is 1.0
 * @returns instance of the [VisualFilters] with the brightness effect.
 */
export function brightness(value: number): VisualFilters {
    return filters().brightness(value)
}

/**
 * Makes VisualFilters with saturate effect.
 * @param value saturate ratio, values lower than 1.0 - makes the content less saturate,
 * 1.0 leaves the content unchanged
 * and values higher than 1.0 makes content more saturate. Default value is 1.0.
 * @returns instance of the [VisualFilters] with the saturate effect.
 */
export function saturate(value: number): VisualFilters {
    return filters().saturate(value)
}

/**
 * Makes VisualFilters with contrast effect.
 * @param value contrast ratio, values lower than 1.0 - makes the content less contrast,
 * 1.0 leaves the content unchanged
 * and values higher than 1.0 makes content more contrast. Default value is 1.0.
 * @returns instance of the [VisualFilters] with the contrast effect.
*/
export function contrast(value: number): VisualFilters {
    return filters().contrast(value)
}

/**
 * Makes VisualFilters with invert effect.
 * @param value invert ratio, 1.0 - makes the content colors completely inverted
 * and 0.0 leaves the content unchanged. Default value is 0.0.
 * @returns instance of the [VisualFilters] with the invert effect.
 */
export function invert(value: number): VisualFilters {
    return filters().invert(value)
}

/**
 * Makes VisualFilters with sepia effect.
 * @param value sepia ratio, 1.0 - makes the content colors completely sepia
 * and 0.0 leaves the content unchanged. Default value is 0.0.
 * @returns instance of the [VisualFilters] with the sepia effect.
 */
export function sepia(value: number): VisualFilters {
    return filters().sepia(value)
}

/**
 * Makes VisualFilters with colorBlend effect.
 * @param value the color that will be blended with the content.
 * @returns instance of the [VisualFilters] with the colorBlend effect.
 */
export function colorBlend(value: Color): VisualFilters {
    return filters().colorBlend(value)
}

/**
 * Makes VisualFilters with hue rotation effect.
 * @param value the angle value defines the number of degrees
 * around the hue color circle at which the input samples will be adjusted.
 * @returns instance of the [VisualFilters] with the hue rotation effect.
 */
export function hueRotate(value: number): VisualFilters {
    return filters().hueRotate(value)
}

/**
 * Makes VisualFilters with blur effect.
 * @param value the angle value defines the number of degrees
 * around the hue color circle at which the input samples will be adjusted.
 * @returns instance of the [VisualFilters] with the blur effect.
 */
export function blur(value: number): VisualFilters {
    return filters().blur(value)
}

/**
 * Class for composing filters to be applied in the basic order or custom order.
 */
export class VisualFilters {
    private _cachedPaint?: Paint

    /**
     * Compose filters in the basic order.
     * @param value specifies filters for applying in the basic order.
     * @returns instance of the [VisualFilters].
     */
    static parse(value: VisualFilterType): VisualFilters {
        const filters = new VisualFilters()
        if (value.blur != undefined) {
            filters.blur(value.blur!)
        }
        if (value.hueRotate != undefined) {
            filters.hueRotate(value.hueRotate!)
        }
        if (value.saturate != undefined) {
            filters.saturate(value.saturate!)
        }
        if (value.contrast != undefined) {
            filters.contrast(value.contrast!)
        }
        if (value.brightness != undefined) {
            filters.brightness(value.brightness!)
        }
        if (value.invert != undefined) {
            filters.invert(value.invert!)
        }
        if (value.grayscale != undefined) {
            filters.grayscale(value.grayscale!)
        }
        if (value.sepia != undefined) {
            filters.sepia(value.sepia!)
        }
        if (value.colorBlend != undefined) {
            filters.colorBlend(value.colorBlend!)
        }
        if (value.opacity != undefined) {
            filters.opacity(value.opacity!)
        }
        return filters
    }

    private _colorFiltersInfo: VisualFilterInfo[] = []
    /** @internal */
    set colorFiltersInfo(value: VisualFilterInfo[]) {
        this._colorFiltersInfo = value.slice()
    }
    /** @internal */
    get colorFiltersInfo(): VisualFilterInfo[] {
        return this._colorFiltersInfo.slice()
    }

    private _imageFiltersInfo: VisualFilterInfo[] = []
    /** @internal */
    set imageFiltersInfo(value: VisualFilterInfo[]) {
        this._imageFiltersInfo = value.slice()
    }
    /** @internal */
    get imageFiltersInfo(): VisualFilterInfo[] {
        return this._imageFiltersInfo.slice()
    }

    private _glass: boolean = false
    get isGlass(): boolean {
        return this._glass
    }
    glass(value: boolean = true): VisualFilters {
        this._glass = value
        return this
    }

    /**
     * Adds the transparency effect to the current color filter.
     * @param value opacity ratio, 0.0 - makes the content completely transparent
     * and 1.0 leaves the content unchanged. Default value is 1.0.
     * Values >= 1.0 are treated as identity and not appended.
     * @returns instance of the [VisualFilters] with the opacity effect.
     */
    opacity(value: number): this {
        if (value < 1) {
            this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Opacity))
        }
        return this
    }

    /**
     * Adds the grayscale effect to the current color filter.
     * @param value grayscale ratio, 1.0 - makes the content completely grayscale
     * and 0.0 leaves the content unchanged. Default value is 0.0.
     * @returns instance of the [VisualFilters] with the grayscale effect.
     */
    grayscale(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Grayscale))
        return this
    }

    /**
     * Adds the brightness effect to the current color filter.
     * @param value brightness ratio, values lower than 1.0 - makes the content darker,
     * 1.0 leaves the content unchanged
     * and values higher than 1.0 makes content brighter. Default value is 1.0.
     * @returns instance of the [VisualFilters] with the brightness effect.
     */
    brightness(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Brightness))
        return this
    }

    /**
     * Adds the saturate effect to the current color filter.
     * @param value saturate ratio, values lower than 1.0 - makes the content less saturate,
     * 1.0 leaves the content unchanged
     * and values higher than 1.0 makes content more saturate. Default value is 1.0.
     * @returns instance of the [VisualFilters] with the saturate effect.
     */
    saturate(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Saturate))
        return this
    }

    /**
     * Adds the contrast effect to the current color filter.
     * @param value contrast ratio, values lower than 1.0 - makes the content less contrast,
     * 1.0 leaves the content unchanged
     * and values higher than 1.0 makes content more contrast. Default value is 1.0.
     * @returns instance of the [VisualFilters] with the contrast effect.
     */
    contrast(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Contrast))
        return this
    }

    /**
     * Adds the invert effect to the current color filter.
     * @param value invert ratio, 1.0 - makes the content colors completely inverted
     * and 0.0 leaves the content unchanged. Default value is 0.0.
     * @returns instance of the [VisualFilters] with the invert effect.
     */
    invert(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Invert))
        return this
    }

    /**
     * Adds the sepia effect to the current color filter.
     * @param value sepia ratio, 1.0 - makes the content colors completely sepia
     * and 0.0 leaves the content unchanged. Default value is 0.0.
     * @returns instance of the [VisualFilters] with the sepia effect.
     */
    sepia(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.Sepia))
        return this
    }

    /**
     * Adds the color blending effect to the current color filter.
     * @param value the color that will be blended with the content.
     * @returns instance of the [VisualFilters] with the color blending effect.
     */
    colorBlend(value: Color): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.ColorBlend))
        return this
    }

    /**
     * Adds the hue rotation effect to the current color filter.
     * @param value the angle value defines the number of degrees
     * around the hue color circle at which the input samples will be adjusted.
     * @returns instance of the [VisualFilters] with the hue rotation effect.
     */
    hueRotate(value: number): this {
        this._colorFiltersInfo.push(visualFilterInfo(value, FilterType.HueRotate))
        return this
    }

    /**
     * Adds the blur effect to the current color filter.
     * @param value the blur radius.
     * @returns instance of the [VisualFilters] with the blur effect.
     */
    blur(value: number): this {
        this._imageFiltersInfo.push(visualFilterInfo(value, FilterType.Blur))
        return this
    }

    /** @internal */
    compose(): Paint | undefined {
        if (this._cachedPaint) {
            return this._cachedPaint
        }

        // get color filters
        let colorFilters: ColorFilter[] = []
        if (this._colorFiltersInfo.length > 0) {
            let filter: ColorFilter | undefined
            for (const filterInfo of this._colorFiltersInfo.slice()) {
                // @SuppressWarnings("non-exhaustive-switch")
                switch (filterInfo.id) {
                    case FilterType.Opacity: {
                        filter = opacityColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.Grayscale: {
                        filter = grayscaleColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.Brightness: {
                        filter = brightnessColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.Saturate: {
                        filter = saturateColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.Contrast: {
                        filter = contrastColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.Invert: {
                        filter = invertColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.Sepia: {
                        filter = sepiaColorFilter(filterInfo.value as number)
                        break
                    }
                    case FilterType.ColorBlend: {
                        filter = blendColorFilter(filterInfo.value as Color)
                        break
                    }
                    case FilterType.HueRotate: {
                        filter = hueRotateColorFilter(filterInfo.value as number)
                        break
                    }
                }
                if (filter) colorFilters.push(filter)
            }
        }

        let composedColorFilter: ColorFilter | undefined = undefined
        if (colorFilters.length > 0) {
            const filters = colorFilters.slice()
            composedColorFilter = filters.shift()!
            for (let i = 0; i < filters.length; i++) {
                const filter = filters[i]
                let merged = ColorFilter.makeComposed(composedColorFilter!, filter)
                composedColorFilter = merged ?? composedColorFilter
            }
        }

        // get image filters
        let imageFilters: ImageFilter[] = []
        if (this._imageFiltersInfo.length > 0) {
            let filter: ImageFilter | undefined
            for (const filterInfo of this._imageFiltersInfo.slice()) {
                // @SuppressWarnings("non-exhaustive-switch")
                switch (filterInfo.id) {
                    case FilterType.Blur: {
                        filter = blurColorFilter(filterInfo.value as number)
                        break
                    }
                }
                if (filter) imageFilters.push(filter)
            }
        }

        let composedImageFilter: ImageFilter | undefined = undefined
        if (imageFilters.length > 0) {
            const filters = imageFilters.slice()
            composedImageFilter = filters.shift()!
            for (const filter of filters) {
                let merged = ImageFilter.makeCompose(composedImageFilter!, filter)
                composedImageFilter = merged
            }
        }

        // composed color and image filters
        // @SuppressWarnings("implicit-truthiness")
        if (composedColorFilter != undefined || composedImageFilter) {
            this._cachedPaint = Paint.make()
            this._cachedPaint!.colorFilter = composedColorFilter
            this._cachedPaint!.imageFilter = composedImageFilter
        }

        return this._cachedPaint
    }

    /** @internal */
    clearCache(): void {
        this._cachedPaint = undefined
    }

    /**
     * Checks if VisualFilter does not contain filters to apply.
     * @returns [true] if VisualFilters does not contain any filter to apply, otherwise [false]
     */
    isEmpty(): boolean {
        return this._imageFiltersInfo.length == 0
            && this._colorFiltersInfo.length == 0
    }

    /**
     * Checks if VisualFilter contains filters to apply.
     * @returns [true] if VisualFilters contains filters to apply, otherwise [false]
     */
    isNotEmpty(): boolean {
        return !this.isEmpty()
    }

    toString(): string {
        let result: string[] = []
        for (const filter of this._colorFiltersInfo.slice()) {
            // @SuppressWarnings("non-exhaustive-switch")
            switch (filter.id) {
                case FilterType.Opacity: {
                    result.push(`opacity: ${filter.value as number}`)
                    break
                }
                case FilterType.Grayscale: {
                    result.push(`grayscale: ${filter.value as number}`)
                    break
                }
                case FilterType.Brightness: {
                    result.push(`brightness: ${filter.value as number}`)
                    break
                }
                case FilterType.Saturate: {
                    result.push(`saturate: ${filter.value as number}`)
                    break
                }
                case FilterType.Contrast: {
                    result.push(`contrast: ${filter.value as number}`)
                    break
                }
                case FilterType.Invert: {
                    result.push(`invert: ${filter.value as number}`)
                    break
                }
                case FilterType.Sepia: {
                    result.push(`sepia: ${filter.value as number}`)
                    break
                }
                case FilterType.ColorBlend: {
                    result.push(`colorBlend: ${(filter.value as Color).toString()}`)
                    break
                }
                case FilterType.HueRotate: {
                    result.push(`hueRotate: ${filter.value as number}`)
                    break
                }
            }
        }
        for (const filter of this._imageFiltersInfo.slice()) {
            // @SuppressWarnings("non-exhaustive-switch")
            switch (filter.id) {
                case FilterType.Blur: {
                    result.push(`blur: ${filter.value as number}`)
                    break
                }
            }
        }
        return result.join("\n")
    }
}

function opacityColorFilter(value: number): ColorFilter | undefined {
    if (value < 1) {
        value = clamp(value, 0, 1)
        return ColorFilter.makeMatrix(new Float32Array(
            [
                1.00, 0.00, 0.00,    0.00, 0.00, // r
                0.00, 1.00, 0.00,    0.00, 0.00, // g
                0.00, 0.00, 1.00,    0.00, 0.00, // b
                0.00, 0.00, 0.00,   value, 0.00, // a
            ]
        ).buffer)
    }
    return undefined
}

function grayscaleColorFilter(value: number): ColorFilter | undefined {
    if (value >= 0) {
        value = clamp(value, 0, 1)
        const d = 1 - value
        const r = 0.2126 * value
        const g = 0.7152 * value
        const b = 0.0722 * value
        return ColorFilter.makeMatrix(new Float32Array(
            [
                r + d,     g,     b,   0.00, 0.00, // r
                    r, g + d,     b,   0.00, 0.00, // g
                    r,     g, b + d,   0.00, 0.00, // b
                 0.00,  0.00,  0.00,   1.00, 0.00, // a
            ]
        ).buffer)
    }
    return undefined
}

function brightnessColorFilter(value: number): ColorFilter | undefined {
    value = Math.max(value, 0)
    return ColorFilter.makeMatrix(new Float32Array(
        [
            value,  0.00,   0.00,   0.00, 0.00, // r
             0.00, value,   0.00,   0.00, 0.00, // g
             0.00,   0.00, value,   0.00, 0.00, // b
             0.00,   0.00,  0.00,   1.00, 0.00, // a
        ]
    ).buffer)
}

function saturateColorFilter(value: number): ColorFilter | undefined {
    value = Math.max(value, 0)
    return ColorFilter.makeMatrix(new Float32Array(
        [
            0.213 + (0.787 * value), 0.715 - (0.715 * value), 0.072 - (0.072 * value),   0.00, 0.00, // r
            0.213 - (0.213 * value), 0.715 + (0.285 * value), 0.072 - (0.072 * value),   0.00, 0.00, // g
            0.213 - (0.213 * value), 0.715 - (0.715 * value), 0.072 + (0.928 * value),   0.00, 0.00, // b
                               0.00,                    0.00,                    0.00,   1.00, 0.00, // a
        ]
    ).buffer)
}

function contrastColorFilter(value: number): ColorFilter | undefined {
    value = clamp((value - 1), -1, 1)
    return ColorFilter.makeHighContrast(false, InversionMode.NO, value.toFloat())
}


function invertColorFilter(value: number): ColorFilter | undefined {
    let addition = clamp(value, 0, 1)
    let multiplier = 1 - 2 * addition
    return ColorFilter.makeMatrix(new Float32Array(
        [
            multiplier,       0.00,       0.00,   0.00, addition, // r
                  0.00, multiplier,       0.00,   0.00, addition, // g
                  0.00,       0.00, multiplier,   0.00, addition, // b
                  0.00,       0.00,       0.00,   1.00,     0.00, // a
        ]
    ).buffer)
}

function sepiaColorFilter(value: number): ColorFilter | undefined {
    value = 1 - clamp(value, 0, 1)
    return ColorFilter.makeMatrix(new Float32Array(
        [
            0.393 + (0.607 * value), 0.769 - (0.769 * value), 0.189 - (0.189 * value),   0.00, 0.00, // r
            0.349 - (0.349 * value), 0.686 + (0.314 * value), 0.168 - (0.168 * value),   0.00, 0.00, // g
            0.272 - (0.272 * value), 0.534 - (0.534 * value), 0.131 + (0.869 * value),   0.00, 0.00, // b
                               0.00,                    0.00,                    0.00,   1.00, 0.00, // a
        ]
    ).buffer)
}

function blendColorFilter(color: Color): ColorFilter | undefined {
    const r = color.red / 255.0
    const g = color.green / 255.0
    const b = color.blue / 255.0
    // TODO: For some reason if alpha is used then color filter will be applied to entire common canvas
    // const a = color.alpha / 255.0
    return ColorFilter.makeMatrix(new Float32Array(
        [
            1.00, 0.00, 0.00, 0.00, r, // r
            0.00, 1.00, 0.00, 0.00, g, // g
            0.00, 0.00, 1.00, 0.00, b, // b
            0.00, 0.00, 0.00, 1.00, 0, // a
        ]
    ).buffer)
}

function blurColorFilter(value: number): ImageFilter | undefined {
    if (value < 0.0001) return undefined
    return ImageFilter.makeBlur(
        value.toFloat(),
        value.toFloat(),
        TileMode.CLAMP,
        undefined,
        undefined
    )
}

function hueRotateColorFilter(value: number): ColorFilter | undefined {
    if (value % 360 == 0) {
        return undefined
    }
    value = value * (Math.PI / 180.0)
    const cosVal = Math.cos(value)
    const sinVal = Math.sin(value)
    const lumR = 0.213
    const lumG = 0.715
    const lumB = 0.072
    return ColorFilter.makeMatrix(new Float32Array(
        [
            lumR + cosVal * (1 - lumR) + sinVal * (-lumR), lumG + cosVal * (-lumG) + sinVal * (-lumG), lumB + cosVal * (-lumB) + sinVal * (1 - lumB), 0, 0, // r
            lumR + cosVal * (-lumR) + sinVal * (0.143), lumG + cosVal * (1 - lumG) + sinVal * (0.140), lumB + cosVal * (-lumB) + sinVal * (-0.283), 0, 0, // g
            lumR + cosVal * (-lumR) + sinVal * (-(1 - lumR)), lumG + cosVal * (-lumG) + sinVal * (lumG), lumB + cosVal * (1 - lumB) + sinVal * (lumB), 0, 0, // b
            0, 0, 0, 1, 0, // a
        ]).buffer
    )
}
