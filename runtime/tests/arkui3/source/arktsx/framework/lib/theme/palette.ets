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
 * Role derivation from a triplet — {primary colour, selection model,
 * light/dark} — computed in HSL.
 *
 * The structure is the reference scheme's: six tonal palettes, and every one of the 49
 * designer-facing roles is a (palette, tone) pair. Only the colour space differs.
 * The reference works in HCT (CAM16 hue/chroma + CIELAB L*); this works in HSL, because
 * bringing in CAM16 would mean a ~1,400-line port whose difficult half is the
 * gamut solver.
 *
 * The consequence is that HSL *approximates* the perceptual model, and the
 * approximation is deliberately confined to one place — `ColorModel` — so it can
 * be measured and, if it ever matters, swapped:
 *
 *   - HCT's *tone* IS CIELAB L*, so `CielabColorModel` pins tone exactly.
 *   - HCT's *chroma* is approximated by CIELAB C*ab (same treatment).
 *   - HCT's *hue* is approximated by the HSL hue, and the two are related by a
 *     non-linear map. `PaletteFactory` carries a calibration table for the one
 *     place that matters most — the tertiary rotation — because a flat `+60` in
 *     HSL is wrong by up to 37 degrees.
 *
 * Measured against the reference implementation over 36 primaries: mean ΔE76
 * 2.98 (p95 8.1) on chromatic sources. Achromatic sources diverge completely and
 * are the caller's problem — see `isUsableSource` — because a colour with no hue
 * has no hue to agree on.
 *
 * TODO(reference): the places this departs from the reference model, each also
 * marked TODO(reference) at its own site:
 *   - hue, chroma and tone are HSL and CIELAB values, not HCT ones
 *   - five selection models of the reference's set are implemented
 *   - no gamut solver: an out-of-gamut chroma is silently unreachable
 *   - no contrast-level tone adjustment (the reference raises or lowers tones
 *     to hit a contrast target; here the tones are fixed by the role table)
 *   - the `*Dim` roles and the palette key colours are not produced
 *   - elevation is not tonal. The reference expresses it by tinting an elevated
 *     surface toward the primary (`surfaceTint`, at levels 0..5); the framework
 *     draws a drop shadow instead. `surfaceTint` is derived here but has no slot
 *     in Colors to land in, so the tonal half of elevation is unavailable.
 */

import { Color } from '../graphics'
import { clamp } from '../utils'
import { Colors, DarkThemeColors, LightThemeColors } from './colors'

/** Light or dark. The third element of the triplet. */
export enum ThemeBrightness {
    Light,
    Dark,
}

/**
 * How the secondary and tertiary hue families are selected. The second element
 * of the triplet.
 *
 * The first five are the reference (Material 3) schemes — they differ in chroma
 * as much as in hue — and are named with an `M3` prefix so they do not claim the
 * plain name. The rest are vendor and tool themes, ported onto the same six
 * palettes and 49-role table; each is documented in VENDOR_THEMES.md.
 */
export enum PaletteModel {
    /** Material 3 tonal spot: secondary shares the source hue, tertiary is rotated. The default. */
    M3TonalSpot,
    /** Material 3 vibrant: same shape, far more chroma. */
    M3Vibrant,
    /** Material 3 expressive: same shape, tertiary pushed further. */
    M3Expressive,
    /** Material 3 neutral: the hue survives, the colourfulness does not. */
    Neutral,
    /** Material 3 monochrome: no chroma at all. */
    Monochrome,
    /** OKLCH / Tailwind v4: chroma is carried into dark mode rather than dialled down. */
    Oklch,
    /** Leonardo.io / Huetone: tones solved so text meets a contrast target. */
    Leonardo,
    /** Microsoft Fluent: low-chroma, Mica-tinted surfaces around one accent. */
    Fluent,
    /** Apple HIG: neutral surfaces and a single vivid accent. */
    Apple,
    /** Adobe Spectrum 2: accessibility-first, multi-hue semantic tokens. */
    Spectrum,
    /** MaterialKolor: a forced rainbow rotation of the secondary and tertiary. */
    MaterialKolor,
}

/** The six tonal palettes every model derives. */
export enum PaletteId {
    Primary,
    Secondary,
    Tertiary,
    Neutral,
    NeutralVariant,
    Error,
}

/**
 * The 49 designer-facing roles — the ones a component can ask for.
 * Excludes the six palette key colours and the four `*Dim` variants,
 * which are implementation detail rather than something a widget names.
 */
export enum PaletteRole {
    Primary,
    OnPrimary,
    PrimaryContainer,
    OnPrimaryContainer,
    InversePrimary,
    PrimaryFixed,
    PrimaryFixedDim,
    OnPrimaryFixed,
    OnPrimaryFixedVariant,
    Secondary,
    OnSecondary,
    SecondaryContainer,
    OnSecondaryContainer,
    SecondaryFixed,
    SecondaryFixedDim,
    OnSecondaryFixed,
    OnSecondaryFixedVariant,
    Tertiary,
    OnTertiary,
    TertiaryContainer,
    OnTertiaryContainer,
    TertiaryFixed,
    TertiaryFixedDim,
    OnTertiaryFixed,
    OnTertiaryFixedVariant,
    Error,
    OnError,
    ErrorContainer,
    OnErrorContainer,
    Background,
    OnBackground,
    Surface,
    SurfaceDim,
    SurfaceBright,
    SurfaceContainerLowest,
    SurfaceContainerLow,
    SurfaceContainer,
    SurfaceContainerHigh,
    SurfaceContainerHighest,
    OnSurface,
    SurfaceVariant,
    OnSurfaceVariant,
    Outline,
    OutlineVariant,
    InverseSurface,
    InverseOnSurface,
    Shadow,
    Scrim,
    SurfaceTint,
    /*
    The four "dim" roles: each is its base role pinned a fixed tone delta *darker*,
    in the same palette. They are not redundant darker shades -- the delta is the
    invariant, which is what makes them useful for two related surfaces that must
    never collapse into each other.
    */
    PrimaryDim,
    SecondaryDim,
    TertiaryDim,
    ErrorDim,
}

/** Number of members in [PaletteRole]. */
export const PALETTE_ROLE_COUNT: int = 53

// ============================================================================
// HSL
// ============================================================================

/** A colour in HSL. Hue in degrees, saturation and lightness in [0, 1]. */
export class HSL {
    readonly hue: double
    readonly saturation: double
    readonly lightness: double

    constructor(hue: double, saturation: double, lightness: double) {
        this.hue = hue
        this.saturation = saturation
        this.lightness = lightness
    }
}

function sanitizeDegrees(degrees: double): double {
    const wrapped = degrees % 360.0
    return wrapped < 0.0 ? wrapped + 360.0 : wrapped
}

function hueToChannel(p: double, q: double, t: double): double {
    let shifted = t
    if (shifted < 0.0) shifted += 1.0
    if (shifted > 1.0) shifted -= 1.0
    if (shifted < 1.0 / 6.0) return p + (q - p) * 6.0 * shifted
    if (shifted < 1.0 / 2.0) return q
    if (shifted < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - shifted) * 6.0
    return p
}

/** Builds a colour from HSL. Hue wraps; saturation and lightness clamp. */
export function hslToColor(hue: double, saturation: double, lightness: double): Color {
    const h = sanitizeDegrees(hue) / 360.0
    const s = clamp(saturation, 0.0, 1.0)
    const l = clamp(lightness, 0.0, 1.0)
    if (s == 0.0) {
        const gray = Math.round(l * 255.0).toInt()
        return Color.rgb(gray, gray, gray)
    }
    const q = l < 0.5 ? l * (1.0 + s) : l + s - l * s
    const p = 2.0 * l - q
    const red = clamp(hueToChannel(p, q, h + 1.0 / 3.0), 0.0, 1.0)
    const green = clamp(hueToChannel(p, q, h), 0.0, 1.0)
    const blue = clamp(hueToChannel(p, q, h - 1.0 / 3.0), 0.0, 1.0)
    return Color.rgb(
        Math.round(red * 255.0).toInt(),
        Math.round(green * 255.0).toInt(),
        Math.round(blue * 255.0).toInt())
}

/** Splits a colour into HSL. */
export function colorToHsl(color: Color): HSL {
    const r = color.red.toDouble() / 255.0
    const g = color.green.toDouble() / 255.0
    const b = color.blue.toDouble() / 255.0
    const max = Math.max(r, Math.max(g, b))
    const min = Math.min(r, Math.min(g, b))
    const lightness = (max + min) / 2.0
    const delta = max - min
    if (delta == 0.0) return new HSL(0.0, 0.0, lightness)
    const saturation = lightness > 0.5 ? delta / (2.0 - max - min) : delta / (max + min)
    let hue: double
    if (max == r) {
        hue = ((g - b) / delta) % 6.0
    } else if (max == g) {
        hue = (b - r) / delta + 2.0
    } else {
        hue = (r - g) / delta + 4.0
    }
    return new HSL(sanitizeDegrees(hue * 60.0), saturation, lightness)
}

// ============================================================================
// CIELAB — the only reason it is here is that HCT's tone IS its L*
// ============================================================================

function srgbToLinear(channel: double): double {
    return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4)
}

function labCurve(t: double): double {
    return t > 0.008856 ? Math.cbrt(t) : (7.787 * t + 16.0 / 116.0)
}

/** CIELAB lightness of a colour, D65. Equals HCT tone. */
export function colorToTone(color: Color): double {
    const r = srgbToLinear(color.red.toDouble() / 255.0)
    const g = srgbToLinear(color.green.toDouble() / 255.0)
    const b = srgbToLinear(color.blue.toDouble() / 255.0)
    const y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    return 116.0 * labCurve(y) - 16.0
}

/**
 * CIELAB chroma (C*ab) of a colour.
 *
 * TODO(reference): HCT chroma is CAM16 chroma. C*ab tracks it well through the
 * mid hues and worst in blue, which is the reason CAM16 exists at all.
 */
export function colorToChroma(color: Color): double {
    const r = srgbToLinear(color.red.toDouble() / 255.0)
    const g = srgbToLinear(color.green.toDouble() / 255.0)
    const b = srgbToLinear(color.blue.toDouble() / 255.0)
    const x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
    const y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    const z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
    const fx = labCurve(x)
    const fy = labCurve(y)
    const fz = labCurve(z)
    const a = 500.0 * (fx - fy)
    const bb = 200.0 * (fy - fz)
    return Math.sqrt(a * a + bb * bb)
}

// ============================================================================
// Colour models — where the approximation lives
// ============================================================================

/** Turns a (hue, chroma, tone) triple into an sRGB colour. */
export interface ColorModel {
    resolve(hue: double, chroma: double, tone: double): Color
}

/**
 * HSL corrected against CIELAB: lightness is solved so L* equals the reference's
 * tone, and saturation so C*ab equals its chroma. The hue stays an HSL hue, so a
 * source's hue survives untouched and the correction is confined to the axes that
 * are actually wrong.
 *
 * A direct mapping — tone read as HSL lightness, chroma as HSL saturation — was
 * tried and removed rather than kept as an option: it misses tone by up to 8.7 L*
 * at blue, costs nothing less at runtime, and had no caller that wanted it.
 *
 * TODO(reference): the hue is an HSL hue, not an HCT one, and the chroma is
 * CIELAB C*ab, not CAM16 chroma. Both are approximations of the reference model;
 * see `rotateLikeHct` for the hue correction and the file header for the rest.
 *
 * L* rises monotonically with lightness at fixed hue and saturation, and chroma
 * rises monotonically with saturation at fixed hue and L*, so nested bisection
 * converges. Saturation moves L*, which is why lightness is re-solved inside.
 */
export class CielabColorModel implements ColorModel {
    private static readonly STEPS: int = 24

    resolve(hue: double, chroma: double, tone: double): Color {
        let low = 0.0
        let high = 1.0
        for (let i = 0; i < CielabColorModel.STEPS; i++) {
            const mid = (low + high) / 2.0
            if (colorToChroma(hslToColor(hue, mid, this.lightnessFor(hue, mid, tone))) < chroma) {
                low = mid
            } else {
                high = mid
            }
        }
        const saturation = (low + high) / 2.0
        return hslToColor(hue, saturation, this.lightnessFor(hue, saturation, tone))
    }

    /** Lightness at which L* equals `tone`, for a fixed hue and saturation. */
    private lightnessFor(hue: double, saturation: double, tone: double): double {
        let low = 0.0
        let high = 1.0
        for (let i = 0; i < CielabColorModel.STEPS; i++) {
            const mid = (low + high) / 2.0
            if (colorToTone(hslToColor(hue, saturation, mid)) < tone) {
                low = mid
            } else {
                high = mid
            }
        }
        return (low + high) / 2.0
    }
}

// ============================================================================
// Roles
// ============================================================================

/** One tonal palette: a hue and a chroma. Tones vary across it. */
export class PaletteSpec {
    readonly hue: double
    readonly chroma: double

    constructor(hue: double, chroma: double) {
        this.hue = hue
        this.chroma = chroma
    }
}

/** One role: the palette it draws from, and the tone it takes per brightness. */
export class RoleSpec {
    readonly role: PaletteRole
    readonly palette: PaletteId
    readonly lightTone: double
    readonly darkTone: double

    constructor(role: PaletteRole, palette: PaletteId, lightTone: double, darkTone: double) {
        this.role = role
        this.palette = palette
        this.lightTone = lightTone
        this.darkTone = darkTone
    }
}

const P = PaletteId.Primary
const S = PaletteId.Secondary
const T = PaletteId.Tertiary
const N = PaletteId.Neutral
const V = PaletteId.NeutralVariant
const E = PaletteId.Error

/**
 * The role table: which palette each role draws from, and the tone it
 * takes in each brightness. The tones are the reference's; the `*Fixed` roles deliberately
 * take the same tone in both brightnesses, which is what "fixed" means.
 */
const ROLE_SPECS: RoleSpec[] = [
    // surface family
    new RoleSpec(PaletteRole.Background, N, 98.0, 6.0),
    new RoleSpec(PaletteRole.OnBackground, N, 10.0, 90.0),
    new RoleSpec(PaletteRole.Surface, N, 98.0, 6.0),
    new RoleSpec(PaletteRole.SurfaceDim, N, 87.0, 6.0),
    new RoleSpec(PaletteRole.SurfaceBright, N, 98.0, 24.0),
    new RoleSpec(PaletteRole.SurfaceContainerLowest, N, 100.0, 4.0),
    new RoleSpec(PaletteRole.SurfaceContainerLow, N, 96.0, 10.0),
    new RoleSpec(PaletteRole.SurfaceContainer, N, 94.0, 12.0),
    new RoleSpec(PaletteRole.SurfaceContainerHigh, N, 92.0, 17.0),
    new RoleSpec(PaletteRole.SurfaceContainerHighest, N, 90.0, 22.0),
    new RoleSpec(PaletteRole.OnSurface, N, 10.0, 90.0),
    new RoleSpec(PaletteRole.SurfaceVariant, V, 90.0, 30.0),
    new RoleSpec(PaletteRole.OnSurfaceVariant, V, 30.0, 80.0),
    new RoleSpec(PaletteRole.Outline, V, 50.0, 60.0),
    new RoleSpec(PaletteRole.OutlineVariant, V, 80.0, 30.0),
    new RoleSpec(PaletteRole.InverseSurface, N, 20.0, 90.0),
    new RoleSpec(PaletteRole.InverseOnSurface, N, 95.0, 20.0),
    new RoleSpec(PaletteRole.Shadow, N, 0.0, 0.0),
    new RoleSpec(PaletteRole.Scrim, N, 0.0, 0.0),
    new RoleSpec(PaletteRole.SurfaceTint, P, 40.0, 80.0),
    // primary family
    new RoleSpec(PaletteRole.Primary, P, 40.0, 80.0),
    new RoleSpec(PaletteRole.OnPrimary, P, 100.0, 20.0),
    new RoleSpec(PaletteRole.PrimaryContainer, P, 90.0, 30.0),
    new RoleSpec(PaletteRole.OnPrimaryContainer, P, 30.0, 90.0),
    new RoleSpec(PaletteRole.InversePrimary, P, 80.0, 40.0),
    new RoleSpec(PaletteRole.PrimaryFixed, P, 90.0, 90.0),
    new RoleSpec(PaletteRole.PrimaryFixedDim, P, 80.0, 80.0),
    new RoleSpec(PaletteRole.OnPrimaryFixed, P, 10.0, 10.0),
    new RoleSpec(PaletteRole.OnPrimaryFixedVariant, P, 30.0, 30.0),
    // secondary family
    new RoleSpec(PaletteRole.Secondary, S, 40.0, 80.0),
    new RoleSpec(PaletteRole.OnSecondary, S, 100.0, 20.0),
    new RoleSpec(PaletteRole.SecondaryContainer, S, 90.0, 30.0),
    new RoleSpec(PaletteRole.OnSecondaryContainer, S, 30.0, 90.0),
    new RoleSpec(PaletteRole.SecondaryFixed, S, 90.0, 90.0),
    new RoleSpec(PaletteRole.SecondaryFixedDim, S, 80.0, 80.0),
    new RoleSpec(PaletteRole.OnSecondaryFixed, S, 10.0, 10.0),
    new RoleSpec(PaletteRole.OnSecondaryFixedVariant, S, 30.0, 30.0),
    // tertiary family
    new RoleSpec(PaletteRole.Tertiary, T, 40.0, 80.0),
    new RoleSpec(PaletteRole.OnTertiary, T, 100.0, 20.0),
    new RoleSpec(PaletteRole.TertiaryContainer, T, 90.0, 30.0),
    new RoleSpec(PaletteRole.OnTertiaryContainer, T, 30.0, 90.0),
    new RoleSpec(PaletteRole.TertiaryFixed, T, 90.0, 90.0),
    new RoleSpec(PaletteRole.TertiaryFixedDim, T, 80.0, 80.0),
    new RoleSpec(PaletteRole.OnTertiaryFixed, T, 10.0, 10.0),
    new RoleSpec(PaletteRole.OnTertiaryFixedVariant, T, 30.0, 30.0),
    // error family
    new RoleSpec(PaletteRole.Error, E, 40.0, 80.0),
    new RoleSpec(PaletteRole.OnError, E, 100.0, 20.0),
    new RoleSpec(PaletteRole.ErrorContainer, E, 90.0, 30.0),
    new RoleSpec(PaletteRole.OnErrorContainer, E, 30.0, 90.0),
    // Dim roles. The reference computes their tone as "the tone that maximises
    // chroma within a band", constrained to stay 5 darker than the base by a
    // ToneDeltaPair. The delta is the invariant and the computed tone is the
    // implementation, so these take the definition: base tone - 5.
    //
    // TODO(reference): the reference's computed tone can differ by a few tones
    // from base-5 (measured 77 against 75 for primary in dark), because it is
    // optimising chroma subject to the delta rather than taking the delta alone.
    new RoleSpec(PaletteRole.PrimaryDim, P, 35.0, 75.0),
    new RoleSpec(PaletteRole.SecondaryDim, S, 35.0, 75.0),
    new RoleSpec(PaletteRole.TertiaryDim, T, 35.0, 75.0),
    new RoleSpec(PaletteRole.ErrorDim, E, 35.0, 75.0),
]

/**
 * The role table, indexed by [PaletteRole].
 *
 * Built by looking each role up by name rather than by trusting the declaration
 * order above to match the enum — the two are written in different orders for
 * readability (the declarations group by family, the enum groups by role kind),
 * and an index-based lookup silently returns the wrong role's colour when they
 * drift.
 */
export function roleSpecs(): RoleSpec[] {
    const byRole = new Map<int, RoleSpec>()
    for (const spec of ROLE_SPECS) {
        byRole.set(spec.role.valueOf(), spec)
    }
    const ordered: RoleSpec[] = []
    for (let i = 0; i < PALETTE_ROLE_COUNT; i++) {
        const spec = byRole.get(i)
        if (spec === undefined) {
            throw new Error(`no spec for PaletteRole ${i}`)
        }
        ordered.push(spec)
    }
    return ordered
}

// ============================================================================
// The derived palette
// ============================================================================

/**
 * A colour with no hue. Below roughly this chroma the three systems disagree
 * completely — HSL reports hue 0, the reference reports around 209 — because there is
 * no hue in the input to be right about.
 *
 * TODO(reference): the reference never reaches this state, because its source picker
 * discards any image colour below this chroma before a scheme is built. Here the
 * check is exposed rather than enforced, so a caller can still derive from a grey
 * and get an arbitrary hue. A callers-facing rule (reject, or substitute a
 * monochrome palette) is not implemented.
 */
export const MIN_SOURCE_CHROMA: double = 5.0

/** Whether a colour carries enough hue to be a triplet's primary. */
export function isUsableSource(color: Color): boolean {
    return colorToChroma(color) >= MIN_SOURCE_CHROMA
}

/**
 * The complete role set for one triplet. Indexed by [PaletteRole], so a component
 * asks for a role by name rather than reading a slot it hopes means the right
 * thing.
 */
export class ThemePalette {
    readonly brightness: ThemeBrightness
    readonly model: PaletteModel
    readonly source: Color
    private readonly colors: Color[]

    constructor(brightness: ThemeBrightness, model: PaletteModel, source: Color, colors: Color[]) {
        this.brightness = brightness
        this.model = model
        this.source = source
        this.colors = colors
    }

    get isDark(): boolean {
        return this.brightness == ThemeBrightness.Dark
    }

    /** The colour of a role. */
    color(role: PaletteRole): Color {
        return this.colors[role.valueOf()]
    }

    get primary(): Color { return this.color(PaletteRole.Primary) }
    get onPrimary(): Color { return this.color(PaletteRole.OnPrimary) }
    get primaryContainer(): Color { return this.color(PaletteRole.PrimaryContainer) }
    get onPrimaryContainer(): Color { return this.color(PaletteRole.OnPrimaryContainer) }
    get secondary(): Color { return this.color(PaletteRole.Secondary) }
    get tertiary(): Color { return this.color(PaletteRole.Tertiary) }
    get error(): Color { return this.color(PaletteRole.Error) }
    get surface(): Color { return this.color(PaletteRole.Surface) }
    get onSurface(): Color { return this.color(PaletteRole.OnSurface) }
    get onSurfaceVariant(): Color { return this.color(PaletteRole.OnSurfaceVariant) }
    get outline(): Color { return this.color(PaletteRole.Outline) }
    get inverseSurface(): Color { return this.color(PaletteRole.InverseSurface) }
    get inverseOnSurface(): Color { return this.color(PaletteRole.InverseOnSurface) }
    get inversePrimary(): Color { return this.color(PaletteRole.InversePrimary) }

    /**
     * Projects the roles onto the framework's [Colors]. The role set is wider
     * than those 25 slots, so this is a selection, not a translation: roles with
     * no slot of their own land wherever a component will actually look for them.
     *
     * The emphasis ramp is the one place this does better than the a2ui JSON path,
     * which writes a single value into all of `foreground.level1..4` and so loses
     * the four-step hierarchy the hand-written themes have.
     *
     * TODO(reference): this is a selection, not a translation. The role set is much
     * wider than these slots, so containers, the inverse family and the three
     * hue families land wherever a component happens to look. Slots are also
     * hard-coded to the framework's own vocabulary rather than derived from it.
     */
    toColors(): Colors {
        const onSurface = this.onSurface
        const onSurfaceVariant = this.onSurfaceVariant
        // Semantic slots (rating, warning, success, info) have no derivation from
        // a primary colour, so they are carried over from the hand-written
        // brightness they belong to — the same thing `createOhosTheme` does for
        // the slots it does not override.
        const semantics = this.isDark ? DarkThemeColors : LightThemeColors
        const result = new Colors()
        result.base = {
            primary: this.primary,
            error: this.error,
            disable: onSurface.withAlpha(0x1A),
        }
        // A card sits one step below the page in the surface ladder, as the
        // reference puts it: `surfaceContainerLow` on a `surface`. Both are
        // neutral-palette at chroma 6, so the whole step is a faint tint -- that
        // is what light surfaces are here, not a choice.
        // Three distinct rungs, so a component can nest: the page, a card on it,
        // and a band inside the card (zebra striping, an inset panel). Two of these
        // used to be the same colour.
        result.background = {
            primary: this.color(PaletteRole.Surface),
            secondary: this.color(PaletteRole.SurfaceContainer),
            surface: this.color(PaletteRole.SurfaceContainerLow),
            surfaceContainerHighest: this.color(PaletteRole.SurfaceContainerHighest),
        }
        result.foreground = {
            button: this.onPrimary,
            level1: onSurface,
            level2: onSurface.withAlpha(0x99),
            level3: onSurface.withAlpha(0x66),
            level4: onSurface.withAlpha(0x33),
            select: this.primary,
        }
        result.state = {
            hover: this.primary.withAlpha(0xE6),
            press: this.primary.withAlpha(0xCC),
        }
        result.container = {
            primary: this.color(PaletteRole.PrimaryContainer),
            onPrimary: this.color(PaletteRole.OnPrimaryContainer),
            secondary: this.color(PaletteRole.SecondaryContainer),
            onSecondary: this.color(PaletteRole.OnSecondaryContainer),
            tertiary: this.color(PaletteRole.TertiaryContainer),
            onTertiary: this.color(PaletteRole.OnTertiaryContainer),
            error: this.color(PaletteRole.ErrorContainer),
            onError: this.color(PaletteRole.OnErrorContainer),
        }
        result.inverse = {
            surface: this.inverseSurface,
            onSurface: this.inverseOnSurface,
            primary: this.inversePrimary,
        }
        // The fixed roles need no special casing: their entry in the table gives
        // them the same tone in both brightnesses, so the array already holds the
        // same colour whichever brightness was asked for.
        result.fixed = {
            primary: this.color(PaletteRole.PrimaryFixed),
            onPrimary: this.color(PaletteRole.OnPrimaryFixed),
            primaryDim: this.color(PaletteRole.PrimaryFixedDim),
            onPrimaryVariant: this.color(PaletteRole.OnPrimaryFixedVariant),
            secondary: this.color(PaletteRole.SecondaryFixed),
            onSecondary: this.color(PaletteRole.OnSecondaryFixed),
            secondaryDim: this.color(PaletteRole.SecondaryFixedDim),
            onSecondaryVariant: this.color(PaletteRole.OnSecondaryFixedVariant),
            tertiary: this.color(PaletteRole.TertiaryFixed),
            onTertiary: this.color(PaletteRole.OnTertiaryFixed),
            tertiaryDim: this.color(PaletteRole.TertiaryFixedDim),
            onTertiaryVariant: this.color(PaletteRole.OnTertiaryFixedVariant),
        }
        result.dim = {
            primary: this.color(PaletteRole.PrimaryDim),
            secondary: this.color(PaletteRole.SecondaryDim),
            tertiary: this.color(PaletteRole.TertiaryDim),
            error: this.color(PaletteRole.ErrorDim),
        }
        result.accent = {
            secondary: this.secondary,
            onSecondary: this.color(PaletteRole.OnSecondary),
            tertiary: this.tertiary,
            onTertiary: this.color(PaletteRole.OnTertiary),
            outline: this.outline,
            outlineVariant: this.color(PaletteRole.OutlineVariant),
        }
        // Tone 0 of the neutral palette, and the same in either brightness: the
        // veil is not a surface, so it does not move when the theme flips.
        result.scrim = { color: this.color(PaletteRole.Scrim) }
        result.special = semantics.special
        // Every heading takes the high-emphasis content colour, as the reference
        // specifies: colour carries *emphasis* (onSurface / onSurfaceVariant)
        // and hierarchy comes from type size and weight, not from hue. Colouring by
        // heading level would claim h2 matters less than h1, which a level does not
        // mean. `caption` and `body` are the medium-emphasis pair.
        result.text = {
            h1: onSurface,
            h2: onSurface,
            h3: onSurface,
            h4: onSurface,
            h5: onSurface,
            caption: onSurfaceVariant,
            body: onSurfaceVariant,
        }
        return result
    }
}
