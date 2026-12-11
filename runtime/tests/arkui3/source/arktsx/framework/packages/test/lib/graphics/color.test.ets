/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
import { assert, suite, test } from '@koalaui/harness'
import { Color, HSV, lerpHSV, lerpRGB } from 'arktsx.ui'

function assertColor(actual: Color, expected: Color) {
    const message = `color should be #${expected}, but is #${actual}`
    assert.equal(actual.value, expected.value, message)
    assert.isTrue(actual.equals(expected), message)
    assert.isTrue(expected.equals(actual), message)
    assert.isTrue(Color.equivalent(actual, expected), message)
    assert.isTrue(Color.equivalent(expected, actual), message)
    assert.isFalse(actual === expected, 'the same instance')
}

function assertContrast(color: Color, other: Color, expected: number) {
    assertNumber(color.contrastWith(other), expected, 'contrast')
    assertNumber(other.contrastWith(color), expected, 'contrast')
    assertNumber(color.contrastWith(color), 1, 'contrast')
    assertNumber(other.contrastWith(other), 1, 'contrast')
}

function assertNumber(actual: number, expected: number, name: string) {
    if (Math.abs(actual - expected) > (name === 'hue' ? 1.0 : 0.015)) {
        assert.fail(`${name} should be ${expected}, but is ${actual}`)
    }
}

function assertString(color: Color, expected: string) {
    assert.equal(color.toString(), expected)
}

function assertValue(color: Color, expected: long) {
    assert.equal(color.value, Long.toInt(expected))
}

function assertCreateParse(value: long) {
    const expected = value <= 0xFFFFFF ? 0xFF000000 | value : value
    const created = Color.create(value)
    assertValue(created, expected)
    const parsed = Color.parse(created.toString())
    assertValue(parsed, expected)
}

function assertHSV(color: Color, hue: number, saturation: number, value: number) {
    const hsv = color.toHSV()
    assertNumber(hsv.hue, hue, 'hue')
    assertNumber(hsv.saturation, saturation, 'saturation')
    assertNumber(hsv.value, value, 'value')
    assertValue(Color.hsv(hsv.hue, hsv.saturation, hsv.value), color.value)
    assertColor(Color.HSV(hsv), color)
}

function assertColorHSVEqual(actual: Color, expected: Color) {
    assert.equal(actual.alpha, expected.alpha)
    const actualHSV = actual.toHSV()
    const expectedHSV = expected.toHSV()
    assertNumber(actualHSV.hue, expectedHSV.hue, 'hue')
    assertNumber(actualHSV.saturation, expectedHSV.saturation, 'saturation')
    assertNumber(actualHSV.value, expectedHSV.value, 'value')
    assertNumber(actualHSV.opacity, expectedHSV.opacity, 'opacity')
}

export function testColor(): void {

    suite('Color') {

        suite('create') {

            test('treats RGB values as opaque') {
                assertValue(Color.create(0x336699), 0xFF336699)
            }

            test('keeps ARGB values as-is') {
                assertValue(Color.create(0xAA336699), 0xAA336699)
            }

            test('ignores extra bits') {
                assertValue(Color.create(0x123456789ABCDEF), 0x89ABCDEF)
            }

            test('supports negative values') {
                assertColor(Color.create(-1), Color.White)
            }

            test('create and parse black color') {
                assertCreateParse(0)
            }

            test('create and parse white color') {
                assertCreateParse(0xFFFFFF)
            }

            test('create and parse translucent gray color') {
                assertCreateParse(0x80808080)
            }

            test('create and parse random colors') {
                for (let i = 0; i < 1000; i++) {
                    const value = Math.floor(0x100000000 * Math.random()).toLong()
                    assertCreateParse(value)
                }
            }
        }

        suite('gray') {

            test('with default alpha') {
                assertValue(Color.gray(0x80), 0xFF808080)
            }

            test('with explicit alpha') {
                assertValue(Color.gray(0xC8, 0x64), 0x64C8C8C8)
            }

            test('rejects out-of-range') {
                assert.throws() { Color.gray(-1) }
                assert.throws() { Color.gray(256) }
                assert.throws() { Color.gray(0, -1) }
                assert.throws() { Color.gray(255, 256) }
            }
        }

        suite('rgb') {

            test('with default alpha') {
                assertColor(Color.rgb(1, 2, 3), Color.create(0x010203))
            }

            test('with explicit alpha') {
                assertValue(Color.rgba(0xFE, 0xBA, 0xBE, 0xCA), 0xCAFEBABE)
            }

            test('rejects out-of-range channels') {
                assert.throws() { Color.rgb(-1, 0, 0) }
                assert.throws() { Color.rgb(256, 255, 255) }
                assert.throws() { Color.rgb(0, -1, 0) }
                assert.throws() { Color.rgb(255, 256, 255) }
                assert.throws() { Color.rgb(0, 0, -1) }
                assert.throws() { Color.rgb(255, 255, 256) }
                assert.throws() { Color.rgba(-1, 0, 0, 0) }
                assert.throws() { Color.rgba(256, 255, 255, 255) }
                assert.throws() { Color.rgba(0, -1, 0, 0) }
                assert.throws() { Color.rgba(255, 256, 255, 255) }
                assert.throws() { Color.rgba(0, 0, -1, 0) }
                assert.throws() { Color.rgba(255, 255, 256, 255) }
                assert.throws() { Color.rgba(0, 0, 0, -1) }
                assert.throws() { Color.rgba(255, 255, 255, 256) }
            }
        }

        suite('hsv') {

            test('primary colors') {
                assertColor(Color.hsv(0, 1, 1), Color.Red)
                assertColor(Color.hsv(60, 1, 1), Color.Yellow)
                assertColor(Color.hsv(120, 1, 1), Color.Lime)
                assertColor(Color.hsv(180, 1, 1), Color.Cyan)
                assertColor(Color.hsv(240, 1, 1), Color.Blue)
                assertColor(Color.hsv(300, 1, 1), Color.Magenta)
            }

            test('zero saturation yields gray') {
                assertColor(Color.hsv(0, 0, 0.5), Color.Gray)
                assertColor(Color.hsv(60, 0, 0.5), Color.Gray)
                assertColor(Color.hsv(120, 0, 0.5), Color.Gray)
                assertColor(Color.hsv(180, 0, 0.5), Color.Gray)
                assertColor(Color.hsv(240, 0, 0.5), Color.Gray)
                assertColor(Color.hsv(300, 0, 0.5), Color.Gray)
            }

            test('rejects out-of-range channels') {
                assert.throws() { Color.hsv(NaN, .1, .2) }
                assert.throws() { Color.hsv(Infinity, .8, .9) }
                assert.throws() { Color.hsv(0, -1, .2) }
                assert.throws() { Color.hsv(0, 1.1, .9) }
                assert.throws() { Color.hsv(0, .1, -1) }
                assert.throws() { Color.hsv(0, .8, 1.1) }
            }
        }

        suite('parse') {

            test('hex triplet') {
                assertString(Color.parse('ABCDEF'), 'abcdef')
                assertValue(Color.parse('abcdef'), 0xFFABCDEF)
            }

            test('hex triplet with alpha') {
                assertString(Color.parse('ABCDEF19'), 'abcdef19')
                assertValue(Color.parse('abcdef80'), 0x80ABCDEF)
            }

            test('shorthand hex') {
                assertString(Color.parse('ABC'), 'aabbcc')
                assertValue(Color.parse('abc'), 0xFFAABBCC)
            }

            test('shorthand hex with alpha') {
                assertString(Color.parse('ABCD'), 'aabbccdd')
                assertValue(Color.parse('abcd'), 0xDDAABBCC)
            }

            test('# prefix') {
                assertString(Color.parse('#abcdef'), 'abcdef')
                assertString(Color.parse('#abcdef19'), 'abcdef19')
                assertString(Color.parse('#abc'), 'aabbcc')
                assertString(Color.parse('#abcd'), 'aabbccdd')
            }

            test('0x prefix') {
                assertValue(Color.parse('0xABCDEF'), 0xFFABCDEF)
                assertValue(Color.parse('0xABCDEF80'), 0x80ABCDEF)
                assertValue(Color.parse('0xABC'), 0xFFAABBCC)
                assertValue(Color.parse('0xABCD'), 0xDDAABBCC)
            }

            test('rgb() form') {
                assertValue(Color.parse('rgb(12,34,56)'), 0xFF0C2238)
            }

            test('rgba() form') {
                assertValue(Color.parse('rgba(76,54,32,.1)'), 0x1A4C3620)
            }

            test('parse rejects invalid strings') {
                assert.throws() { Color.parse(undefined) }
                assert.throws() { Color.parse('') }
                assert.throws() { Color.parse('#12345') }
                assert.throws() { Color.parse('0хABCDEF') }
                assert.throws() { Color.parse('#GGGGGG') }
                assert.throws() { Color.parse('12G456') }
            }

            test('parseSafely returns undefined for invalid input') {
                assert.isUndefined(Color.parseSafely(undefined))
                assert.isUndefined(Color.parseSafely(''))
                assert.isUndefined(Color.parseSafely('#12345'))
                assert.isUndefined(Color.parseSafely('0хABCDEF'))
                assert.isUndefined(Color.parseSafely('#GGGGGG'))
                assert.isUndefined(Color.parseSafely('12G456'))
            }
        }

        suite('toString') {

            test('appends non-opaque alpha') {
                assertString(Color.rgba(0x11, 0x22, 0x33, 0x44), '11223344')
            }

            test('Transparent') {
                assertString(Color.Transparent, '00000000')
            }

            test('omits opaque alpha') {
                assertString(Color.rgb(0x11, 0x22, 0x33), '112233')
            }

            test('Black') {
                assertString(Color.Black, '000000')
            }

            test('White') {
                assertString(Color.White, 'ffffff')
            }
        }

        suite('toHSV') {

            test('Black') {
                assertHSV(Color.Black, 0, 0, 0)
            }

            test('DimGray') {
                assertHSV(Color.DimGray, 0, 0, .41)
            }

            test('Gray') {
                assertHSV(Color.Gray, 0, 0, .5)
            }

            test('DarkGray') {
                assertHSV(Color.DarkGray, 0, 0, .66)
            }

            test('Silver') {
                assertHSV(Color.Silver, 0, 0, .75)
            }

            test('LightGray') {
                assertHSV(Color.LightGray, 0, 0, .83)
            }

            test('Gainsboro') {
                assertHSV(Color.Gainsboro, 0, 0, .86)
            }

            test('White') {
                assertHSV(Color.White, 0, 0, 1)
            }

            test('Red') {
                assertHSV(Color.Red, 0, 1, 1)
            }

            test('Maroon') {
                assertHSV(Color.Maroon, 0, 1, .5)
            }

            test('Yellow') {
                assertHSV(Color.Yellow, 60, 1, 1)
            }

            test('Olive') {
                assertHSV(Color.Olive, 60, 1, .5)
            }

            test('Lime') {
                assertHSV(Color.Lime, 120, 1, 1)
            }

            test('Green') {
                assertHSV(Color.Green, 120, 1, .5)
            }

            test('Cyan') {
                assertHSV(Color.Cyan, 180, 1, 1)
            }

            test('Teal') {
                assertHSV(Color.Teal, 180, 1, .5)
            }

            test('Blue') {
                assertHSV(Color.Blue, 240, 1, 1)
            }

            test('Navy') {
                assertHSV(Color.Navy, 240, 1, .5)
            }

            test('Magenta') {
                assertHSV(Color.Magenta, 300, 1, 1)
            }

            test('Purple') {
                assertHSV(Color.Purple, 300, 1, .5)
            }

            test('non-primary hue is not quantized') {
                assertHSV(Color.rgb(128, 0, 255), 270, 1, 1)
            }

            test('negative hue wraps around') {
                assertHSV(Color.rgb(255, 0, 128), 330, 1, 1)
            }
        }

        suite('luma') {

            test('Black') {
                assertNumber(Color.Black.luma, 0, 'luma')
                assert.equal(Color.Black.contrastColor(), Color.White)
            }

            test('DimGray') {
                assertNumber(Color.DimGray.luma, .14, 'luma')
                assert.equal(Color.DimGray.contrastColor(), Color.White)
            }

            test('Gray') {
                assertNumber(Color.Gray.luma, .22, 'luma')
                assert.equal(Color.Gray.contrastColor(), Color.Black)
            }

            test('DarkGray') {
                assertNumber(Color.DarkGray.luma, .4, 'luma')
                assert.equal(Color.DarkGray.contrastColor(), Color.Black)
            }

            test('Silver') {
                assertNumber(Color.Silver.luma, .53, 'luma')
                assert.equal(Color.Silver.contrastColor(), Color.Black)
            }

            test('LightGray') {
                assertNumber(Color.LightGray.luma, .65, 'luma')
                assert.equal(Color.LightGray.contrastColor(), Color.Black)
            }

            test('Gainsboro') {
                assertNumber(Color.Gainsboro.luma, .72, 'luma')
                assert.equal(Color.Gainsboro.contrastColor(), Color.Black)
            }

            test('White') {
                assertNumber(Color.White.luma, 1, 'luma')
                assert.equal(Color.White.contrastColor(), Color.Black)
            }

            test('Red') {
                assertNumber(Color.Red.luma, .21, 'luma')
                assert.equal(Color.Red.contrastColor(), Color.Black)
            }

            test('Maroon') {
                assertNumber(Color.Maroon.luma, .05, 'luma')
                assert.equal(Color.Maroon.contrastColor(), Color.White)
            }

            test('Yellow') {
                assertNumber(Color.Yellow.luma, .93, 'luma')
                assert.equal(Color.Yellow.contrastColor(), Color.Black)
            }

            test('Olive') {
                assertNumber(Color.Olive.luma, .2, 'luma')
                assert.equal(Color.Olive.contrastColor(), Color.Black)
            }

            test('Lime') {
                assertNumber(Color.Lime.luma, .72, 'luma')
                assert.equal(Color.Lime.contrastColor(), Color.Black)
            }

            test('Green') {
                assertNumber(Color.Green.luma, .15, 'luma')
                assert.equal(Color.Green.contrastColor(), Color.White)
            }

            test('Cyan') {
                assertNumber(Color.Cyan.luma, .79, 'luma')
                assert.equal(Color.Cyan.contrastColor(), Color.Black)
            }

            test('Teal') {
                assertNumber(Color.Teal.luma, .17, 'luma')
                assert.equal(Color.Teal.contrastColor(), Color.White)
            }

            test('Blue') {
                assertNumber(Color.Blue.luma, .07, 'luma')
                assert.equal(Color.Blue.contrastColor(), Color.White)
            }

            test('Navy') {
                assertNumber(Color.Navy.luma, .02, 'luma')
                assert.equal(Color.Navy.contrastColor(), Color.White)
            }

            test('Magenta') {
                assertNumber(Color.Magenta.luma, .28, 'luma')
                assert.equal(Color.Magenta.contrastColor(), Color.Black)
            }
        }

        suite('contrastWith') {

            test('Black / Blue') {
                assertContrast(Color.Black, Color.Blue, 2.44)
            }

            test('Black / Red') {
                assertContrast(Color.Black, Color.Red, 5.25)
            }

            test('Black / Green') {
                assertContrast(Color.Black, Color.Green, 4.09)
            }

            test('Black / White') {
                assertContrast(Color.Black, Color.White, 21)
            }

            test('Blue / Red') {
                assertContrast(Color.Blue, Color.Red, 2.15)
            }

            test('Blue / Green') {
                assertContrast(Color.Blue, Color.Green, 1.67)
            }

            test('Blue / White') {
                assertContrast(Color.Blue, Color.White, 8.59)
            }

            test('Red / Green') {
                assertContrast(Color.Red, Color.Green, 1.28)
            }

            test('Red / White') {
                assertContrast(Color.Red, Color.White, 4)
            }

            test('Green / White') {
                assertContrast(Color.Green, Color.White, 5.14)
            }
        }

        suite('contrastColor') {

            test('transparent input yields transparent output') {
                assertValue(Color.Transparent.contrastColor(), 0x00FFFFFF)
            }

            test('preserves input alpha') {
                const semi = Color.rgba(0, 0, 0, 128)
                const out = semi.contrastColor()
                assert.equal(out.alpha, 128)
                assert.equal(out.value & 0xFFFFFF, Color.White.value & 0xFFFFFF)
            }
        }

        suite('withAlpha') {

            test('replaces alpha channel') {
                assertValue(Color.White.withAlpha(0), 0xFFFFFF)
                assertValue(Color.Transparent.withAlpha(128), 0x80000000)
            }

            test('rejects out-of-range values') {
                assert.throws() { Color.White.withAlpha(-1) }
                assert.throws() { Color.Transparent.withAlpha(256) }
            }

            test('opacity from alpha') {
                const color = Color.rgba(0x11, 0x22, 0x33, 0x44)
                assertNumber(color.opacity, .27, 'opacity')
                assertNumber(color.withAlpha(255).opacity, 1, 'opacity')
                assertNumber(color.withAlpha(128).opacity, .5, 'opacity')
                assertNumber(color.withAlpha(127).opacity, .5, 'opacity')
                assertNumber(color.withAlpha(0).opacity, 0, 'opacity')
            }
        }

        suite('withOpacity') {

            test('maps [0..1] to alpha') {
                assertValue(Color.White.withOpacity(0), 0xFFFFFF)
                assertValue(Color.Transparent.withOpacity(.5), 0x80000000)
            }

            test('rejects out-of-range values') {
                assert.throws() { Color.White.withOpacity(-1) }
                assert.throws() { Color.Transparent.withOpacity(NaN) }
            }

            test('alpha from opacity') {
                const color = Color.rgba(0x11, 0x22, 0x33, 0x44)
                assert.equal(color.alpha, 0x44)
                assert.equal(color.withOpacity(1).alpha, 255)
                assert.equal(color.withOpacity(.5).alpha, 128)
                assert.equal(color.withOpacity(0).alpha, 0)
            }
        }

        suite('modifyRGB') {

            test('brighter scales and clamps channels') {
                assertValue(Color.rgb(0x50, 0x50, 0x50).brighter(0.5), 0xFFA0A0A0)
                assertValue(Color.rgb(0xA0, 0xA0, 0xA0).brighter(0.5), 0xFFFFFFFF)
            }

            test('brighter rejects invalid factor') {
                assert.throws() { Color.Transparent.brighter(NaN) }
                assert.throws() { Color.Black.brighter(1) }
                assert.throws() { Color.White.brighter(0) }
            }

            test('darker scales channels') {
                assertValue(Color.rgb(0x50, 0x50, 0x50).darker(0.5), 0xFF282828)
                assertValue(Color.rgb(0xA0, 0xA0, 0xA0).darker(0.5), 0xFF505050)
            }

            test('darker rejects invalid factor') {
                assert.throws() { Color.Transparent.darker(NaN) }
                assert.throws() { Color.Black.darker(1) }
                assert.throws() { Color.White.darker(0) }
            }

            test('preserves alpha') {
                assert.equal(Color.rgba(100, 100, 100, 50).brighter(0.5).alpha, 50)
                assert.equal(Color.rgba(100, 100, 100, 50).darker(0.5).alpha, 50)
            }
        }

        suite('modifyHSV') {

            test('hueRotate') {
                assertColorHSVEqual(Color.hsv(50, .5, .5).hueRotate(10), Color.hsv(60, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).hueRotate(10), Color.hsv(60, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).hueRotate(-10), Color.hsv(40, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).hueRotate(0), Color.hsv(50, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).hueRotate(1000), Color.hsv(330, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).hueRotate(-1000), Color.hsv(130, .5, .5, .5))
            }

            test('saturate') {
                assertColorHSVEqual(Color.hsv(50, .5, .5).saturate(.1), Color.hsv(50, .6, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).saturate(.2), Color.hsv(50, .7, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).saturate(0), Color.hsv(50, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).saturate(1), Color.hsv(50, 1, .5, .5))
            }

            test('desaturate') {
                assertColorHSVEqual(Color.hsv(50, .5, .5).desaturate(.1), Color.hsv(50, .4, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).desaturate(.2), Color.hsv(50, .3, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).desaturate(0), Color.hsv(50, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).desaturate(1), Color.hsv(50, 0, .5, .5))
            }

            test('lighten') {
                assertColorHSVEqual(Color.hsv(50, .5, .5).lighten(.1), Color.hsv(50, .5, .6))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).lighten(.2), Color.hsv(50, .5, .7, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).lighten(0), Color.hsv(50, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).lighten(1), Color.hsv(50, .5, 1, .5))
            }

            test('darken') {
                assertColorHSVEqual(Color.hsv(50, .5, .5).darken(.1), Color.hsv(50, .5, .4))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).darken(.2), Color.hsv(50, .5, .3, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).darken(0), Color.hsv(50, .5, .5, .5))
                assertColorHSVEqual(Color.hsv(50, .5, .5, .5).darken(1), Color.hsv(50, .5, 0, .5))
            }
        }

        suite('mixWith') {

            test('mixWith interpolates in RGB space') {
                assertValue(Color.Black.mixWith(Color.White, 0.5), 0xFF808080)
            }

            test('mixWith') {
                assertColor(Color.rgb(50, 50, 50).mixWith(Color.rgb(100, 100, 100)), Color.rgb(75, 75, 75))
                assertColor(Color.rgb(50, 50, 50).mixWith(Color.rgb(100, 100, 100), 0.8), Color.rgb(90, 90, 90))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100)), Color.rgba(75, 75, 75, 75))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 0.8), Color.rgba(90, 90, 90, 90))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 0), Color.rgba(50, 50, 50, 50))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), -2), Color.rgba(0, 0, 0, 0))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), -1), Color.rgba(0, 0, 0, 0))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 1), Color.rgba(100, 100, 100, 100))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 2), Color.rgba(150, 150, 150, 150))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 3), Color.rgba(200, 200, 200, 200))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 4), Color.rgba(250, 250, 250, 250))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 5), Color.rgba(255, 255, 255, 255))
                assertColor(Color.rgba(50, 50, 50, 50).mixWith(Color.rgba(100, 100, 100, 100), 6), Color.rgba(255, 255, 255, 255))
            }

            test('lerpRGB endpoints') {
                assertValue(lerpRGB(0, Color.Black, Color.White), 0xFF000000)
                assertValue(lerpRGB(1, Color.Black, Color.White), 0xFFFFFFFF)
            }

            test('lerpRGB from transparent keeps transparency') {
                const r = lerpRGB(0.5, Color.Transparent, Color.Red)
                assert.equal(r.red, 255)
                assert.equal(r.alpha, 128)
            }

            test('lerpRGB to transparent fades out') {
                const r = lerpRGB(0.5, Color.Red, Color.Transparent)
                assert.equal(r.red, 255)
                assert.equal(r.alpha, 128)
            }

            test('lerpHSV endpoints') {
                const red: HSV = Color.Red.toHSV()
                const blue: HSV = Color.Blue.toHSV()
                assert.equal(lerpHSV(0, red, blue).hue, 0)
                assert.equal(lerpHSV(1, red, blue).hue, 240)
            }

            test('lerpHSV clamps saturation, value and opacity') {
                const mid = lerpHSV(0.5, Color.Red.toHSV(), Color.Blue.toHSV())
                assertNumber(mid.hue, 120, 'hue')
                assertNumber(mid.saturation, 1, 'saturation')
                assertNumber(mid.value, 1, 'value')
                assertNumber(mid.opacity, 1, 'opacity')
            }
        }
    }
}
