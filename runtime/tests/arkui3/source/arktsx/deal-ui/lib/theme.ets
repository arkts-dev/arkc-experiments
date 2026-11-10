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

// A light + dark theme for the deal-ui renderer. The default themes are the
// hand-written #007DFF blue palette (the renderer's plain mode); the improvement
// mode re-derives them from a topic accent through the framework's M3 tonal-spot
// machinery (see `themeFromAccent`). The shapes are the deal-ui look — capsule
// buttons, radius 8 inputs, radius 12 borderless shadowed cards.

import {
    Alignment,
    CielabColorModel,
    Color,
    Colors,
    colorToChroma,
    colorToHsl,
    colorToTone,
    HorizontalAlignment,
    Palette,
    PaletteModel,
    RoundedCornerShape,
    Shapes,
    SizePolicy,
    Style,
    StyleMaker,
    TextStyle,
    Theme,
    ThemeBrightness,
    ThemeDescription,
    indents,
    paletteFactoryFor,
    roundedCorners,
    shadowBlur,
    stroke,
} from "arktsx.ui"
import { Cursor, Pair, Point } from "arktsx.graphics"

/**
 * The deal-ui semantic accents — rating, success, info, warning — carried over
 * from the hand-written palette. These have no derivation from a seed colour: a
 * success stays green and a warning stays amber whichever accent the theme is
 * seeded with, so they are the one group the tonal-spot derivation does not own.
 */
const DealUiSpecialLight: Palette.Special = {
    rating: Color.create(0xFFF5C518),
    success: Color.create(0xFF00CB87),
    info: Color.create(0xFF0EA5E9),
    warning: Color.create(0xFFFF7500),
}

const DealUiSpecialDark: Palette.Special = {
    rating: Color.create(0xFFF5C518),
    success: Color.create(0xFF3DD68C),
    info: Color.create(0xFF4FC3F7),
    warning: Color.create(0xFFFF8A3D),
}

/**
 * Builds the deal-ui palette from a single seed accent through the framework's
 * shared palette factory (`paletteFactoryFor`). The `model` picks the scheme:
 * `M3TonalSpot` tints the secondary from the source hue and rotates only the
 * tertiary ~60°, while `M3Expressive` rotates both out of the source hue so the
 * secondary is a genuinely different tint. The neutral surface ladder — whose
 * chroma carries the seed onto page and card — and every
 * container/inverse/fixed/dim/accent role come from the reference role table.
 * Only the semantic accents above are overridden; `atTone` stays exported for
 * the card gradient.
 */
function dealUiColors(accent: Color, special: Palette.Special, isDark: boolean, model: PaletteModel): Colors {
    const palette = paletteFactoryFor(model)
        .palette(accent, isDark ? ThemeBrightness.Dark : ThemeBrightness.Light)
    const colors = palette.toColors()
    colors.special = special
    return colors
}

/**
 * Resolves `accent`'s own hue and chroma at a Material tone (CIELAB L*). Used by
 * the card gradient to deepen or lift a surface a few tones within its own hue
 * without walking off the seed.
 */
export function atTone(accent: Color, tone: double): Color {
    const hue = colorToHsl(accent).hue
    const chroma = colorToChroma(accent)
    return new CielabColorModel().resolve(hue, chroma, tone)
}

/**
 * The theme's chromatic hue families, as a small `double[]` for [snapToThemeHue]:
 * the primary and tertiary accent families, the four semantic accents, and error.
 * Only hues are needed — the literal keeps its own chroma and tone.
 */
const HUE_FAMILY_CANDIDATES: (colors: Colors) => double[] = (colors: Colors): double[] => {
    return [
        colorToHsl(colors.base.primary).hue,
        colorToHsl(colors.accent.tertiary).hue,
        colorToHsl(colors.special.success).hue,
        colorToHsl(colors.special.info).hue,
        colorToHsl(colors.special.warning).hue,
        colorToHsl(colors.special.rating).hue,
        colorToHsl(colors.base.error).hue,
    ]
}

/**
 * Remaps an explicit chromatic colour onto the theme's hue families. A generator
 * writes raw hexes — `#1A73E8` for a CTA, `#10B981` for a badge, `#FF5A1F` for a
 * discount — and they would otherwise sit beside the seed instead of belonging to
 * it. Each snaps its hue to the nearest theme family (primary, tertiary, error, or
 * one of the semantic accents) and is re-resolved through the M3 model at its own
 * chroma and tone, so its weight and lightness survive and only the hue moves.
 * Grays never reach this: the caller routes them to the foreground ramp.
 */
export function snapToThemeHue(color: Color, colors: Colors): Color {
    const hue = colorToHsl(color).hue
    const candidates: double[] = HUE_FAMILY_CANDIDATES(colors)
    let nearest = candidates[0]
    let best = 360.0
    for (let i = 0; i < candidates.length; i++) {
        const delta = Math.abs(hue - candidates[i])
        const dist = Math.min(delta, 360.0 - delta)
        if (dist < best) {
            best = dist
            nearest = candidates[i]
        }
    }
    return new CielabColorModel().resolve(nearest, colorToChroma(color), colorToTone(color))
}

// The default (plain) palettes: hand-written #007DFF blue, following the
// OpenHarmony UX guidelines. These are what the renderer draws when the program
// carries no `ui.Theme` — the fresh-generation look, before the improvement pass
// re-seeds it. Only the six classical groups are set, so the M3 tonal roles
// (container/inverse/fixed/dim/accent/scrim) keep their framework defaults here;
// they are populated only by `themeFromAccent` in improvement mode.
export const DealUiThemeColors: Colors = Colors.fromPalette(
    {
        primary: Color.create(0xFF007DFF),
        error: Color.create(0xFFFA2A2D),
        disable: Color.create(0x1A000000),
    },
    {
        primary: Color.create(0xFFF4F4F7),
        secondary: Color.create(0xFFF2F2F7),
        surface: Color.create(0xFFFFFFFF),
    },
    {
        button: Color.create(0xFFFFFFFF),
        level1: Color.create(0xFF18181B),
        level2: Color.create(0xFF52525B),
        level3: Color.create(0xFFA1A1AA),
        level4: Color.create(0xFFD4D4D8),
        select: Color.create(0xFF007DFF),
    },
    {
        hover: Color.create(0xE6007DFF),
        press: Color.create(0xCC007DFF),
    },
    {
        rating: Color.create(0xFFF5C518),
        success: Color.create(0xFF00CB87),
        info: Color.create(0xFF0EA5E9),
        warning: Color.create(0xFFFF7500),
    },
    {
        h1: Color.create(0xFF18181B),
        h2: Color.create(0xFF18181B),
        h3: Color.create(0xFF18181B),
        h4: Color.create(0xFF52525B),
        h5: Color.create(0xFF71717A),
        caption: Color.create(0xFF71717A),
        body: Color.create(0xFF18181B),
    }
)

export const DealUiDarkColors: Colors = Colors.fromPalette(
    {
        primary: Color.create(0xFF007DFF),
        error: Color.create(0xFFFA2A2D),
        disable: Color.create(0x1AFFFFFF),
    },
    {
        primary: Color.create(0xFF0A0A0C),
        secondary: Color.create(0xFF232528),
        surface: Color.create(0xFF1A1C1E),
    },
    {
        button: Color.create(0xFFFFFFFF),
        level1: Color.create(0xFFE6E6E6),
        level2: Color.create(0xFF9AA0A6),
        level3: Color.create(0xFF666B70),
        level4: Color.create(0xFF33373A),
        select: Color.create(0xFF5291FF),
    },
    {
        hover: Color.create(0xE6007DFF),
        press: Color.create(0xCC007DFF),
    },
    {
        rating: Color.create(0xFFF5C518),
        success: Color.create(0xFF3DD68C),
        info: Color.create(0xFF4FC3F7),
        warning: Color.create(0xFFFF8A3D),
    },
    {
        h1: Color.create(0xFFE6E6E6),
        h2: Color.create(0xFFE6E6E6),
        h3: Color.create(0xFFE6E6E6),
        h4: Color.create(0xFF9AA0A6),
        h5: Color.create(0xFF666B70),
        caption: Color.create(0xFF666B70),
        body: Color.create(0xFFE6E6E6),
    }
)

const DealUiThemeShapes: Shapes = new Shapes(
    RoundedCornerShape(20),
    RoundedCornerShape(16),
    RoundedCornerShape(12),
    RoundedCornerShape(10),
    RoundedCornerShape(8),
)

// Borderless, shadowed, rounded card — a floating surface instead of a boxed one.
function DealUiCard(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.surface,
        corners: roundedCorners(12),
        padding: indents(16),
        stroke: stroke(0, Color.Transparent),
        shadow: shadowBlur(new Point(0, 0), 18, Color.rgb(0, 0, 0).withAlpha(isDark ? 70 : 30)),
    }
}

// Left-aligned body text (the framework's default centers each text node).
// No `foreground`: text inherits it from the surface (DealUiSurface), so a Card
// can override it — the `inverse` card flips its text to the on-inverse tone.
function DealUiText(description: ThemeDescription, isDark: boolean): Style {
    const body = description.typography.body1
    const style: TextStyle = {
        fontFamily: body.fontFamily,
        fontSize: body.fontSize,
        fontStyle: body.fontStyle,
        horizontalAlignment: HorizontalAlignment.Left,
        sizePolicy: SizePolicy.Wrapped,
        innerStyles: new Map<string, Style>([
            ["Selection", { backgroundColor: Color.DeepSkyBlue }],
        ]),
    }
    return style
}

// Filled, borderless, rounded text field — iOS/Material filled input.
function DealUiTextField(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.secondary,
        foreground: description.colors.foreground.level1,
        padding: indents(14, 10),
        corners: roundedCorners(8),
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.Center,
        cursor: Cursor.Text,
        innerStyles: new Map<string, Style>()
            .set("Error", {
                stroke: stroke(1, description.colors.base.error),
            })
            .set("FocusedSelection", {
                backgroundColor: description.colors.base.primary.withAlpha(60),
                foreground: Color.White,
            })
            .set("NotFocusedSelection", {
                backgroundColor: description.colors.foreground.level4,
                foreground: description.colors.foreground.level1,
            })
            .set("Cursor", {
                backgroundColor: description.colors.base.primary,
                width: 2,
                heightPolicy: SizePolicy.Fixed,
            })
            .set("Placeholder", {
                backgroundColor: description.colors.foreground.level3,
            }),
    }
}

/**
 * Width of every scrollbar this theme draws. The framework's OHOS theme uses 4,
 * which is right for a phone and unhittable with a mouse; a rendered view is
 * shown at both sizes, so the bar is sized for a pointer.
 */
const SCROLLBAR_WIDTH: int = 12

// A bar that can be seen and grabbed: the framework's default is a hairline that
// only shows on touch, and a rendered view's bar is the reader's only affordance
// once its content runs past the frame.
function DealUiScrollBar(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,
        alignment: Alignment.EndBottom,
        innerStyles: new Map<string, Style>([
            ["Vertical", { width: SCROLLBAR_WIDTH }],
            ["Horizontal", { height: SCROLLBAR_WIDTH }],
            ["Thumb", {
                backgroundColor: description.colors.foreground.level4,
                corners: roundedCorners(SCROLLBAR_WIDTH / 2),
            }],
        ]),
    }
}

const StyleBuilders: Array<Pair<string, StyleMaker>> = [
    Pair.create<string, StyleMaker>("Card", DealUiCard),
    Pair.create<string, StyleMaker>("Text", DealUiText),
    Pair.create<string, StyleMaker>("TextField", DealUiTextField),
    Pair.create<string, StyleMaker>("ScrollBar", DealUiScrollBar),
]

const LightThemeBase: Theme = new Theme(new ThemeDescription(DealUiThemeColors), false, StyleBuilders)
LightThemeBase.withShapes(DealUiThemeShapes)

const DarkThemeBase: Theme = new Theme(new ThemeDescription(DealUiDarkColors), true, StyleBuilders)
DarkThemeBase.withShapes(DealUiThemeShapes)

export const DealUiTheme: Theme = LightThemeBase
export const DealUiDarkTheme: Theme = DarkThemeBase

/**
 * A theme derived from a single accent colour, built by the `ui.Theme(accent: …)`
 * component. It runs the seed through the selected palette model, so a wrapped
 * view's primary, secondary and tertiary families — and the neutral surfaces
 * that carry the seed's tint — all follow the accent. The default model is
 * `M3Expressive`, whose secondary and tertiary rotate away from the source hue
 * instead of tinting it. Constructed on demand, not cached: the memo system
 * re-runs the `Theme` component when the accent, the model or the ambient
 * brightness changes, and a fresh theme (with its own style cache) is the honest
 * result.
 */
export function themeFromAccent(accent: Color, isDark: boolean, model: PaletteModel = PaletteModel.M3Expressive): Theme {
    const colors = dealUiColors(accent, isDark ? DealUiSpecialDark : DealUiSpecialLight, isDark, model)
    const theme = new Theme(new ThemeDescription(colors), isDark, StyleBuilders)
    theme.withShapes(DealUiThemeShapes)
    return theme
}
