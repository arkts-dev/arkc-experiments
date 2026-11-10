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

/**
 * Theming a2ui from a triplet.
 *
 * `arktsx.ui`'s `ThemePalette` derives the 49 roles from
 * {primary colour, selection model, light/dark}. This bridges that role set onto
 * the a2ui theme shape, so a surface can be themed from a triplet instead of from
 * a hand-written `ThemeColors`.
 *
 * The bridge is lossy, and deliberately so — it is a *selection*, because the
 * a2ui theme shape is much narrower than the role set. What a2ui has no field for:
 *
 *   - `primaryContainer` / `onPrimaryContainer`, `secondaryContainer`,
 *     `tertiaryContainer` and their `on*` partners. An emphasised card has to
 *     colour itself with `Card.backgroundColor` instead.
 *   - `inverseSurface` / `inverseOnSurface` / `inversePrimary` — the standout-card
 *     family. An a2ui surface cannot express it at all today.
 *   - `tertiary`, and `secondary`/`tertiary` as *content* colours: the `secondary`
 *     field is read as the press state, not as a palette role.
 *   - `outline` as a role of its own; the four `border.*` fields are the nearest
 *     thing and they are states.
 *
 * So the two content colours a drawing would want are the two the bridge can
 * never carry. A caller that needs them sets them in the component's own props.
 *
 * TODO(reference): widen the theme shape instead of narrowing the palette. The
 * framework's Colors now carries `container` and `inverse`; the wire format this
 * bridge targets does not, so the loss here is the wire's, not the palette's.
 * Until it is widened, a surface themed from a triplet cannot express a
 * container card or a standout card at all.
 */

import {
    Color,
    Theme,
    ThemeDescription,
    ThemePalette,
    PaletteRole,
    StyleBuilder,
} from 'arktsx.ui'
import { A2UIThemeStylesBuilders } from './a2uiTheme'
import {
    ThemeColors,
    ThemeTextColors,
    ThemeBackgroundColors,
    ThemeBorderColors,
} from './a2uiThemeDescription'

function hex(color: Color): string {
    return '#' + color.toString()
}

/** Projects a derived role set onto the a2ui theme shape. */
export function themeColorsFromPalette(palette: ThemePalette): ThemeColors {
    const primary = palette.primary
    const onPrimary = palette.onPrimary
    const onSurface = palette.onSurface
    const onSurfaceVariant = palette.onSurfaceVariant
    const outline = palette.outline
    // The card sits one step below the page in the surface ladder, which is where
    // the reference puts it: a card is `surfaceContainerLow` (tone 96) on a
    // `surface` (98) page. Both come from the neutral palette, so at chroma 6 the
    // whole step is a faint tint -- that is what light surfaces look like here,
    // not a choice. The previous mapping put the card at tone 100 (pure white,
    // top of the ladder) on a tone-96 page, which read as white cards on a tinted
    // page; this one trades that separation for a card that carries the seed hue.
    const card = palette.color(PaletteRole.SurfaceContainerLow)
    const page = palette.color(PaletteRole.Surface)

    const text: ThemeTextColors = {
        onPrimary: hex(onPrimary),
        onSecondary: hex(onPrimary),
        onBackground: hex(onSurface),
        disabled: hex(onSurfaceVariant),
    }
    const background: ThemeBackgroundColors = {
        primary: hex(page),
        secondary: hex(card),
        surface: hex(card),
        disabled: hex(palette.color(PaletteRole.SurfaceContainerHighest)),
    }
    const border: ThemeBorderColors = {
        primary: hex(outline),
        pressed: hex(palette.color(PaletteRole.OutlineVariant)),
        hover: hex(outline),
        focus: hex(primary),
    }
    return {
        // `primaryVariant` is read as the hover state and `secondary` as the press
        // state -- neither is a palette role, so the accent fills both.
        primary: hex(primary),
        primaryVariant: hex(primary),
        secondary: hex(primary),
        secondaryVariant: hex(outline),
        // There are no success/warning/info roles in the scheme. They are carried from the
        // hand-written brightness rather than invented, the same choice
        // `ThemePalette.toColors()` makes for the same slots.
        success: hex(palette.color(PaletteRole.Error)),
        warning: hex(palette.color(PaletteRole.Error)),
        error: hex(palette.error),
        info: hex(palette.primary),
        text,
        background,
        border,
    }
}

/**
 * Re-colours an existing theme from a derived palette, keeping everything else it
 * carries: the type scale, shapes, spacing, padding, shadows and strokes.
 *
 * Only the palette is new. A caller that wants a theme derived from a triplet
 * should start from the theme the app already uses — `recolorTheme(A2UIThemeDark,
 * palette)` — because nothing else in a theme is a function of a primary colour.
 * Deriving the rest too would silently swap the app's type scale and geometry
 * along with its colours.
 */
export function recolorTheme(base: Theme,
                             palette: ThemePalette,
                             builders: Array<StyleBuilder> = A2UIThemeStylesBuilders): Theme {
    const description = new ThemeDescription(
        palette.toColors(),
        base.typography,
        base.shapes,
        base.spacing,
        base.padding,
        base.shadows,
        base.strokes)
    return new Theme(description, palette.isDark, builders)
}
