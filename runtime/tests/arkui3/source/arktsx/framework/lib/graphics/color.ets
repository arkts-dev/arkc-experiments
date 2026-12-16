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
import { clamp, lerp, modulo } from '../utils'

/**
 * Represents a color in the HSV (hue, saturation, value) color space.
 *
 * See {@link Color.hsv}, {@link Color.HSV} and {@link Color.toHSV}.
 */
export interface HSV {
    /**
     * Hue of the color, in degrees, [0..360).
     */
    readonly hue: number
    /**
     * Saturation of the color, [0..1], where 0 is gray and 1 is fully saturated.
     */
    readonly saturation: number
    /**
     * Value (brightness) of the color, [0..1].
     */
    readonly value: number
    /**
     * Opacity of the color, [0..1], where 0 is fully transparent and 1 is fully opaque.
     */
    readonly opacity: number
}

/**
 * Represents an ARGB color value.
 *
 * Internal storage is an 8-bit-per-channel integer (format: 0xAARRGGBB).
 * Use {@link Color.create} to build from a hex literal,
 * or use one of the many predefined named colors
 * like {@link Color.White}, {@link Color.Black}, {@link Color.Red}.
 *
 * ```ets
 * // From hex (ARGB)
 * const orange = Color.create(0xFF9F0A)
 *
 * // Named colors
 * const bg = Color.Black
 * const fg = Color.White
 *
 * // With alpha
 * const semi = Color.Black.withAlpha(128)
 * ```
 *
 * {@link Color} is used throughout the framework:
 * in {@link Style.backgroundColor}, {@link Style.color},
 * {@link TextStyle}, {@link Button} styling, and {@link Theme} colors.
 *
 * See also: {@link Colors}, {@link Theme}, {@link TextStyle}, {@link ButtonStyle}
 */
export class Color {
    readonly value: int // ARGB

    /**
     * Red color channel, [0..255].
     */
    get red(): int { return 0xFF & (this.value >> 16) }
    /**
     * Green color channel, [0..255].
     */
    get green(): int { return 0xFF & (this.value >> 8) }
    /**
     * Blue color channel, [0..255].
     */
    get blue(): int { return 0xFF & (this.value) }
    /**
     * Alpha channel, [0..255], 255 is fully opaque.
     */
    get alpha(): int { return 0xFF & (this.value >> 24) }

    /**
     * The opacity of the color, [0..1],
     * where 0 is fully transparent and 1 is fully opaque.
     */
    get opacity(): number { return this.alpha / 255.0 } // [0..1]

    /**
     * Checks whether two colors are equivalent.
     *
     * @param color - the first color to compare
     * @param other - the second color to compare
     * @returns `true` if both colors have the same ARGB value, `false` otherwise
     */
    static equivalent(color: Color, other: Color): boolean {
        return color.value === other.value
    }

    // Constructors

    /**
     * Creates a gray color with equal red, green and blue channels.
     *
     * @param level - level of gray, [0..255] (0 - black, 255 - white)
     * @param alpha - alpha channel, [0..255], 255 is fully opaque
     * @returns the gray color
     */
    static gray(level: int, alpha: int = 255): Color {
        level = validInt('gray', level, 0, 255) // [0..255]
        alpha = validInt('alpha', alpha, 0, 255) // [0..255]
        return new Color(toARGB(level, level, level, alpha))
    }

    /**
     * Creates a fully opaque color from its red, green and blue channels.
     *
     * @param red - red channel, [0..255]
     * @param green - green channel, [0..255]
     * @param blue - blue channel, [0..255]
     * @returns the color
     */
    static rgb(red: int, green: int, blue: int): Color {
        red = validInt('red', red, 0, 255) // [0..255]
        green = validInt('green', green, 0, 255) // [0..255]
        blue = validInt('blue', blue, 0, 255) // [0..255]
        return new Color(toARGB(red, green, blue, 255))
    }

    /**
     * Creates a color from its red, green, blue and alpha channels.
     *
     * @param red - red channel, [0..255]
     * @param green - green channel, [0..255]
     * @param blue - blue channel, [0..255]
     * @param alpha - alpha channel, [0..255], 255 is fully opaque
     * @returns the color
     */
    static rgba(red: int, green: int, blue: int, alpha: int): Color {
        red = validInt('red', red, 0, 255) // [0..255]
        green = validInt('green', green, 0, 255) // [0..255]
        blue = validInt('blue', blue, 0, 255) // [0..255]
        alpha = validInt('alpha', alpha, 0, 255) // [0..255]
        return new Color(toARGB(red, green, blue, alpha))
    }

    /**
     * Creates a color from its hue, saturation and value.
     *
     * @param hue - hue of the color, in degrees, wrapped into [0..360)
     * @param saturation - saturation of the color, [0..1]
     * @param value - value of the color, [0..1]
     * @param opacity - opacity of the color, [0..1], 1 is fully opaque
     * @returns the color with the given parameters
     * @throws Error - if the hue is not finite or any channel is out of range
     */
    static hsv(hue: number, saturation: number, value: number, opacity: number = 1): Color {
        if (!isFinite(hue)) throw new Error('invalid hue: ' + hue)
        saturation = validNumber('saturation', saturation, 0, 1) // [0..1]
        value = validNumber('value', value, 0, 1) * 255 // [0..255]
        opacity = validNumber('opacity', opacity, 0, 1) * 255 // [0..255]
        const a = coerce('alpha', opacity, 0, 255)
        const v = coerce('value', value, 0, 255)
        if (saturation <= 0.0) return new Color(toARGB(v, v, v, a))
        const h = modulo(hue / 360) * 6 // [0..6)
        const f = modulo(h) // fractional part [0..1)
        const p = coerce('p', value * (1.0 - saturation), 0, 255)
        const q = coerce('q', value * (1.0 - saturation * f), 0, 255)
        const t = coerce('t', value * (1.0 - (saturation * (1.0 - f))), 0, 255)
        if (h < 1) return new Color(toARGB(v, t, p, a))
        if (h < 2) return new Color(toARGB(q, v, p, a))
        if (h < 3) return new Color(toARGB(p, v, t, a))
        if (h < 4) return new Color(toARGB(p, q, v, a))
        if (h < 5) return new Color(toARGB(t, p, v, a))
        return new Color(toARGB(v, p, q, a))
    }

    /**
     * Creates a color from an {@link HSV} value.
     *
     * @param hsv - hue, saturation, value and opacity of the color
     * @returns the color with the given parameters
     */
    static HSV(hsv: HSV): Color {
        return Color.hsv(hsv.hue, hsv.saturation, hsv.value, hsv.opacity)
    }

    /**
     * Parses a color from its textual representation, never throwing.
     *
     * This is the lenient counterpart of {@link Color.parse}:
     * it accepts the same formats but returns `undefined` and logs a warning
     * when the input is absent or is not a valid color representation.
     *
     * Accepts `rgb(r,g,b)` and `rgba(r,g,b,a)`,
     * as well as `#RGB`, `#RGBA`, `#RRGGBB` and `#RRGGBBAA` hexadecimal forms
     * (with an optional `#` or `0x` prefix).
     *
     * @param s - the string to parse, or `undefined`
     * @returns the parsed color, or `undefined` if `s` is absent or not a valid color representation
     */
    static parseSafely(s?: string): Color | undefined {
        if (s === undefined) return undefined
        try {
            return Color.parse(s)
        } catch (error) {
            const stack = error.stack
            // @SuppressWarnings("implicit-truthiness")
            console.warn(stack
                ? `[Color.parseSafely] ${error.message}\n${stack.replaceAll('\t', '    ')}`
                : `[Color.parseSafely] ${error.message}`)
            return undefined
        }
    }

    /**
     * Parses a color from its textual representation.
     *
     * Accepts `rgb(r,g,b)` and `rgba(r,g,b,a)`,
     * as well as `#RGB`, `#RGBA`, `#RRGGBB` and `#RRGGBBAA` hexadecimal forms
     * (with an optional `#` or `0x` prefix).
     *
     * @param s - the string to parse, or `undefined`
     * @returns the parsed color
     * @throws Error - if the given string is `undefined`, empty, or not a valid color representation
     */
    static parse(s?: string): Color {
        if (s === undefined) throw new Error('string is undefined')
        if (s.length === 0) throw new Error('string is empty')
        if (s.startsWith('rgb(')) {
            const values = s.replace('rgb(', '').replace(')', '').split(',')
            return Color.rgb(
                parseInt(values[0]).toInt(),
                parseInt(values[1]).toInt(),
                parseInt(values[2]).toInt()
            )
        }
        if (s.startsWith('rgba(')) {
            const values = s.replace('rgba(', '').replace(')', '').split(',')
            return Color.rgba(
                parseInt(values[0]).toInt(),
                parseInt(values[1]).toInt(),
                parseInt(values[2]).toInt(),
                Math.round(parseFloat(values[3]) * 255).toInt()
            )
        }
        const i = s.startsWith('#') ? 1 : s.startsWith('0x') ? 2 : 0
        switch (s.length - i) {
            case 3: // https://en.wikipedia.org/wiki/Web_colors#Shorthand_hexadecimal_form
                return new Color(toARGB(parse1(s, i), parse1(s, i + 1), parse1(s, i + 2), 255))
            case 4: // shorthand form with alpha
                return new Color(toARGB(parse1(s, i), parse1(s, i + 1), parse1(s, i + 2), parse1(s, i + 3)))
            case 6: // hex triplet
                return new Color(toARGB(parse2(s, i), parse2(s, i + 2), parse2(s, i + 4), 255))
            case 8: // hex triplet with alpha
                return new Color(toARGB(parse2(s, i), parse2(s, i + 2), parse2(s, i + 4), parse2(s, i + 6)))
        }
        throw new Error('invalid hex string: ' + s)
    }

    /**
     * Creates a color from a 32-bit ARGB value.
     *
     * @param value - the ARGB value; if only the RGB bits are set, the color is made fully opaque
     * @returns the color
     */
    static create(value: long): Color {
        value &= 0xFFFFFFFF
        if (value <= 0xFFFFFF) value |= 0xFF000000
        return new Color(value.toInt())
    }

    /**
     * Creates a color from a packed ARGB value.
     *
     * @param value - the packed 0xAARRGGBB value
     */
    private constructor(value: int) {
        this.value = value
    }

    /**
     * Checks whether this color equals another color.
     *
     * @param that - the color to compare with, or `undefined`
     * @returns `true` if `that` is defined and has the same ARGB value, `false` otherwise
     */
    equals(that?: Color): boolean {
        return that !== undefined && that.value === this.value
    }

    /**
     * Returns the hexadecimal representation of the color, without the leading `#`.
     * The alpha channel is appended only when the color is not fully opaque.
     *
     * @returns the `RRGGBB` or `RRGGBBAA` string
     */
    toString(): string {
        const s = toHex(this.red) + toHex(this.green) + toHex(this.blue)
        const alpha = this.alpha
        return alpha < 255 ? s + toHex(alpha) : s
    }

    /**
     * Converts the color to its HSV representation.
     *
     * @returns the HSV representation of the color
     */
    toHSV(): HSV {
        let hue = 0.0
        const value = Math.max(this.red, this.green, this.blue)
        const delta = (value - Math.min(this.red, this.green, this.blue)).toDouble()
        const saturation = value > 0 && delta > 0 ? delta / value : 0.0 // [0..1]
        if (saturation > 0) {
            if (value == this.blue) {
                hue = ((this.red - this.green) / delta + 4.0) // [3..5]
            }
            else if (value == this.green) {
                hue = ((this.blue - this.red) / delta + 2.0) // [1..3]
            }
            else {
                hue = ((this.green - this.blue) / delta) // [-1..1]
                if (hue < 0) hue += 6.0 // [-1..1] => [5..6]
            }
            hue = hue * 60.0 // [0..360)
        }
        return {
            hue: hue,
            saturation: saturation,
            value: value / 255.0,
            opacity: this.opacity,
        }
    }

    /**
     * Creates a new color with the same red, green and blue channels
     * but a different alpha channel.
     *
     * @param alpha - alpha channel, [0..255]
     * @returns the new color
     */
    withAlpha(alpha: int): Color {
        alpha = validInt('alpha', alpha, 0, 255)
        return new Color((alpha << 24) | (this.value & 0xFFFFFF))
    }

    /**
     * Creates a new color with the same red, green and blue channels
     * but a different opacity.
     *
     * @param opacity - opacity, [0..1]
     * @returns the new color
     */
    withOpacity(opacity: number): Color {
        const alpha = coerce('alpha', validNumber('opacity', opacity, 0, 1) * 255, 0, 255)
        return new Color((alpha << 24) | (this.value & 0xFFFFFF))
    }

    /**
     * Creates a brighter color by dividing the red, green and blue channels
     * by the given factor.
     *
     * @param factor - the brightness factor, in (0..1)
     * @returns the brighter color
     * @throws Error - if the factor is not within (0, 1)
     * @deprecated
     */
    brighter(factor: number): Color {
        if (0 < factor && factor < 1) {
            const red = coerce('red', this.red / factor, 0, 255)
            const green = coerce('green', this.green / factor, 0, 255)
            const blue = coerce('blue', this.blue / factor, 0, 255)
            return new Color(toARGB(red, green, blue, this.alpha))
        }
        throw new Error('invalid factor: ' + factor)
    }

    /**
     * Creates a darker color by multiplying the red, green and blue channels
     * by the given factor.
     *
     * @param factor - the darkness factor, in (0..1)
     * @returns the darker color
     * @throws Error - if the factor is not within (0, 1)
     * @deprecated
     */
    darker(factor: number): Color {
        if (0 < factor && factor < 1) {
            const red = coerce('red', this.red * factor, 0, 255)
            const green = coerce('green', this.green * factor, 0, 255)
            const blue = coerce('blue', this.blue * factor, 0, 255)
            return new Color(toARGB(red, green, blue, this.alpha))
        }
        throw new Error('invalid factor: ' + factor)
    }

    /**
     * Creates a brighter color by increasing
     * the value channel of the current color in HSV space.
     * The resulting value is clamped to [0..1].
     *
     * @param amount - the amount to add to the value channel
     * @returns the lighter color
     */
    lighten(amount: number): Color {
        const hsv = this.toHSV()
        const value = clamp(hsv.value + amount, 0, 1)
        return Color.hsv(hsv.hue, hsv.saturation, value, hsv.opacity)
    }

    /**
     * Creates a darker color by decreasing
     * the value channel of the current color in HSV space.
     * The resulting value is clamped to [0..1].
     *
     * @param amount - the amount to subtract from the value channel
     * @returns the darker color
     */
    darken(amount: number): Color {
        const hsv = this.toHSV()
        const value = clamp(hsv.value - amount, 0, 1)
        return Color.hsv(hsv.hue, hsv.saturation, value, hsv.opacity)
    }

    /**
     * Creates a more saturated color by increasing
     * the saturation channel of the current color in HSV space.
     * The resulting saturation is clamped to [0..1].
     *
     * @param amount - the amount to add to the saturation channel
     * @returns the more saturated color
     */
    saturate(amount: number): Color {
        const hsv = this.toHSV()
        const saturation = clamp(hsv.saturation + amount, 0, 1)
        return Color.hsv(hsv.hue, saturation, hsv.value, hsv.opacity)
    }

    /**
     * Creates a less saturated color by decreasing
     * the saturation channel of the current color in HSV space.
     * The resulting saturation is clamped to [0..1].
     *
     * @param amount - the amount to subtract from the saturation channel
     * @returns the less saturated color
     */
    desaturate(amount: number): Color {
        const hsv = this.toHSV()
        const saturation = clamp(hsv.saturation - amount, 0, 1)
        return Color.hsv(hsv.hue, saturation, hsv.value, hsv.opacity)
    }

    /**
     * Creates a new color by rotating the hue of the current color
     * by the given number of degrees in HSV space.
     *
     * @param amount - the number of degrees to add to the hue
     * @returns the rotated color
     */
    hueRotate(amount: number): Color {
        // TODO Maybe transform using definition from https://www.w3.org/TR/SVG11/filters.html#feColorMatrixElement ?
        const hsv = this.toHSV()
        return Color.hsv(hsv.hue + amount, hsv.saturation, hsv.value, hsv.opacity)
    }

    /**
     * Performs a linear interpolation between the current color and another color in RGB space.
     * The alpha channel is interpolated together with the color channels.
     *
     * @param other - the color to interpolate towards
     * @param value - the interpolation ratio, [0..1], where 0 is the current color and 1 is `other`
     * @returns the interpolated color
     */
    mixWith(other: Color, value: number = 0.5): Color {
        return lerpRGB(value, this, other)
    }

    /**
     * Returns the relative luminance of the current color, [0..1],
     * where 0 is the luminance of black and 1 is the luminance of white.
     *
     * The alpha channel is ignored: luminance is computed from the red, green and
     * blue channels alone. A translucent black therefore reports the same
     * luminance as an opaque one even though it renders lighter over a light
     * background, and two colors that differ only in alpha compare as equal.
     * Contrast measured on a translucent color is therefore the contrast of its
     * untinted RGB, not of what is actually drawn.
     */
    get luma(): number {
        // See https://www.w3.org/TR/2008/REC-WCAG20-20081211/#relativeluminancedef
        return 0.2126 * luma(this.red) + 0.7152 * luma(this.green) + 0.0722 * luma(this.blue)
    }

    /**
     * Returns the contrast ratio between this color and another color,
     * in [1..21], where 21 is the contrast between black and white.
     *
     * @param that - the color to compare with
     * @returns the contrast ratio
     */
    contrastWith(that: Color): number {
        // See https://www.w3.org/TR/2008/REC-WCAG20-20081211/#contrast-ratiodef
        const lumaThis = this.luma + 0.05
        const lumaThat = that.luma + 0.05
        if (lumaThis < lumaThat) return clamp(lumaThat / lumaThis, 1, 21)
        if (lumaThis > lumaThat) return clamp(lumaThis / lumaThat, 1, 21)
        return 1
    }

    /**
     * Returns whichever of two candidate colors contrasts more strongly with this color.
     *
     * @param dark - the darker candidate, defaults to {@link Color.Black}
     * @param light - the lighter candidate, defaults to {@link Color.White}
     * @returns the candidate with the higher contrast ratio, with this color's alpha applied
     */
    contrastColor(dark: Color = Color.Black, light: Color = Color.White): Color {
        const color = this.contrastWith(dark) > this.contrastWith(light) ? dark : light
        return this.alpha === color.alpha ? color : color.withAlpha(this.alpha)
    }

    // White colors

    static White: Color = Color.create(0xFFFFFF)
    static Ivory: Color = Color.create(0xFFFFF0)
    static Snow: Color = Color.create(0xFFFAFA)
    static MintCream: Color = Color.create(0xF5FFFA)
    static Azure: Color = Color.create(0xF0FFFF)
    static FloralWhite: Color = Color.create(0xFFFAF0)
    static Honeydew: Color = Color.create(0xF0FFF0)
    static GhostWhite: Color = Color.create(0xF8F8FF)
    static Seashell: Color = Color.create(0xFFF5EE)
    static AliceBlue: Color = Color.create(0xF0F8FF)
    static OldLace: Color = Color.create(0xFDF5E6)
    static LavenderBlush: Color = Color.create(0xFFF0F5)
    static WhiteSmoke: Color = Color.create(0xF5F5F5)
    static Beige: Color = Color.create(0xF5F5DC)
    static Linen: Color = Color.create(0xFAF0E6)
    static AntiqueWhite: Color = Color.create(0xFAEBD7)
    static MistyRose: Color = Color.create(0xFFE4E1)

    // Black and gray colors

    static Black: Color = Color.create(0x000000)
    static DarkSlateGray: Color = Color.create(0x2F4F4F)
    static DimGray: Color = Color.create(0x696969)
    static SlateGray: Color = Color.create(0x708090)
    static Gray: Color = Color.create(0x808080)
    static LightSlateGray: Color = Color.create(0x778899)
    static DarkGray: Color = Color.create(0xA9A9A9)
    static Silver: Color = Color.create(0xC0C0C0)
    static LightGray: Color = Color.create(0xD3D3D3)
    static Gainsboro: Color = Color.create(0xDCDCDC)

    // Pink colors

    static MediumVioletRed: Color = Color.create(0xC71585)
    static DeepPink: Color = Color.create(0xFF1493)
    static PaleVioletRed: Color = Color.create(0xDB7093)
    static HotPink: Color = Color.create(0xFF69B4)
    static LightPink: Color = Color.create(0xFFB6C1)
    static Pink: Color = Color.create(0xFFC0CB)

    // Red colors

    static DarkRed: Color = Color.create(0x8B0000)
    static Red: Color = Color.create(0xFF0000)
    static Firebrick: Color = Color.create(0xB22222)
    static Crimson: Color = Color.create(0xDC143C)
    static IndianRed: Color = Color.create(0xCD5C5C)
    static LightCoral: Color = Color.create(0xF08080)
    static Salmon: Color = Color.create(0xFA8072)
    static DarkSalmon: Color = Color.create(0xE9967A)
    static LightSalmon: Color = Color.create(0xFFA07A)

    // Orange colors

    static OrangeRed: Color = Color.create(0xFF4500)
    static Tomato: Color = Color.create(0xFF6347)
    static DarkOrange: Color = Color.create(0xFF8C00)
    static Coral: Color = Color.create(0xFF7F50)
    static Orange: Color = Color.create(0xFFA500)

    // Yellow colors

    static DarkKhaki: Color = Color.create(0xBDB76B)
    static Gold: Color = Color.create(0xFFD700)
    static Khaki: Color = Color.create(0xF0E68C)
    static PeachPuff: Color = Color.create(0xFFDAB9)
    static Yellow: Color = Color.create(0xFFFF00)
    static PaleGoldenrod: Color = Color.create(0xEEE8AA)
    static Moccasin: Color = Color.create(0xFFE4B5)
    static PapayaWhip: Color = Color.create(0xFFEFD5)
    static LightGoldenrodYellow: Color = Color.create(0xFAFAD2)
    static LemonChiffon: Color = Color.create(0xFFFACD)
    static LightYellow: Color = Color.create(0xFFFFE0)

    // Brown colors

    static Maroon: Color = Color.create(0x800000)
    static Brown: Color = Color.create(0xA52A2A)
    static SaddleBrown: Color = Color.create(0x8B4513)
    static Sienna: Color = Color.create(0xA0522D)
    static Chocolate: Color = Color.create(0xD2691E)
    static DarkGoldenrod: Color = Color.create(0xB8860B)
    static Peru: Color = Color.create(0xCD853F)
    static RosyBrown: Color = Color.create(0xBC8F8F)
    static Goldenrod: Color = Color.create(0xDAA520)
    static SandyBrown: Color = Color.create(0xF4A460)
    static Tan: Color = Color.create(0xD2B48C)
    static Burlywood: Color = Color.create(0xDEB887)
    static Wheat: Color = Color.create(0xF5DEB3)
    static NavajoWhite: Color = Color.create(0xFFDEAD)
    static Bisque: Color = Color.create(0xFFE4C4)
    static BlanchedAlmond: Color = Color.create(0xFFEBCD)
    static Cornsilk: Color = Color.create(0xFFF8DC)

    // Green colors

    static DarkGreen: Color = Color.create(0x006400)
    static Green: Color = Color.create(0x008000)
    static DarkOliveGreen: Color = Color.create(0x556B2F)
    static ForestGreen: Color = Color.create(0x228B22)
    static SeaGreen: Color = Color.create(0x2E8B57)
    static Olive: Color = Color.create(0x808000)
    static OliveDrab: Color = Color.create(0x6B8E23)
    static MediumSeaGreen: Color = Color.create(0x3CB371)
    static LimeGreen: Color = Color.create(0x32CD32)
    static Lime: Color = Color.create(0x00FF00)
    static SpringGreen: Color = Color.create(0x00FF7F)
    static MediumSpringGreen: Color = Color.create(0x00FA9A)
    static DarkSeaGreen: Color = Color.create(0x8FBC8F)
    static MediumAquamarine: Color = Color.create(0x66CDAA)
    static YellowGreen: Color = Color.create(0x9ACD32)
    static LawnGreen: Color = Color.create(0x7CFC00)
    static Chartreuse: Color = Color.create(0x7FFF00)
    static LightGreen: Color = Color.create(0x90EE90)
    static GreenYellow: Color = Color.create(0xADFF2F)
    static PaleGreen: Color = Color.create(0x98FB98)

    // Cyan colors

    static Teal: Color = Color.create(0x008080)
    static DarkCyan: Color = Color.create(0x008B8B)
    static LightSeaGreen: Color = Color.create(0x20B2AA)
    static CadetBlue: Color = Color.create(0x5F9EA0)
    static DarkTurquoise: Color = Color.create(0x00CED1)
    static MediumTurquoise: Color = Color.create(0x48D1CC)
    static Turquoise: Color = Color.create(0x40E0D0)
    static Aqua: Color = Color.create(0x00FFFF)
    static Cyan: Color = Color.create(0x00FFFF)
    static Aquamarine: Color = Color.create(0x7FFFD4)
    static PaleTurquoise: Color = Color.create(0xAFEEEE)
    static LightCyan: Color = Color.create(0xE0FFFF)

    // Blue colors

    static Navy: Color = Color.create(0x000080)
    static DarkBlue: Color = Color.create(0x00008B)
    static MediumBlue: Color = Color.create(0x0000CD)
    static Blue: Color = Color.create(0x0000FF)
    static MidnightBlue: Color = Color.create(0x191970)
    static RoyalBlue: Color = Color.create(0x4169E1)
    static SteelBlue: Color = Color.create(0x4682B4)
    static DodgerBlue: Color = Color.create(0x1E90FF)
    static DeepSkyBlue: Color = Color.create(0x00BFFF)
    static CornflowerBlue: Color = Color.create(0x6495ED)
    static SkyBlue: Color = Color.create(0x87CEEB)
    static LightSkyBlue: Color = Color.create(0x87CEFA)
    static LightSteelBlue: Color = Color.create(0xB0C4DE)
    static LightBlue: Color = Color.create(0xADD8E6)
    static PowderBlue: Color = Color.create(0xB0E0E6)

    // Purple, violet, and magenta colors

    static Indigo: Color = Color.create(0x4B0082)
    static Purple: Color = Color.create(0x800080)
    static DarkMagenta: Color = Color.create(0x8B008B)
    static DarkViolet: Color = Color.create(0x9400D3)
    static DarkSlateBlue: Color = Color.create(0x483D8B)
    static BlueViolet: Color = Color.create(0x8A2BE2)
    static DarkOrchid: Color = Color.create(0x9932CC)
    static Fuchsia: Color = Color.create(0xFF00FF)
    static Magenta: Color = Color.create(0xFF00FF)
    static SlateBlue: Color = Color.create(0x6A5ACD)
    static MediumSlateBlue: Color = Color.create(0x7B68EE)
    static MediumOrchid: Color = Color.create(0xBA55D3)
    static MediumPurple: Color = Color.create(0x9370DB)
    static Orchid: Color = Color.create(0xDA70D6)
    static Violet: Color = Color.create(0xEE82EE)
    static Plum: Color = Color.create(0xDDA0DD)
    static Thistle: Color = Color.create(0xD8BFD8)
    static Lavender: Color = Color.create(0xE6E6FA)

    // Custom colors

    static TraditionalRed: Color = Color.create(0xD60000)
    static LightRed: Color = Color.create(0xFF6464)
    static Ocher: Color = Color.create(0xEFC88B)
    static Transparent: Color = new Color(0)
}

/**
 * Computes the linear interpolation between two colors in RGB space.
 *
 * When either color is transparent, only the opacity is interpolated,
 * so the color fades in or out instead of blending the underlying RGB channels.
 *
 * @param weight - interpolation factor, [0..1]
 * @param source - the color at weight 0, transparent if `undefined`
 * @param target - the color at weight 1, transparent if `undefined`
 * @returns the interpolated color
 */
export function lerpRGB(weight: number, source: Color = Color.Transparent, target: Color = Color.Transparent): Color {
    if (weight == 0) return source
    if (weight == 1 || source.value == target.value) return target
    if (source == Color.Transparent) return target.withOpacity(clamp(target.opacity * weight, 0, 1))
    if (target == Color.Transparent) return source.withOpacity(clamp(source.opacity * (1 - weight), 0, 1))
    return Color.rgba(
        coerce('red', lerp(weight, source.red, target.red), 0, 255),
        coerce('green', lerp(weight, source.green, target.green), 0, 255),
        coerce('blue', lerp(weight, source.blue, target.blue), 0, 255),
        coerce('alpha', lerp(weight, source.alpha, target.alpha), 0, 255))
}

/**
 * Computes the linear interpolation between two colors in HSV space.
 *
 * @param weight - interpolation factor, [0..1]
 * @param source - the color at weight 0
 * @param target - the color at weight 1
 * @returns the interpolated color
 */
export function lerpHSV(weight: number, source: HSV, target: HSV): HSV {
    if (weight == 0) return source
    if (weight == 1) return target
    return {
        hue: lerp(weight, source.hue, target.hue),
        saturation: clamp(lerp(weight, source.saturation, target.saturation), 0, 1),
        value: clamp(lerp(weight, source.value, target.value), 0, 1),
        opacity: clamp(lerp(weight, source.opacity, target.opacity), 0, 1),
    }
}

/**
 * Packs the red, green, blue and alpha channels into a single ARGB integer.
 *
 * @param red - red channel
 * @param green - green channel
 * @param blue - blue channel
 * @param alpha - alpha channel
 * @returns the packed 0xAARRGGBB value
 */
function toARGB(red: int, green: int, blue: int, alpha: int): int {
    return ((alpha & 0xFF) << 24) | ((red & 0xFF) << 16) | ((green & 0xFF) << 8) | (blue & 0xFF)
}

/**
 * Rounds and clamps a numeric value to an integer within [min, max].
 *
 * @param name - name used in the error message
 * @param value - the value to round and clamp
 * @param min - the lower bound (inclusive)
 * @param max - the upper bound (inclusive)
 * @returns the value rounded to an integer and clamped to [min, max]
 * @throws Error - if the value is not finite
 */
function coerce(name: string, value: number, min: int, max: int): int {
    if (isFinite(value)) return value <= min ? min : value >= max ? max : Math.round(value).toInt()
    throw new Error('invalid ' + name + ': ' + value)
}

/**
 * Validates that an integer value lies within [min, max].
 *
 * @param name - name used in the error message
 * @param value - the value to validate
 * @param min - the lower bound (inclusive)
 * @param max - the upper bound (inclusive)
 * @returns the value if it is within range
 * @throws Error - if the value is out of range
 */
function validInt(name: string, value: int, min: int, max: int): int {
    if (min <= value && value <= max) return value
    throw new Error('invalid ' + name + ': ' + value)
}

/**
 * Validates that a numeric value is finite and lies within [min, max].
 *
 * @param name - name used in the error message
 * @param value - the value to validate
 * @param min - the lower bound (inclusive)
 * @param max - the upper bound (inclusive)
 * @returns the value if it is finite and within range
 * @throws Error - if the value is not finite or is out of range
 */
function validNumber(name: string, value: number, min: number, max: number): number {
    if (isFinite(value) && min <= value && value <= max) return value
    throw new Error('invalid ' + name + ': ' + value)
}

const hex = '0123456789abcdefABCDEF'

/**
 * Formats the low 8 bits of a channel value as a two-digit hexadecimal string.
 *
 * @param value - the channel value
 * @returns the two-digit hex string
 */
function toHex(value: int): string {
    const one = 0xF & (value >> 4)
    const two = 0xF & (value)
    return `${hex.charAt(one)}${hex.charAt(two)}`
}

/**
 * Returns the numeric value of the hexadecimal digit at the given index.
 *
 * @param s - the hexadecimal string
 * @param index - the character index of the digit
 * @returns the digit value, [0..15]
 * @throws Error - if the character is not a hexadecimal digit
 */
function hexAt(s: string, index: int): int {
    let value = hex.indexOf(s.charAt(index))
    if (value > 15) value -= 6
    if (0 <= value && value <= 15) return value
    throw new Error(`invalid hex at ${index}: ${s}`)
}

/**
 * Parses a single hexadecimal digit as a shorthand color channel,
 * duplicating it to expand into the full [0..255] range.
 *
 * @param s - the hexadecimal string
 * @param index - the character index of the digit
 * @returns the expanded channel value, [0..255]
 */
function parse1(s: string, index: int): int {
    return 17 * hexAt(s, index)
}

/**
 * Parses two hexadecimal digits as a full color channel.
 *
 * @param s - the hexadecimal string
 * @param index - the character index of the first digit
 * @returns the channel value, [0..255]
 */
function parse2(s: string, index: int): int {
    return 16 * hexAt(s, index) + hexAt(s, index + 1)
}

/**
 * Converts a channel value to its relative luminance contribution,
 * applying the sRGB gamma correction.
 *
 * @param value - the channel value, [0..255]
 * @returns the luminance contribution, [0..1]
 */
function luma(value: int): number {
    const num = value / 255.0 // [0..1]
    return num <= 0.03928 ? num / 12.92 : Math.pow((num + 0.055) / 1.055, 2.4)
}
