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
 * The factory: a triplet — {primary colour, selection model, light/dark} — in,
 * a complete [ThemePalette] out.
 *
 * One class per model. Each model answers the same few questions about how the
 * secondary and tertiary hue families relate to the source, and each answer is a
 * single formula, so a model is a handful of lines. Everything else — the role
 * table, the tone ladder, the conversion — is shared.
 *
 * ```ets
 * const theme = paletteFactoryFor(PaletteModel.M3TonalSpot)
 *     .build(Color.Blue, ThemeBrightness.Dark)
 * ```
 */

import { Color } from '../graphics'
import { StyleBuilder } from './theme'
import { Theme } from './theme'
import { ThemeDescription } from './theme'
import {
    CielabColorModel,
    ColorModel,
    HSL,
    colorToHsl,
    hslToColor,
    PALETTE_ROLE_COUNT,
    PaletteId,
    PaletteModel,
    PaletteRole,
    PaletteSpec,
    ThemeBrightness,
    ThemePalette,
    roleSpecs,
} from './palette'

/**
 * The HSL rotation that approximates a rotation of `hctDegrees` in the reference's HCT
 * hue, indexed by the source's HSL hue / 10.
 *
 * The two hue coordinates are related by a non-linear map, so a flat rotation is
 * simply wrong: the reference's `+60` spans 31.8..96.7 degrees of HSL rotation
 * depending on the source hue, and using `+60` directly is off by up to 37
 * degrees — a larger error than either the tone or the chroma approximation.
 *
 * The table is measured at 60 degrees; other angles are scaled from it, which is
 * an approximation of an approximation but keeps the shape (the Expressive
 * model rotates the tertiary 240 degrees, and a flat 240 would land in the wrong
 * place entirely).
 *
 * TODO(reference): only one measured angle is available, and other angles are
 * scaled from it. The table stores the HSL rotation equivalent to an HCT rotation
 * of 60 degrees; a rotation of 240 is taken as four times that, which is not the
 * same thing. Measuring the table at each angle the models use would remove this.
 */
const HSL_ROTATION_PER_60: double[] = [
    34.9, 32.3, 36.8, 51.5, 77.0, 94.0,
    96.1, 94.1, 89.8, 84.0, 77.8, 71.6,
    63.9, 56.3, 49.7, 43.4, 38.4, 35.8,
    36.5, 44.6, 56.9, 68.6, 80.7, 86.1,
    86.3, 85.1, 83.7, 81.5, 77.9, 72.9,
    67.0, 61.4, 55.8, 50.2, 44.9, 39.9,
]

/** Rotates a source hue by `hctDegrees` of the reference hue, as an HSL rotation. */
export function rotateLikeHct(sourceHue: double, hctDegrees: double): double {
    const wrapped = ((sourceHue % 360.0) + 360.0) % 360.0
    const index = Math.floor(wrapped / 10.0).toInt() % HSL_ROTATION_PER_60.length
    return wrapped + HSL_ROTATION_PER_60[index] * (hctDegrees / 60.0)
}

/**
 * The error palette is a fixed hue and chroma rather than something
 * derived from the source. The reference states it as HCT hue 25, which is HSL hue 0 —
 * feeding 25 into an HSL hue slot produces orange where the reference has red.
 *
 * TODO(reference): 0 is a hand-calibrated stand-in for that hue, not a derivation.
 */
const ERROR_HSL_HUE: double = 0.0
const ERROR_CHROMA: double = 84.0

/** Derives a palette from a triplet. One subclass per selection model. */
export abstract class PaletteFactory {
    readonly model: PaletteModel
    protected readonly colorModel: ColorModel

    protected constructor(model: PaletteModel, colorModel: ColorModel) {
        this.model = model
        this.colorModel = colorModel
    }

    // ---- one formula each; the whole of what a model decides ----

    /** The secondary family's hue, relative to the source. */
    protected abstract secondaryHue(sourceHue: double): double
    /** The tertiary family's hue, relative to the source. */
    protected abstract tertiaryHue(sourceHue: double): double
    /** Primary chroma. The models range from 0 to 200 here. */
    protected abstract primaryChroma(): double
    protected abstract secondaryChroma(): double
    protected abstract tertiaryChroma(): double
    protected abstract neutralChroma(): double
    protected abstract neutralVariantChroma(): double

    /** The six tonal palettes, in [PaletteId] order. */
    palettes(sourceHue: double): PaletteSpec[] {
        const specs: PaletteSpec[] = []
        specs.push(new PaletteSpec(sourceHue, this.primaryChroma()))
        specs.push(new PaletteSpec(this.secondaryHue(sourceHue), this.secondaryChroma()))
        specs.push(new PaletteSpec(this.tertiaryHue(sourceHue), this.tertiaryChroma()))
        specs.push(new PaletteSpec(sourceHue, this.neutralChroma()))
        specs.push(new PaletteSpec(sourceHue, this.neutralVariantChroma()))
        specs.push(new PaletteSpec(ERROR_HSL_HUE, ERROR_CHROMA))
        return specs
    }

    /**
     * The complete role set. Every role is a (palette, tone) pair, so this is the
     * role table applied to the model's palettes — no per-role code at all.
     */
    palette(source: Color, brightness: ThemeBrightness): ThemePalette {
        const sourceHue = colorToHsl(source).hue
        const specs = this.palettes(sourceHue)
        const table = roleSpecs()
        const colors: Color[] = []
        for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
            const role = table[i]
            const spec = specs[role.palette.valueOf()]
            const tone = brightness == ThemeBrightness.Dark ? role.darkTone : role.lightTone
            colors.push(this.colorModel.resolve(spec.hue, spec.chroma, tone))
        }
        return new ThemePalette(brightness, this.model, source, colors)
    }

    /**
     * A themed subtree root. `extraBuilders` is additive, the same contract
     * `createOhosTheme` exposes — [Theme]'s constructor applies the framework's
     * own builders first and appends whatever is passed here.
     */
    build(source: Color, brightness: ThemeBrightness,
          extraBuilders?: Array<StyleBuilder>): Theme {
        const palette = this.palette(source, brightness)
        const description = new ThemeDescription(palette.toColors())
        return new Theme(description, palette.isDark, extraBuilders)
    }
}

/** Secondary shares the source hue, tertiary is rotated. The default. */
export class M3TonalSpotFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.M3TonalSpot, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return sourceHue }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 60.0) }
    protected primaryChroma(): double { return 36.0 }
    protected secondaryChroma(): double { return 16.0 }
    protected tertiaryChroma(): double { return 24.0 }
    protected neutralChroma(): double { return 6.0 }
    protected neutralVariantChroma(): double { return 8.0 }
}

/** TonalSpot's shape at far higher chroma. */
export class M3VibrantFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.M3Vibrant, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 16.0) }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 60.0) }
    protected primaryChroma(): double { return 200.0 }
    protected secondaryChroma(): double { return 24.0 }
    protected tertiaryChroma(): double { return 32.0 }
    protected neutralChroma(): double { return 10.0 }
    protected neutralVariantChroma(): double { return 12.0 }
}

/** The tertiary pushed further round the wheel. */
export class M3ExpressiveFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.M3Expressive, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 120.0) }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 240.0) }
    protected primaryChroma(): double { return 40.0 }
    protected secondaryChroma(): double { return 24.0 }
    protected tertiaryChroma(): double { return 32.0 }
    protected neutralChroma(): double { return 22.0 }
    protected neutralVariantChroma(): double { return 30.0 }
}

/** Near-neutral: the hue survives, the colourfulness does not. */
export class NeutralFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Neutral, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return sourceHue }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 60.0) }
    protected primaryChroma(): double { return 12.0 }
    protected secondaryChroma(): double { return 8.0 }
    protected tertiaryChroma(): double { return 16.0 }
    protected neutralChroma(): double { return 4.0 }
    protected neutralVariantChroma(): double { return 8.0 }
}

/** No chroma at all. The role set survives; every colour is a grey. */
export class MonochromeFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Monochrome, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return sourceHue }
    protected tertiaryHue(sourceHue: double): double { return sourceHue }
    protected primaryChroma(): double { return 0.0 }
    protected secondaryChroma(): double { return 0.0 }
    protected tertiaryChroma(): double { return 0.0 }
    protected neutralChroma(): double { return 0.0 }
    protected neutralVariantChroma(): double { return 0.0 }
}

// ============================================================================
// Vendor themes
//
// Ports of the palettes other tools and vendors ship, expressed on the same
// six palettes and 49-role table. The reference (Material 3) models above
// differ in hue and chroma only; two of these go further: [LeonardoFactory]
// re-solves its text roles for a contrast target, and [SpectrumFactory] pins
// the secondary and tertiary to fixed semantic hues. See VENDOR_THEMES.md.
// ============================================================================

/** OKLCH / Tailwind v4: chroma is carried into dark mode rather than dialled down. */
export class OklchFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Oklch, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return sourceHue }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 30.0) }
    protected primaryChroma(): double { return 200.0 }
    protected secondaryChroma(): double { return 140.0 }
    protected tertiaryChroma(): double { return 160.0 }
    protected neutralChroma(): double { return 12.0 }
    protected neutralVariantChroma(): double { return 16.0 }
}

/** One (text role, field role, target ratio) pair of the Leonardo contrast curve. */
class ContrastTarget {
    readonly role: PaletteRole
    readonly reference: PaletteRole
    readonly target: double
    constructor(role: PaletteRole, reference: PaletteRole, target: double) {
        this.role = role
        this.reference = reference
        this.target = target
    }
}

/**
 * Leonardo.io / Huetone: instead of reading a fixed tone from the role table,
 * every text role is re-solved so its colour meets a target contrast ratio
 * against the field it sits on. The hue and chroma stay the palette's; only the
 * tone moves, and only as far as it has to — dark text is left as light as the
 * target allows, light text as dark as it allows.
 *
 * The palette otherwise follows the shared role table, so all 49 roles are
 * still produced in both brightnesses; the on-roles simply carry a solved tone
 * rather than a tabulated one.
 */
export class LeonardoFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Leonardo, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 24.0) }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 48.0) }
    protected primaryChroma(): double { return 160.0 }
    protected secondaryChroma(): double { return 80.0 }
    protected tertiaryChroma(): double { return 90.0 }
    protected neutralChroma(): double { return 6.0 }
    protected neutralVariantChroma(): double { return 8.0 }

    palette(source: Color, brightness: ThemeBrightness): ThemePalette {
        const sourceHue = colorToHsl(source).hue
        const specs = this.palettes(sourceHue)
        const table = roleSpecs()
        const colors: Color[] = []
        for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
            const role = table[i]
            const spec = specs[role.palette.valueOf()]
            const tone = brightness == ThemeBrightness.Dark ? role.darkTone : role.lightTone
            colors.push(this.colorModel.resolve(spec.hue, spec.chroma, tone))
        }
        for (const pair of LeonardoFactory.contrastCurve()) {
            const spec = specs[table[pair.role.valueOf()].palette.valueOf()]
            const reference = colors[pair.reference.valueOf()]
            // dark text on a light field, or light text on a dark one
            colors[pair.role.valueOf()] =
                this.solveOnTone(spec.hue, spec.chroma, reference, pair.target, reference.luma >= 0.5)
        }
        return new ThemePalette(brightness, this.model, source, colors)
    }

    /**
     * Bisects the tone so the resolved colour meets `target` against `reference`.
     * When `darker` the text is dark on a light field, so contrast rises as tone
     * falls; otherwise it is light on a dark field and contrast rises with tone.
     * Returns the boundary tone that just reaches the target, in the direction of
     * the reference, so the text is never darker or lighter than it must be.
     */
    private solveOnTone(hue: double, chroma: double, reference: Color,
                        target: double, darker: boolean): Color {
        let lo = 0.0
        let hi = 100.0
        for (let i = 0; i < 32; i++) {
            const mid = (lo + hi) / 2.0
            const ratio = this.colorModel.resolve(hue, chroma, mid).contrastWith(reference)
            if (darker) {
                if (ratio >= target) {
                    lo = mid
                } else {
                    hi = mid
                }
            } else {
                if (ratio >= target) {
                    hi = mid
                } else {
                    lo = mid
                }
            }
        }
        return this.colorModel.resolve(hue, chroma, darker ? lo : hi)
    }

    private static contrastCurve(): ContrastTarget[] {
        return [
            // text on solid fills — 4.5:1
            new ContrastTarget(PaletteRole.OnPrimary, PaletteRole.Primary, 4.5),
            new ContrastTarget(PaletteRole.OnPrimaryContainer, PaletteRole.PrimaryContainer, 4.5),
            new ContrastTarget(PaletteRole.OnSecondary, PaletteRole.Secondary, 4.5),
            new ContrastTarget(PaletteRole.OnSecondaryContainer, PaletteRole.SecondaryContainer, 4.5),
            new ContrastTarget(PaletteRole.OnTertiary, PaletteRole.Tertiary, 4.5),
            new ContrastTarget(PaletteRole.OnTertiaryContainer, PaletteRole.TertiaryContainer, 4.5),
            new ContrastTarget(PaletteRole.OnError, PaletteRole.Error, 4.5),
            new ContrastTarget(PaletteRole.OnErrorContainer, PaletteRole.ErrorContainer, 4.5),
            new ContrastTarget(PaletteRole.OnSurfaceVariant, PaletteRole.SurfaceVariant, 4.5),
            new ContrastTarget(PaletteRole.OnPrimaryFixedVariant, PaletteRole.PrimaryFixedDim, 4.5),
            new ContrastTarget(PaletteRole.OnSecondaryFixedVariant, PaletteRole.SecondaryFixedDim, 4.5),
            new ContrastTarget(PaletteRole.OnTertiaryFixedVariant, PaletteRole.TertiaryFixedDim, 4.5),
            new ContrastTarget(PaletteRole.InverseOnSurface, PaletteRole.InverseSurface, 4.5),
            // body text — 7:1 (AAA)
            new ContrastTarget(PaletteRole.OnSurface, PaletteRole.Surface, 7.0),
            new ContrastTarget(PaletteRole.OnBackground, PaletteRole.Background, 7.0),
            new ContrastTarget(PaletteRole.OnPrimaryFixed, PaletteRole.PrimaryFixed, 7.0),
            new ContrastTarget(PaletteRole.OnSecondaryFixed, PaletteRole.SecondaryFixed, 7.0),
            new ContrastTarget(PaletteRole.OnTertiaryFixed, PaletteRole.TertiaryFixed, 7.0),
        ]
    }
}

/** Microsoft Fluent: low-chroma, Mica-tinted surfaces around a single accent. */
export class FluentFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Fluent, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return sourceHue }
    protected tertiaryHue(sourceHue: double): double { return sourceHue }
    protected primaryChroma(): double { return 60.0 }
    protected secondaryChroma(): double { return 16.0 }
    protected tertiaryChroma(): double { return 16.0 }
    protected neutralChroma(): double { return 3.0 }
    protected neutralVariantChroma(): double { return 4.0 }
}

/** Apple HIG: pure-neutral surfaces and a single vivid accent for all three families. */
export class AppleFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Apple, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return sourceHue }
    protected tertiaryHue(sourceHue: double): double { return sourceHue }
    protected primaryChroma(): double { return 200.0 }
    protected secondaryChroma(): double { return 200.0 }
    protected tertiaryChroma(): double { return 200.0 }
    protected neutralChroma(): double { return 0.0 }
    protected neutralVariantChroma(): double { return 0.0 }
}

/** Adobe Spectrum 2: accessibility-first, multi-hue semantic tokens. */
export class SpectrumFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.Spectrum, colorModel)
    }
    // Spectrum's informative (blue) and positive (green) are semantic, so they
    // are fixed rather than derived from the source.
    protected secondaryHue(sourceHue: double): double { return 240.0 }
    protected tertiaryHue(sourceHue: double): double { return 150.0 }
    protected primaryChroma(): double { return 120.0 }
    protected secondaryChroma(): double { return 100.0 }
    protected tertiaryChroma(): double { return 100.0 }
    protected neutralChroma(): double { return 4.0 }
    protected neutralVariantChroma(): double { return 6.0 }
}

/** MaterialKolor: a forced rainbow rotation of the secondary and tertiary. */
export class MaterialKolorFactory extends PaletteFactory {
    constructor(colorModel: ColorModel = new CielabColorModel()) {
        super(PaletteModel.MaterialKolor, colorModel)
    }
    protected secondaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 120.0) }
    protected tertiaryHue(sourceHue: double): double { return rotateLikeHct(sourceHue, 240.0) }
    protected primaryChroma(): double { return 200.0 }
    protected secondaryChroma(): double { return 120.0 }
    protected tertiaryChroma(): double { return 120.0 }
    protected neutralChroma(): double { return 10.0 }
    protected neutralVariantChroma(): double { return 12.0 }
}

/**
 * The factory for a model. Defaults to the default scheme and colour model.
 *
 * TODO(reference): the reference defines more selection models than the five M3
 * schemes below — content, fidelity, rainbow, fruit-salad and android among
 * them — and several of those differ in how much of the *source* they keep
 * rather than only in hue and chroma. None of them are implemented.
 */
export function paletteFactoryFor(model: PaletteModel = PaletteModel.M3TonalSpot,
                                  colorModel: ColorModel = new CielabColorModel()): PaletteFactory {
    switch (model) {
        case PaletteModel.M3TonalSpot: return new M3TonalSpotFactory(colorModel)
        case PaletteModel.M3Vibrant: return new M3VibrantFactory(colorModel)
        case PaletteModel.M3Expressive: return new M3ExpressiveFactory(colorModel)
        case PaletteModel.Neutral: return new NeutralFactory(colorModel)
        case PaletteModel.Monochrome: return new MonochromeFactory(colorModel)
        case PaletteModel.Oklch: return new OklchFactory(colorModel)
        case PaletteModel.Leonardo: return new LeonardoFactory(colorModel)
        case PaletteModel.Fluent: return new FluentFactory(colorModel)
        case PaletteModel.Apple: return new AppleFactory(colorModel)
        case PaletteModel.Spectrum: return new SpectrumFactory(colorModel)
        case PaletteModel.MaterialKolor: return new MaterialKolorFactory(colorModel)
    }
    return new M3TonalSpotFactory(colorModel)
}

// ============================================================================
// Triplet
// ============================================================================

/**
 * The input vector in one value: {primary colour, selection model, light/dark}.
 * Everything above takes these three separately; this exists so they can be
 * passed and stored as one thing.
 */
/**
 * A seed colour chosen at random: a hue uniform over the wheel, at full
 * saturation.
 *
 * Saturation is not a coin toss. The derivation reads only the *hue* — tone and
 * chroma come from the role table — so a desaturated seed produces the same
 * scheme as its saturated twin, while a grey one carries no hue at all and
 * [isUsableSource] refuses it. Full saturation is the one choice that keeps
 * every seed a seed.
 *
 * Which models are worth choosing between, and which brightness a given surface
 * wants, are the caller's policy — this is only the colour.
 */
export function randomSeed(): Color {
    return Color.hsv(Math.random() * 360.0, 1.0, 1.0)
}

/** [randomSeed] in the `#RRGGBB` form a theme's `primaryColor` takes on the wire. */
export function randomSeedHex(): string {
    const seed = randomSeed()
    const channel = (value: Double): string => {
        const hex = Math.round(value).toInt().toString(16)
        return hex.length < 2 ? '0' + hex : hex
    }
    return '#' + channel(seed.red) + channel(seed.green) + channel(seed.blue)
}

export class ThemeTriplet {
    /**
     * A triplet with a randomly chosen seed. Brightness and model stay the
     * caller's, because neither is a function of the colour: a lit board in a dim
     * room and a phone in daylight want different ones.
     */
    static random(brightness: ThemeBrightness,
                  model: PaletteModel = PaletteModel.M3TonalSpot): ThemeTriplet {
        return new ThemeTriplet(randomSeed(), brightness, model)
    }

    readonly primary: Color
    readonly brightness: ThemeBrightness
    /** Defaults to the default scheme, so an ordinary triplet is just two values. */
    readonly model: PaletteModel

    constructor(primary: Color,
                brightness: ThemeBrightness,
                model: PaletteModel = PaletteModel.M3TonalSpot) {
        this.primary = primary
        this.brightness = brightness
        this.model = model
    }

    /** Derives the role set. */
    palette(colorModel?: ColorModel): ThemePalette {
        return paletteFactoryFor(this.model, colorModel).palette(this.primary, this.brightness)
    }

    /** Derives the role set and wraps it in a usable [Theme]. */
    theme(extraBuilders?: Array<StyleBuilder>): Theme {
        return paletteFactoryFor(this.model).build(this.primary, this.brightness, extraBuilders)
    }
}
