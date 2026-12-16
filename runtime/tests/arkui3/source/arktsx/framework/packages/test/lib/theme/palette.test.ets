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
import {
    Color,
    CielabColorModel,
    HSL,
    PALETTE_ROLE_COUNT,
    PaletteModel,
    PaletteRole,
    ThemeBrightness,
    ThemePalette,
    ThemeTriplet,
    colorToChroma,
    colorToHsl,
    colorToTone,
    hslToColor,
    isUsableSource,
    randomSeed,
    randomSeedHex,
    paletteFactoryFor,
    roleSpecs,
    rotateLikeHct,
} from 'arktsx.ui'

/** The baseline source, and the values the reference implementation returns for it. */
const SOURCE = Color.create(0x6750A4)

function near(actual: double, expected: double, tolerance: double, what: string): void {
    if (Math.abs(actual - expected) > tolerance) {
        assert.fail(`${what}: expected ${expected}, got ${actual}`)
    }
}

/** Delta E 76 between two colours, via CIELAB. */
function deltaE(a: Color, b: Color): double {
    const ar = a.red.toDouble() / 255.0
    const ag = a.green.toDouble() / 255.0
    const ab = a.blue.toDouble() / 255.0
    const br = b.red.toDouble() / 255.0
    const bg = b.green.toDouble() / 255.0
    const bb = b.blue.toDouble() / 255.0
    const lin = (c: double): double => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
    const lab = (r: double, g: double, b2: double): double[] => {
        const R = lin(r)
        const G = lin(g)
        const B = lin(b2)
        const x = (0.4124 * R + 0.3576 * G + 0.1805 * B) / 0.95047
        const y = 0.2126 * R + 0.7152 * G + 0.0722 * B
        const z = (0.0193 * R + 0.1192 * G + 0.9505 * B) / 1.08883
        const f = (t: double): double => t > 0.008856 ? Math.cbrt(t) : (7.787 * t + 16.0 / 116.0)
        const fx = f(x)
        const fy = f(y)
        const fz = f(z)
        return [116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz)]
    }
    const A = lab(ar, ag, ab)
    const B = lab(br, bg, bb)
    return Math.sqrt(
        (A[0] - B[0]) * (A[0] - B[0]) +
        (A[1] - B[1]) * (A[1] - B[1]) +
        (A[2] - B[2]) * (A[2] - B[2]))
}

function contrast(a: Color, b: Color): double {
    const hi = Math.max(a.luma, b.luma) + 0.05
    const lo = Math.min(a.luma, b.luma) + 0.05
    return hi / lo
}

export async function testPalette(): Promise<void> {
    suite('palette', () => {

        test('HSL round-trips through Color', () => {
            const samples: Color[] = [
                Color.Black, Color.White, Color.Red, Color.Lime, Color.Blue,
                Color.create(0x6750A4), Color.create(0x00695C), Color.gray(128),
            ]
            for (const c of samples) {
                const hsl = colorToHsl(c)
                const back = hslToColor(hsl.hue, hsl.saturation, hsl.lightness)
                assert.isTrue(back.equals(c), `round-trip ${c} -> ${back}`)
            }
        })

        test('the role table covers all 49 roles exactly once', () => {
            const table = roleSpecs()
            assert.equal(table.length, PALETTE_ROLE_COUNT)
            const seen = new Set<int>()
            for (const spec of table) {
                assert.isFalse(seen.has(spec.role.valueOf()), `duplicate role ${spec.role}`)
                seen.add(spec.role.valueOf())
            }
            assert.equal(seen.size, PALETTE_ROLE_COUNT, 'every role present')
        })

        test('a palette is deterministic', () => {
            const factory = paletteFactoryFor(PaletteModel.M3TonalSpot)
            const a = factory.palette(SOURCE, ThemeBrightness.Light)
            const b = factory.palette(SOURCE, ThemeBrightness.Light)
            for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
                assert.isTrue(a.color(PaletteRole.fromValue(i)).equals(b.color(PaletteRole.fromValue(i))))
            }
        })

        test('CielabColorModel pins the tone', () => {
            const cielab = new CielabColorModel()
            const table = roleSpecs()
            for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
                const role = table[i]
                const target = role.lightTone
                const got = colorToTone(cielab.resolve(240.0, 36.0, target))
                near(got, target, 1.0, `cielab tone for ${role.role}`)
            }
            // tone is solved for rather than read as HSL lightness: the naive
            // mapping misses by 8.7 L* at blue, which is why there is no second
            // implementation to choose from
            const naiveTone = colorToTone(hslToColor(240.0, 0.36, 0.40))
            assert.isTrue(Math.abs(naiveTone - 40.0) > 5.0,
                `reading tone as HSL lightness should miss by a lot, got ${naiveTone}`)
        })

        test('derived palettes reproduce the reference for the baseline source', () => {
            // expected values from the reference implementation, SchemeTonalSpot
            const light = paletteFactoryFor(PaletteModel.M3TonalSpot)
                .palette(SOURCE, ThemeBrightness.Light)
            near(deltaE(light.primary, Color.create(0x65558F)), 0.0, 3.0, 'light primary')
            near(deltaE(light.color(PaletteRole.OnPrimary), Color.create(0xFFFFFF)), 0.0, 3.0, 'onPrimary')
            near(deltaE(light.color(PaletteRole.PrimaryContainer), Color.create(0xE9DDFF)), 0.0, 3.0, 'primaryContainer')

            const dark = paletteFactoryFor(PaletteModel.M3TonalSpot)
                .palette(SOURCE, ThemeBrightness.Dark)
            near(deltaE(dark.primary, Color.create(0xCFBDFE)), 0.0, 3.0, 'dark primary')
            near(deltaE(dark.color(PaletteRole.PrimaryContainer), Color.create(0x4D3D75)), 0.0, 3.0, 'dark primaryContainer')
        })

        test('contrast holds for the pairs a component actually uses', () => {
            const sources: Color[] = [
                Color.create(0x6750A4), Color.create(0x00695C), Color.create(0xFF6F00),
                Color.create(0xB3261E), Color.create(0x0B57D0), Color.create(0x146C2E),
            ]
            for (const source of sources) {
                for (let d = 0; d < 2; d++) {
                    const brightness = d == 0 ? ThemeBrightness.Light : ThemeBrightness.Dark
                    const p = paletteFactoryFor(PaletteModel.M3TonalSpot).palette(source, brightness)
                    const tag = `${source} ${brightness}`
                    const onPrimary = contrast(p.onPrimary, p.primary)
                    assert.isTrue(onPrimary >= 4.5, `${tag} onPrimary/primary ${onPrimary}`)
                    const onSurface = contrast(p.onSurface, p.color(PaletteRole.SurfaceContainerLowest))
                    assert.isTrue(onSurface >= 4.5, `${tag} onSurface/surface ${onSurface}`)
                    const onContainer = contrast(p.color(PaletteRole.OnPrimaryContainer),
                        p.color(PaletteRole.PrimaryContainer))
                    assert.isTrue(onContainer >= 4.5, `${tag} onPrimaryContainer/primaryContainer ${onContainer}`)
                    // the inverse family is the standout-card recipe; it has to hold too
                    const invText = contrast(p.inverseOnSurface, p.inverseSurface)
                    assert.isTrue(invText >= 4.5, `${tag} inverseOnSurface/inverseSurface ${invText}`)
                    const invAccent = contrast(p.inversePrimary, p.inverseSurface)
                    assert.isTrue(invAccent >= 3.0, `${tag} inversePrimary/inverseSurface ${invAccent}`)
                }
            }
        })

        test('the inverse tone runs opposite to the theme', () => {
            const light = paletteFactoryFor(PaletteModel.M3TonalSpot).palette(SOURCE, ThemeBrightness.Light)
            const dark = paletteFactoryFor(PaletteModel.M3TonalSpot).palette(SOURCE, ThemeBrightness.Dark)
            // a dark inverse surface in a light theme, and the reverse
            assert.isTrue(light.inverseSurface.luma < light.color(PaletteRole.Surface).luma,
                'light theme: inverse surface is darker than the surface')
            assert.isTrue(dark.inverseSurface.luma > dark.color(PaletteRole.Surface).luma,
                'dark theme: inverse surface is lighter than the surface')
        })

        test('every model produces a complete, usable palette', () => {
            const models: PaletteModel[] = [
                PaletteModel.M3TonalSpot, PaletteModel.M3Vibrant, PaletteModel.M3Expressive,
                PaletteModel.Neutral, PaletteModel.Monochrome,
            ]
            for (const model of models) {
                const p = paletteFactoryFor(model).palette(SOURCE, ThemeBrightness.Light)
                for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
                    const c = p.color(PaletteRole.fromValue(i))
                    assert.isTrue(c.alpha == 255, `${model} role ${i} is opaque`)
                }
                const onPrimary = contrast(p.onPrimary, p.primary)
                assert.isTrue(onPrimary >= 4.5, `${model} onPrimary/primary ${onPrimary}`)
            }
        })

        test('every vendor theme covers all roles in light and dark', () => {
            const vendors: PaletteModel[] = [
                PaletteModel.Oklch, PaletteModel.Leonardo, PaletteModel.Fluent,
                PaletteModel.Apple, PaletteModel.Spectrum, PaletteModel.MaterialKolor,
            ]
            for (const model of vendors) {
                for (let d = 0; d < 2; d++) {
                    const brightness = d == 0 ? ThemeBrightness.Light : ThemeBrightness.Dark
                    const p = paletteFactoryFor(model).palette(SOURCE, brightness)
                    const tag = `${model} ${brightness}`
                    for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
                        const c = p.color(PaletteRole.fromValue(i))
                        assert.isTrue(c.alpha == 255, `${tag} role ${i} is opaque`)
                    }
                    const onPrimary = contrast(p.onPrimary, p.primary)
                    assert.isTrue(onPrimary >= 4.5, `${tag} onPrimary/primary ${onPrimary}`)
                    const onSurface = contrast(p.onSurface, p.color(PaletteRole.Surface))
                    assert.isTrue(onSurface >= 4.5, `${tag} onSurface/surface ${onSurface}`)
                    const onContainer = contrast(p.color(PaletteRole.OnPrimaryContainer),
                        p.color(PaletteRole.PrimaryContainer))
                    assert.isTrue(onContainer >= 4.5, `${tag} onPrimaryContainer/primaryContainer ${onContainer}`)
                }
            }
        })

        test('build() wires the palette into a Theme', () => {
            // the model is optional: an ordinary triplet is just {primary, brightness}
            const triplet = new ThemeTriplet(SOURCE, ThemeBrightness.Dark)
            assert.equal(triplet.model, PaletteModel.M3TonalSpot, 'model defaults to the default scheme')
            const theme = triplet.theme()
            assert.isTrue(theme.isDark, 'isDark follows the triplet')
            const palette = triplet.palette()
            assert.isTrue(theme.colors.base.primary.equals(palette.primary), 'base.primary comes from the palette')
            assert.isTrue(theme.colors.foreground.button.equals(palette.onPrimary), 'button is onPrimary')
        })

        test('the emphasis ramp is not collapsed', () => {
            // the a2ui JSON path writes one value into all of foreground.level1..4;
            // going through the palette directly is where the ramp survives.
            // The ramp is carried in alpha, not in RGB -- and Color.luma is
            // alpha-blind, so comparing luma here would compare four equal values.
            const p = paletteFactoryFor(PaletteModel.M3TonalSpot).palette(SOURCE, ThemeBrightness.Light)
            const colors = p.toColors()
            const levels = [
                colors.foreground.level1.alpha, colors.foreground.level2.alpha,
                colors.foreground.level3.alpha, colors.foreground.level4.alpha,
            ]
            for (let i = 1; i < levels.length; i++) {
                assert.isTrue(levels[i - 1] > levels[i],
                    `level${i} (alpha ${levels[i - 1]}) should be stronger than level${i + 1} (alpha ${levels[i]})`)
            }
        })

        test('the container and inverse families survive into Colors', () => {
            for (let d = 0; d < 2; d++) {
                const brightness = d == 0 ? ThemeBrightness.Light : ThemeBrightness.Dark
                const p = paletteFactoryFor(PaletteModel.M3TonalSpot).palette(SOURCE, brightness)
                const colors = p.toColors()
                assert.isTrue(colors.container.primary.equals(p.color(PaletteRole.PrimaryContainer)),
                    'container.primary is primaryContainer')
                assert.isTrue(colors.container.onPrimary.equals(p.color(PaletteRole.OnPrimaryContainer)),
                    'container.onPrimary is onPrimaryContainer')
                assert.isTrue(colors.container.tertiary.equals(p.color(PaletteRole.TertiaryContainer)),
                    'container.tertiary is tertiaryContainer')
                assert.isTrue(colors.inverse.surface.equals(p.inverseSurface), 'inverse.surface')
                assert.isTrue(colors.inverse.onSurface.equals(p.inverseOnSurface), 'inverse.onSurface')
                assert.isTrue(colors.inverse.primary.equals(p.inversePrimary), 'inverse.primary')
                // the pairs have to read, or the family is decorative only
                const onContainer = contrast(colors.container.onPrimary, colors.container.primary)
                assert.isTrue(onContainer >= 4.5, `${brightness} container pair ${onContainer}`)
                const inInverse = contrast(colors.inverse.onSurface, colors.inverse.surface)
                assert.isTrue(inInverse >= 4.5, `${brightness} inverse pair ${inInverse}`)
            }
        })

        test('a chromatic source is usable and a grey is not', () => {
            assert.isTrue(isUsableSource(SOURCE), 'baseline purple has hue')
            assert.isFalse(isUsableSource(Color.gray(128)), 'a pure grey has no hue to derive from')
            assert.isFalse(isUsableSource(Color.White), 'white is not a source')
        })

        test('rotateLikeHct is calibrated, not a flat rotation', () => {
            // the reference's +60 in HCT lands between 31 and 97 degrees of HSL rotation
            let min = 1000.0
            let max = -1000.0
            for (let h = 0; h < 360; h += 10) {
                const rotated = rotateLikeHct(h.toDouble(), 60.0) - h.toDouble()
                min = Math.min(min, rotated)
                max = Math.max(max, rotated)
            }
            assert.isTrue(min < 40.0 && max > 80.0, `rotation spans ${min}..${max}`)
        })

        test('randomSeed always returns a usable source', () => {
            // The whole point of drawing at full saturation: every seed is one
            // the derivation accepts, so a caller never has to check. A grey
            // carries no hue, and the two colour systems involved invent
            // different ones for it.
            for (let i = 0; i < 64; i++) {
                assert.isTrue(isUsableSource(randomSeed()))
            }
        })

        test('randomSeedHex is the wire form of randomSeed', () => {
            for (let i = 0; i < 64; i++) {
                const hex = randomSeedHex()
                assert.isTrue(new RegExp('^#[0-9a-f]{6}$').test(hex), 'bad hex ' + hex)
                // @SuppressWarnings("redundant-non-null-assertion")
                assert.isTrue(isUsableSource(Color.parse(hex)!))
            }
        })

        test('randomSeed actually varies', () => {
            // A "random" seed that returned a constant would pass every test
            // above. 64 draws landing on one hue is not a coincidence.
            const hues = new Set<int>()
            for (let i = 0; i < 64; i++) {
                hues.add(Math.floor(colorToHsl(randomSeed()).hue).toInt())
            }
            assert.isTrue(hues.size > 32, 'only ' + hues.size.toString() + ' distinct hues in 64 draws')
        })

        test('ThemeTriplet.random derives a complete palette', () => {
            for (let i = 0; i < 8; i++) {
                const theme = ThemeTriplet.random(ThemeBrightness.Dark, PaletteModel.M3Expressive).theme()
                assert.isTrue(theme.isDark)
                const colors = theme.colors
                // Every family populated — a random seed must not land on one
                // the derivation cannot fill.
                assert.isTrue(colors.container.primary.alpha > 0)
                assert.isTrue(colors.inverse.surface.alpha > 0)
                assert.isTrue(colors.fixed.primary.alpha > 0)
                assert.isTrue(colors.scrim.color.alpha > 0)
            }
        })

    })
}
