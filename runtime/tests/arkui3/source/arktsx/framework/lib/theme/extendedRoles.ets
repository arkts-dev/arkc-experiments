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
 * The role families a *hand-written* colour set leaves out, derived from the
 * ones it defines.
 *
 * A `ThemePalette` gets all of these from its tone ladder, one role per
 * `(palette, tone)` pair. A hand-written set has no ladder — it is a page, a
 * card, an accent and some text — so its containers, inverse page, fixed tones,
 * dim companions and veil have to come from somewhere. Leaving them out is not
 * neutral: `Colors`' field defaults are the reference's **light** baseline, so
 * every dark theme that omits them paints pale lavender containers.
 *
 * Two callers share this: `@arktsx/a2ui`'s `extractColors` (the basic/extended
 * catalog wire theme) and preso's `slideColors` (the six named deck presets).
 * They were written separately and drifted — one derived the families, the other
 * did not — which is why this lives in the framework rather than in either.
 *
 * TODO(reference): these are RGB mixes, not tones. A tone ladder would give the
 * exact value; mixing the family into the ground keeps the hue and the depth,
 * which is what a hand-written palette can honestly support.
 */

import { Color, lerpRGB } from "../graphics"
import { Palette } from "./colors"

/**
 * The error red a hand-written set falls back to when it names none. Unlike
 * every other colour here it is not a brand choice — a theme's error tone should
 * not change with its accent.
 */
export const ERROR_FALLBACK: Color = Color.rgb(0xE8, 0x40, 0x26)

/** How far a container is mixed from its ground toward the family it carries. */
const CONTAINER_MIX_DARK: double = 0.72
const CONTAINER_MIX_LIGHT: double = 0.86
/** The ink for a container — its family pushed away from the container's tone. */
const ON_CONTAINER_MIX_DARK: double = 0.45
const ON_CONTAINER_MIX_LIGHT: double = 0.35
/** One tonal step darker than the family, for a companion surface. */
const DIM_MIX: double = 0.15
/** The inverse page, mixed from the ground toward the far end of the neutral axis. */
const INVERSE_MIX: double = 0.88
const INVERSE_ON_MIX: double = 0.08
const INVERSE_PRIMARY_MIX_DARK: double = 0.35
const INVERSE_PRIMARY_MIX_LIGHT: double = 0.30
/** The veil. Dark in either brightness: it covers, it does not tint. */
const SCRIM_MIX: double = 0.92
/**
 * The emphasis ramp, as alpha over the on-surface tone. `toColors()` writes the
 * same descent, and the two must agree or a derived theme and a hand-written one
 * will disagree about what "secondary" means.
 */
const EMPHASIS_ALPHA: int[] = [0xFF, 0x99, 0x66, 0x33]

/** Everything [extendedRolesFor] produces. */
export class ExtendedRoles {
    readonly container: Palette.Container
    readonly inverse: Palette.Inverse
    readonly fixed: Palette.Fixed
    readonly dim: Palette.Dim
    readonly accent: Palette.Accent
    readonly scrim: Palette.Scrim
    /** The foreground ramp, `strongest` … `weakest`, as (tone, alpha) pairs. */
    readonly emphasis: Color[]

    constructor(
        container: Palette.Container,
        inverse: Palette.Inverse,
        fixed: Palette.Fixed,
        dim: Palette.Dim,
        accent: Palette.Accent,
        scrim: Palette.Scrim,
        emphasis: Color[],
    ) {
        this.container = container
        this.inverse = inverse
        this.fixed = fixed
        this.dim = dim
        this.accent = accent
        this.scrim = scrim
        this.emphasis = emphasis
    }
}

/** A filled container of `family`, set into the ground it will sit on. */
function containerOf(family: Color, ground: Color, isDark: boolean): Color {
    return isDark
        ? lerpRGB(CONTAINER_MIX_DARK, family, ground)
        : lerpRGB(CONTAINER_MIX_LIGHT, family, ground)
}

/** The ink for [containerOf] — the family pushed away from the container's tone. */
function onContainerOf(family: Color, isDark: boolean): Color {
    return isDark
        ? lerpRGB(ON_CONTAINER_MIX_DARK, family, Color.White)
        : lerpRGB(ON_CONTAINER_MIX_LIGHT, family, Color.Black)
}

/**
 * Derives the families a hand-written set does not carry.
 *
 * @param page the page ground
 * @param card the card / panel fill
 * @param accent the first accent family
 * @param alt the second accent family (used for both secondary and tertiary —
 *            a nine-colour input cannot name a third hue)
 * @param onAccent the ink that rides on `accent`
 * @param onSurface the strongest content tone on `page`
 * @param hairline the boundary colour the caller already chose
 * @param isDark which brightness this set describes
 */
export function extendedRolesFor(
    page: Color,
    card: Color,
    accent: Color,
    alt: Color,
    onAccent: Color,
    onSurface: Color,
    hairline: Color,
    isDark: boolean,
): ExtendedRoles {
    const ground = isDark ? page : card
    const container: Palette.Container = {
        primary: containerOf(accent, ground, isDark),
        onPrimary: onContainerOf(accent, isDark),
        secondary: containerOf(alt, ground, isDark),
        onSecondary: onContainerOf(alt, isDark),
        tertiary: containerOf(alt, ground, isDark),
        onTertiary: onContainerOf(alt, isDark),
        error: containerOf(ERROR_FALLBACK, ground, isDark),
        onError: onContainerOf(ERROR_FALLBACK, isDark),
    }
    // The page turned over: the ground mixed toward the far end of the neutral
    // axis, and its ink mixed back toward this one.
    const inverse: Palette.Inverse = {
        surface: lerpRGB(INVERSE_MIX, page, isDark ? Color.White : Color.Black),
        onSurface: lerpRGB(INVERSE_ON_MIX, page, isDark ? Color.Black : Color.White),
        primary: lerpRGB(
            isDark ? INVERSE_PRIMARY_MIX_DARK : INVERSE_PRIMARY_MIX_LIGHT,
            accent,
            isDark ? Color.Black : Color.White),
    }
    // Fixed tones do not move with the brightness. A set that names one
    // brightness is already "fixed" — there is no second one to flip against.
    const fixed: Palette.Fixed = {
        primary: accent, onPrimary: onAccent,
        primaryDim: lerpRGB(DIM_MIX, accent, Color.Black), onPrimaryVariant: onAccent,
        secondary: alt, onSecondary: onAccent,
        secondaryDim: lerpRGB(DIM_MIX, alt, Color.Black), onSecondaryVariant: onAccent,
        tertiary: alt, onTertiary: onAccent,
        tertiaryDim: lerpRGB(DIM_MIX, alt, Color.Black), onTertiaryVariant: onAccent,
    }
    const dim: Palette.Dim = {
        primary: lerpRGB(DIM_MIX, accent, Color.Black),
        secondary: lerpRGB(DIM_MIX, alt, Color.Black),
        tertiary: lerpRGB(DIM_MIX, alt, Color.Black),
        error: lerpRGB(DIM_MIX, ERROR_FALLBACK, Color.Black),
    }
    // Both boundary roles take the caller's hairline. `outlineVariant` is
    // *conventionally* the fainter of the two, but a hand-written set names one
    // colour and means it for both — mixing it down here would quietly restyle
    // every rule in every deck that uses a preset.
    const accentRoles: Palette.Accent = {
        secondary: alt, onSecondary: onAccent,
        tertiary: alt, onTertiary: onAccent,
        outline: hairline,
        outlineVariant: hairline,
    }
    const scrim: Palette.Scrim = { color: lerpRGB(SCRIM_MIX, page, Color.Black) }

    const emphasis: Color[] = []
    for (let i = 0; i < EMPHASIS_ALPHA.length; i++) {
        emphasis.push(onSurface.withAlpha(EMPHASIS_ALPHA[i]))
    }
    return new ExtendedRoles(container, inverse, fixed, dim, accentRoles, scrim, emphasis)
}
