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

import { memo } from "arkui.incremental.runtime.annotations"
import { Color, PaletteModel, Theme, ThemeBrightness, ThemeTriplet, withTheme } from "arktsx.ui"
import { A2UIThemeStylesBuilders } from "arktsx.a2ui"
import { paletteSlideTheme, SlideDensitySpec } from "arktsx.preso"

// The billboard theme: one seed colour and a selection model in, a complete role
// set out. There is no hand-written palette here any more.
//
// It used to be two of them — `BILLBOARD_DARK_PALETTE` and
// `BILLBOARD_AURORA_PALETTE`, nine colours each (background, surface, border,
// three text weights, two accents, the ink on an accent). Nine colours is a
// *shape*, not a scheme: it says nothing about what a container is, what the
// inverse surface is, or what a brand tone should be when the deck flips to
// light, so every widget that needed one of those reached for an alpha or a
// literal instead. Deriving the full role set makes all of them addressable.

/** The billboard type/spacing scale (dp) — display-first, high contrast at distance. */
export const BILLBOARD_DENSITY: SlideDensitySpec = {
    display: 120,
    title: 64,
    subtitle: 32,
    body: 28,
    caption: 18,
    gutter: 96,
    gap: 28,
}

/**
 * The brand colour. Only its hue is read — the model derives tone and chroma from
 * the role table, so two seeds of the same hue produce the same scheme whatever
 * their saturation. A blue that reads as blue on a dark ground.
 */
export const BILLBOARD_SEED: Color = Color.rgb(88, 156, 255)

/**
 * The selection model: how the secondary and tertiary hue families relate to the
 * seed.
 *
 * Expressive is the one model here that gives all three families a distinguishable
 * hue — secondary a third of the wheel round, tertiary two thirds — and a
 * presentation is the case for it: a slide wants several accents that read as
 * different colours, not one accent and a muted copy of itself. Under the default
 * model the secondary shares the seed's hue outright, so a deck's "second accent"
 * is the first one at lower chroma, and only two roles are ever live.
 *
 * The cost is that the neutral palettes are chroma 22 rather than 6, so the page
 * and its surfaces carry the seed hue rather than sitting near-grey. On a
 * full-bleed board that is the point; in a dense form UI it would not be.
 *
 * Of the `PaletteModel` members a board may be themed with three — this one,
 * [`M3Vibrant`](PaletteModel.M3Vibrant) and
 * [`M3TonalSpot`](PaletteModel.M3TonalSpot). `Neutral` and `Monochrome` are out
 * because a board is the case *for* colour: monochrome derives a grey one and
 * neutral a near-grey one, which is a fine answer to a different question.
 * Whoever picks a scheme at random must pick from those three — see the mirror
 * in `smarty/src/server/billboard-updates.ts`, which cannot import this module.
 */
export const BILLBOARD_MODEL: PaletteModel = PaletteModel.M3Expressive

/**
 * Dark, always. A board is a lit object in a dim room, and flipping a wall of
 * signage between light and dark from one surface to the next reads as a fault
 * rather than as variety. Colour is what varies on a board; brightness is not.
 */
export const BILLBOARD_BRIGHTNESS: ThemeBrightness = ThemeBrightness.Dark

/** Page body ground for the board — the neutral tone the whole surface ladder reads against. */
const BILLBOARD_RADIUS: int = 16

/**
 * Builds a billboard theme from a triplet.
 *
 * Page bodies inside a `SlideCanvas` are standard A2UI components, but preso
 * slide themes register styles for only the few components preso's own widgets
 * read (`Text` with a single `h4`, `Graph` with a legend), and a missing
 * sub-style makes `Styles.innerStyleOf` throw — killing the surface. Registering
 * A2UI's builders last keeps preso reading its tokens from the theme description
 * while every themed component below resolves.
 */
function billboardTheme(palette: ThemeTriplet, density: SlideDensitySpec, radius: int): Theme {
    const theme = paletteSlideTheme(palette.palette(), density, radius)
    theme.setStyles(A2UIThemeStylesBuilders)
    return theme
}

/** The board's theme. Dark: a signage panel is a lit object in a dim room. */
export const BILLBOARD_THEME: Theme = billboardTheme(
    new ThemeTriplet(BILLBOARD_SEED, BILLBOARD_BRIGHTNESS, BILLBOARD_MODEL),
    BILLBOARD_DENSITY,
    BILLBOARD_RADIUS)

/**
 * Installs the billboard [Theme] for everything under `content`.
 *
 * The billboard catalog draws from the full role set, so it needs a slide theme
 * in scope — a2ui's own theme resolves the component styles but not the
 * presentation roles. [BillboardSurfaceRoot] installs this once around the whole
 * surface tree; a host that manages its own surfaces installs it the same way.
 */
@memo
export function ProvideBillboardTheme(@memo content: () => void): void {
    withTheme(BILLBOARD_THEME, content)
}
