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

import { Color } from "../graphics"

/*
Structured color roles used by [Colors] to map semantic color slots.

Each interface defines a set of related colors: [Base] for core colors
(primary, error, disabled), [Background] for surfaces, [Foreground] for
text/icon colors, [State] for interaction states, [Special] for accents.

See also: [Colors], [Color]
*/
export namespace Palette {
    export interface Base {
        primary: Color
        error: Color
        disable: Color
    }

    export interface Background {
        primary: Color
        secondary: Color
        surface: Color
        // The M3 filled-card surface: the highest rung of the surface ladder. It
        // is optional so the ~20 `Colors.fromPalette` call sites that predate the
        // tonal roles keep compiling unchanged; only a derived palette (via
        // `ThemePalette.toColors`) fills it in. Classic themes leave it undefined
        // and readers fall back to [surface].
        // @SuppressWarnings("optional-interface-property")
        surfaceContainerHighest?: Color
    }
    export interface Foreground {
        button: Color
        level1: Color
        level2: Color
        level3: Color
        level4: Color
        select: Color
    }
    export interface State {
        hover: Color
        press: Color
    }
    export interface Special {
        rating: Color
        warning: Color
        info: Color
        success: Color
    }
    export interface Text {
        h1: Color
        h2: Color
        h3: Color
        h4: Color
        h5: Color
        caption: Color
        body: Color
    }
    /*
    Tonal containers. Each is a filled area plus the colour of content placed on
    it, in one of the three accent hue families plus error.

    A container and its accent are the *same hue at different tones*: `primary`
    is a mid tone, `container.primary` a pale one. That is why a shape drawn in
    `primary` on a `container.primary` surface reads, while the peer accents --
    `base.primary` on `base.secondary` -- do not: they are the same tone and
    differ only in hue.
    */
    export interface Container {
        primary: Color
        onPrimary: Color
        secondary: Color
        onSecondary: Color
        tertiary: Color
        onTertiary: Color
        error: Color
        onError: Color
    }
    /*
    The inverted family: a surface that runs opposite to the theme, so a light
    theme gets a dark one. This is how a component stands out without spending a
    hue -- the snackbar idiom, which a card can use too.
    */
    export interface Inverse {
        surface: Color
        onSurface: Color
        primary: Color
    }
    /*
    Roles whose value does not change with the light/dark setting. A logo, a
    banner or a brand mark has to stay recognisable in either mode, which a role
    that flips -- like `container.primary` -- cannot do.
    */
    export interface Fixed {
        primary: Color
        onPrimary: Color
        primaryDim: Color
        onPrimaryVariant: Color
        secondary: Color
        onSecondary: Color
        secondaryDim: Color
        onSecondaryVariant: Color
        tertiary: Color
        onTertiary: Color
        tertiaryDim: Color
        onTertiaryVariant: Color
    }
    /*
    A companion to each accent, one fixed tone step darker in the same palette.
    Use where two related surfaces must be told apart and the separation has to
    hold, rather than merely being implied by two adjacent ladder steps -- see
    [[Adaptive Grid]] on why adjacent surface steps are not a usable separation.
    */
    /*
    The roles the sections above have no place for: the second and third accent
    families, and the boundary colours. `base.primary` is the first accent, so it
    is not repeated here.

    Without these a component wanting "the other accent colour" had to reach for a
    semantic slot (`special.info`) or invent one, which is how preso's `accentAlt`
    ended up being whichever colour the theme's info happened to be.
    */
    export interface Accent {
        secondary: Color
        onSecondary: Color
        tertiary: Color
        onTertiary: Color
        outline: Color
        outlineVariant: Color
    }
    export interface Dim {
        primary: Color
        secondary: Color
        tertiary: Color
        error: Color
    }
    /*
    The veil over content that must not be read: what a modal covers the page
    with, and what a photograph is covered with before text is set on it. It is
    a *neutral tier* colour rather than a surface one -- it darkens whatever is
    under it without tinting it -- so a theme can carry it independently of both
    its page and its inverse page.
    */
    export interface Scrim {
        color: Color
    }
}

/*
Color palette for theming. Pass to [ThemeDescription] then to [Theme].

Defines 59 colour slots across twelve sections. Components read them through the
theme's style makers rather than reaching for a literal, which is what lets a
palette be swapped without touching a component.

The first six sections are the framework's original vocabulary (a flat set of
semantic slots). The six after them are the tonal role families — `container`,
`inverse`, `fixed`, `accent`, `dim`, `scrim` — which a derived palette fills and
which a component needs when it must express *which* accent it means, whether a
surface stands out or recedes, or whether a tone should survive a light/dark
flip.

```ets
// Define colors at module level (outside @memo)
const iosColors = new Colors(
  Color.create(0xFF9F0A),  // primary (orange)
  Color.create(0xCC8000),  // primaryVariant
  Color.White,             // secondary
  Color.Gray,              // secondaryVariant
  Color.Black,             // background
  Color.Black,             // backgroundVariant
  Color.create(0x333333),  // surface
  Color.White,             // onPrimary
  Color.White,             // onPrimaryVariant
  Color.Black,             // onSecondary
  Color.White,             // onBackground
  Color.Black,             // onBackgroundVariant
  Color.White,             // onSurface
  Color.Gray,              // disabled
  Color.Gray,              // disabledVariant
  Color.Red                // error
)
```

See also: [Theme], [ThemeDescription], [Palette], [Color]
*/
export class Colors {
    // Field initializers (not constructor assignment): definite-assignment `!`
    // fields made every `colors.<section>` read emit W65001 at the call site.
    // Sensible light-theme defaults (used by ThemeDescription default).
    base: Palette.Base = {
        primary: Color.create(0x0A59F7),
        error: Color.create(0xE84026),
        disable: Color.create(0x1A000000) //10%
    }
    background: Palette.Background = {
        primary: Color.create(0xF1F3F5),
        secondary: Color.create(0xFFFFFF),
        surface: Color.create(0xFFFFFF),
        surfaceContainerHighest: Color.create(0xFFFFFF),
    }
    foreground: Palette.Foreground = {
        button: Color.create(0xFFFFFF),
        level1: Color.create(0xE6000000), //90%
        level2: Color.create(0x99000000), //60%
        level3: Color.create(0x66000000), //40%
        level4: Color.create(0x33000000), //20%
        select: Color.create(0x0A59F7).withAlpha(120),
    }
    state: Palette.State = {
        hover: Color.create(0xE60A59F7), //90%
        press: Color.create(0xCC0A59F7), //80%
    }
    special: Palette.Special = {
        rating: Color.create(0xF7CE00),
        success: Color.create(0x64BB5C),
        info: Color.create(0x0A59F7),
        warning: Color.create(0xF7CE00),
    }
    text: Palette.Text = {
        h1: Color.create(0xE6000000),
        h2: Color.create(0xE6000000),
        h3: Color.create(0xE6000000),
        h4: Color.create(0x99000000),
        h5: Color.create(0x66000000),
        caption: Color.create(0x66000000),
        body: Color.create(0xE6000000),
    }
    // Baseline values as defaults, so a theme that predates these
    // sections still renders rather than showing transparent containers. A
    // derived palette overwrites them with the real tones.
    container: Palette.Container = {
        primary: Color.create(0xEADDFF),
        onPrimary: Color.create(0x21005D),
        secondary: Color.create(0xE8DEF8),
        onSecondary: Color.create(0x1D192B),
        tertiary: Color.create(0xFFD8E4),
        onTertiary: Color.create(0x31111D),
        error: Color.create(0xF9DEDC),
        onError: Color.create(0x410E0B),
    }
    inverse: Palette.Inverse = {
        surface: Color.create(0x313033),
        onSurface: Color.create(0xF4EFF4),
        primary: Color.create(0xD0BCFF),
    }
    fixed: Palette.Fixed = {
        primary: Color.create(0xE9DDFF),
        onPrimary: Color.create(0x201047),
        primaryDim: Color.create(0xCFBDFE),
        onPrimaryVariant: Color.create(0x4D3D75),
        secondary: Color.create(0xE8DEF8),
        onSecondary: Color.create(0x1E192B),
        secondaryDim: Color.create(0xCBC2DB),
        onSecondaryVariant: Color.create(0x4A4458),
        tertiary: Color.create(0xFFD9E3),
        onTertiary: Color.create(0x31101D),
        tertiaryDim: Color.create(0xEFB8C8),
        onTertiaryVariant: Color.create(0x633B48),
    }
    accent: Palette.Accent = {
        secondary: Color.create(0x625B71),
        onSecondary: Color.create(0xFFFFFF),
        tertiary: Color.create(0x7D5260),
        onTertiary: Color.create(0xFFFFFF),
        outline: Color.create(0x79747E),
        outlineVariant: Color.create(0xCAC4D0),
    }
    dim: Palette.Dim = {
        primary: Color.create(0x594982),
        secondary: Color.create(0x564F64),
        tertiary: Color.create(0x704654),
        error: Color.create(0xA80710),
    }
    scrim: Palette.Scrim = {
        color: Color.create(0x000000),
    }

    /** Create a Colors instance directly from Palette objects. */
    static fromPalette(
        base: Palette.Base,
        background: Palette.Background,
        foreground: Palette.Foreground,
        state: Palette.State,
        special: Palette.Special,
        text: Palette.Text,
        container?: Palette.Container,
        inverse?: Palette.Inverse,
        fixed?: Palette.Fixed,
        dim?: Palette.Dim,
        accent?: Palette.Accent,
        scrim?: Palette.Scrim,
    ): Colors {
        const c = new Colors()
        c.base = base
        c.background = background
        c.foreground = foreground
        c.state = state
        c.special = special
        c.text = text
        if (container !== undefined) {
            c.container = container
        }
        if (inverse !== undefined) {
            c.inverse = inverse
        }
        if (fixed !== undefined) {
            c.fixed = fixed
        }
        if (dim !== undefined) {
            c.dim = dim
        }
        if (accent !== undefined) {
            c.accent = accent
        }
        if (scrim !== undefined) {
            c.scrim = scrim
        }
        return c
    }
}

export const LightThemeColors: Colors = Colors.fromPalette(
    // base
    {
        primary: Color.create(0x0A59F7),
        error: Color.create(0xE84026),
        disable: Color.create(0x1A000000)
    },
    // bg
    {
        primary: Color.create(0xF1F3F5),
        secondary: Color.create(0xFFFFFF),
        surface: Color.create(0xFFFFFF)
    },
    // foreground
    {
        button: Color.create(0xFFFFFF),
        level1: Color.create(0xE6000000),
        level2: Color.create(0x99000000),
        level3: Color.create(0x66000000),
        level4: Color.create(0x33000000),
        select: Color.create(0x0A59F7).withAlpha(120)
    },
    // state
    {
        hover: Color.create(0xE60A59F7),
        press: Color.create(0xCC0A59F7)
    },
    // special
    {
        rating: Color.create(0xF7CE00),
        success: Color.create(0x64BB5C),
        info: Color.create(0x4FB4E3),
        warning: Color.create(0xED6F21)
    },
    // text
    {
        h1: Color.create(0xE6000000),
        h2: Color.create(0xE6000000),
        h3: Color.create(0xE6000000),
        h4: Color.create(0x99000000),
        h5: Color.create(0x66000000),
        caption: Color.create(0x66000000),
        body: Color.create(0xE6000000)
    }
)

export const DarkThemeColors: Colors = Colors.fromPalette(
    // base
    {
        primary: Color.create(0x317AF7),
        error: Color.create(0xD94838),
        disable: Color.create(0x1AFFFFFF)
    },
    // bg
    {
        primary: Color.create(0x000000),
        secondary: Color.create(0x000000),
        surface: Color.create(0x191A1C)
    },
    // foreground
    {
        button: Color.create(0xFFFFFF),
        level1: Color.create(0xDBFFFFFF), //86%
        level2: Color.create(0x99FFFFFF), //60%
        level3: Color.create(0x66FFFFFF), //40%
        level4: Color.create(0x33FFFFFF), //20% 
        select: Color.create(0x5291FF).withAlpha(120),
    },
    // state
    {
        hover: Color.create(0xE6317AF7), //90%
        press: Color.create(0xCC317AF7), //80%
    },
    // special
    {
        rating: Color.create(0xF7CE00),
        success: Color.create(0x5BA854),
        info: Color.create(0x4FB4E3),
        warning: Color.create(0xDB6B42)
    },
    // text
    {
        h1: Color.create(0xDBFFFFFF),
        h2: Color.create(0xDBFFFFFF),
        h3: Color.create(0xDBFFFFFF),
        h4: Color.create(0x99FFFFFF),
        h5: Color.create(0x66FFFFFF),
        caption: Color.create(0x66FFFFFF),
        body: Color.create(0xDBFFFFFF)
    }
)

export const DefaultThemeColors: Colors = LightThemeColors
