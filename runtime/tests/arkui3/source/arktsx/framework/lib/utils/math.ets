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

/**
 * Computes the linear interpolation between `source` and `target` based on `weight`.
 *
 * @param weight - interpolation factor in the range [0..1]
 * @param source - a value corresponding to weight 0
 * @param target - a value corresponding to weight 1
 * @returns interpolated value
 */
export function lerp(weight: number, source: number, target: number): number {
    return weight === 0.0 ? source : weight === 1.0 ? target : (source * (1.0 - weight) + target * weight)
}
export function lerpInt(weight: number, source: int, target: int): int {
    return weight === 0.0 ? source : weight === 1.0 ? target : Double.toInt(source * (1.0 - weight) + target * weight)
}

/**
 * Clamps a {@link value} within the specified range.
 *
 * @param value - a value to clamp
 * @param min - the lower boundary of the range
 * @param max - the upper boundary of the range
 * @returns `min` if `value` is less than `min`,
 *          `max` if `value` is greater than `max`,
 *          `value` otherwise
 */
export function clamp(value: number, min: number, max: number): number {
    return value <= min ? min : value >= max ? max : value
}
export function clampInt(value: int, min: int, max: int): int {
    return value <= min ? min : value >= max ? max : value
}

/**
 * Computes the smoothstep function — a smooth transition from 0 to 1
 * between {@link edge0} and {@link edge1}.
 *
 * @param edge0 - a value corresponding to result 0
 * @param edge1 - a value corresponding to result 1
 * @param value - a value to interpolate
 * @returns `0` if `value` is less than or equal to `edge0`,
 *          `1` if `value` is greater than or equal to `edge1`,
 *          a smoothly interpolated value otherwise
 */
export function smoothstep(edge0: number, edge1: number, value: number): number {
    const weight = clamp((value - edge0) / (edge1 - edge0), 0.0, 1.0)
    return weight * weight * (3.0 - 2.0 * weight)
}

/**
 * Calculates the difference between the argument and
 * the largest (closest to positive infinity) integer value
 * that is less than or equal to the argument.
 *
 * @param value a floating-point value to process
 * @returns a floor modulus of the given value in the range [0..1)
 */
export function modulo(value: number): number {
    // The casts below are needed since floor returns double in ArkTS
    const modulo: number = value - Math.floor(value)
    return modulo < 1.0 ? modulo : 0.0
}

/**
 * Compares two numeric values with a tolerance of 0.001,
 * so that a value re-derived through different arithmetic
 * still counts as unchanged.
 * @param one - first value
 * @param two - second value
 * @returns `true` if the values differ by less than 0.001
 */
export function similar(one: number, two: number): boolean {
    return similar(one, two, 0.001)
}

/**
 * Compares two numeric values with the given tolerance.
 * Equal values are accepted before the difference is computed,
 * which keeps infinities comparing equal to themselves.
 * @param one - first value
 * @param two - second value
 * @param threshold - the accepted absolute difference
 * @returns `true` if the values differ by less than the given tolerance
 */
export function similar(one: number, two: number, threshold: number): boolean {
    if (one === two) return true
    const diff = one - two
    return -threshold < diff && diff < threshold
}

/**
 * @param str a string to parse
 * @param name a name for error message
 * @param verify whether to verify parsing validity
 * @returns a floating-point number
 * @throws Error if `str` cannot be parsed
 */
export function parseNumber(str: string, name: string = 'number', verify: boolean = false): number {
    const value = new Number(str).valueOf()
    if (!Number.isNaN(value)) return value
    throw new Error(`cannot parse ${name}: "${str}"`)
}
