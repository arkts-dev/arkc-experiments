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

import { Assert, suite, test } from "@koalaui/harness"
import { lerpRGB } from "arktsx.ui"
import { Color, Colors, PaletteModel, PaletteRole, Theme, ThemeBrightness, ThemePalette, ThemeTriplet } from "arktsx.ui"
import {
    AURORA_THEME,
    BACKDROP_GLOW_PEAK,
    BACKDROP_MIN_CONTRAST,
    DENSE_DENSITY,
    glowMixWeight,
    HUAWEI_DARK_THEME,
    HUAWEI_THEME,
    LIGHT_THEME,
    MIDNIGHT_THEME,
    MilestoneStatus,
    milestoneChipFill,
    milestoneChipInk,
    paletteSlideTheme,
    SlideTheme,
    themeWithDensity,
} from "../lib/index"

// The named palettes are hand-written, so the extended role families are
// derived for them rather than taken from a tone ladder. These tests pin the
// two properties that derivation has to hold: every family is *populated* (the
// bug was that it was not, and every dark preset silently read the light
// baseline), and the families that must invert with the brightness do.

const NAMED: Array<Theme> = [MIDNIGHT_THEME, LIGHT_THEME, AURORA_THEME, HUAWEI_THEME, HUAWEI_DARK_THEME]

/** The reference's light baseline values the families used to fall back to. */
const LIGHT_BASELINE = new Colors()

function luma(c: Color): number {
    return c.luma
}

export function testThemeRoleFamilies(): void {
    suite("preso theme role families", () => {
        test("every named preset populates the extended families", () => {
            for (const theme of NAMED) {
                const colors = theme.colors
                // Container: was `Colors`' field default, i.e. the reference's
                // light lavender, in every preset including the dark ones.
                Assert.isFalse(colors.container.primary.equals(LIGHT_BASELINE.container.primary))
                Assert.isFalse(colors.container.tertiary.equals(LIGHT_BASELINE.container.tertiary))
                Assert.isFalse(colors.inverse.surface.equals(LIGHT_BASELINE.inverse.surface))
                Assert.isFalse(colors.fixed.primaryDim.equals(LIGHT_BASELINE.fixed.primaryDim))
                Assert.isFalse(colors.dim.primary.equals(LIGHT_BASELINE.dim.primary))
                Assert.isFalse(colors.scrim.color.equals(LIGHT_BASELINE.scrim.color))
            }
        })

        test("a dark preset's containers are dark and a light preset's are light", () => {
            const dark = HUAWEI_DARK_THEME.colors
            const light = HUAWEI_THEME.colors
            Assert.isTrue(luma(dark.container.tertiary) < 0.5)
            Assert.isTrue(luma(light.container.tertiary) > 0.5)
            Assert.isTrue(luma(dark.container.primary) < 0.5)
            Assert.isTrue(luma(light.container.primary) > 0.5)
        })

        test("container ink is legible against its container", () => {
            for (const theme of NAMED) {
                const colors = theme.colors
                const pairs = [
                    colors.container.primary, colors.container.onPrimary,
                    colors.container.secondary, colors.container.onSecondary,
                    colors.container.tertiary, colors.container.onTertiary,
                    colors.container.error, colors.container.onError,
                ]
                for (let i = 0; i < pairs.length; i += 2) {
                    const ratio = pairs[i].contrastWith(pairs[i + 1])
                    Assert.isTrue(ratio >= 3.0)
                }
            }
        })

        test("the inverse surface runs opposite to the page", () => {
            for (const theme of NAMED) {
                const colors = theme.colors
                const pageDark = luma(colors.background.primary) < 0.5
                const inverseDark = luma(colors.inverse.surface) < 0.5
                Assert.isTrue(pageDark != inverseDark)
                // ...and its ink runs opposite to it, or it would not read.
                Assert.isTrue((luma(colors.inverse.onSurface) < 0.5) != inverseDark)
            }
        })

        test("the veil is dark whatever the brightness", () => {
            for (const theme of NAMED) {
                Assert.isTrue(luma(theme.colors.scrim.color) < 0.4)
            }
        })

        test("the fixed family does not move with the brightness", () => {
            // Same brand accent, so the two Huawei presets agree on the fixed
            // family while disagreeing about everything the page is made of.
            Assert.isTrue(HUAWEI_THEME.colors.fixed.primary.equals(HUAWEI_DARK_THEME.colors.fixed.primary))
            Assert.isFalse(HUAWEI_THEME.colors.background.primary.equals(HUAWEI_DARK_THEME.colors.background.primary))
        })

        test("SlideTheme exposes the families it now reads", () => {
            const slide = SlideTheme.fromTheme(HUAWEI_DARK_THEME)
            Assert.isTrue(slide.tertiaryContainer.luma < 0.5)
            Assert.isTrue(slide.onTertiaryContainer.luma > 0.5)
            Assert.isTrue(slide.scrim.luma < 0.4)
            // The step cycle walks all three accent families, then wraps.
            Assert.isTrue(slide.accentAt(0).equals(slide.primary))
            Assert.isTrue(slide.accentAt(1).equals(slide.secondary))
            Assert.isTrue(slide.accentAt(2).equals(slide.tertiary))
            Assert.isTrue(slide.accentAt(3).equals(slide.primary))
        })
    })
}

/**
 * The backdrop is the largest area on a slide and the text is written on top of
 * it, so the only thing that matters about a glow is the contrast it leaves.
 * This has regressed twice — once to a hardcoded wash that ignored the theme,
 * once to a half-way mix that put pale blue numerals on a mid-blue field — so it
 * is pinned rather than eyeballed.
 */
export function testBackdropContrast(): void {
    suite("preso backdrop contrast", () => {
        test("every named preset's glows leave the text its contrast", () => {
            for (const theme of NAMED) {
                const slide = SlideTheme.fromTheme(theme)
                const ground = slide.background
                const text = slide.textPrimary
                const families = [slide.primary, slide.tertiary, slide.secondary]
                for (const family of families) {
                    const w = glowMixWeight(ground, family, text)
                    const glow = lerpRGB(w, ground, family)
                    const peak = lerpRGB(BACKDROP_GLOW_PEAK, ground, glow)
                    const ratio = peak.contrastWith(text)
                    Assert.isTrue(ratio >= BACKDROP_MIN_CONTRAST)
                }
            }
        })

        test("a bright accent on a dark page still gets some glow", () => {
            // The solver must not collapse to zero for an ordinary theme: a
            // backdrop with no wash at all is not a backdrop.
            const slide = SlideTheme.fromTheme(MIDNIGHT_THEME)
            const w = glowMixWeight(slide.background, slide.primary, slide.textPrimary)
            Assert.isTrue(w > 0.0)
        })

        test("a family that would swallow the text is held back further", () => {
            // White text on a white-ish family leaves no room, so the solver has
            // to give the glow less rope than it gives a dark one.
            const slide = SlideTheme.fromTheme(MIDNIGHT_THEME)
            const permissive = glowMixWeight(slide.background, slide.primary, slide.textPrimary)
            const tight = glowMixWeight(slide.background, Color.White, Color.White)
            Assert.isTrue(tight <= permissive)
        })
    })
}

/**
 * The three text weights must be three *different* colours, ordered.
 *
 * They were read out of the `text` slots, which `toColors()` maps by purpose
 * (every heading level takes `onSurface`, `body`/`caption` take
 * `onSurfaceVariant`). That made `textPrimary` the weaker tone while
 * `textSecondary` and `textMuted` both took the stronger one — the ramp
 * inverted and collapsed, and a step label and its detail line rendered the
 * identical `#C3C0FF`. They read `foreground.level1..3` now: the emphasis ramp
 * the palette actually populates, and the same three slots the nine-role
 * presets write.
 */
export function testTextEmphasisRamp(): void {
    suite("preso text emphasis", () => {
        test("the three weights are three colours, on every preset", () => {
            for (const theme of NAMED) {
                const slide = SlideTheme.fromTheme(theme)
                Assert.isFalse(slide.textPrimary.equals(slide.textSecondary))
                Assert.isFalse(slide.textSecondary.equals(slide.textMuted))
                Assert.isFalse(slide.textPrimary.equals(slide.textMuted))
            }
        })

        test("on a derived palette the ramp runs strong to weak", () => {
            // Derived themes express the ramp as one tone at descending alpha,
            // so `luma` is blind to it — compare alpha, not brightness.
            const palette = new ThemeTriplet(
                Color.rgb(88, 156, 255), ThemeBrightness.Dark, PaletteModel.M3Expressive).palette()
            const slide = SlideTheme.fromTheme(paletteSlideTheme(palette, DENSE_DENSITY, 8))
            Assert.isTrue(slide.textPrimary.alpha > slide.textSecondary.alpha)
            Assert.isTrue(slide.textSecondary.alpha > slide.textMuted.alpha)
            Assert.isTrue(slide.textPrimary.equals(palette.onSurface))
        })
    })
}

/**
 * A semantic fill is still a fill: it needs an ink chosen against *it*, not
 * against the page. The milestone chips hardcoded their fills (a pale green and
 * an amber, both light) while taking their ink from `textPrimary`, so on a dark
 * deck the labels measured 1.08:1 and 1.46:1 — present, and invisible.
 */
export function testMilestoneChipContrast(): void {
    suite("preso milestone chips", () => {
        test("every status chip's label reads in every preset", () => {
            for (const theme of NAMED) {
                const slide = SlideTheme.fromTheme(theme)
                for (const fill of [slide.positive, slide.attention, slide.surface]) {
                    const ink = milestoneChipInk(slide, fill)
                    Assert.isTrue(fill.contrastWith(ink) >= 4.5)
                }
            }
        })

        test("the chips stay distinguishable from the page", () => {
            // Not just legible on: a chip that matches the page is not a chip.
            // The neutral one is the interesting case — the flat palettes set
            // the page and the card to the same colour, so a neutral chip taken
            // from the surface ladder was white on white.
            const statuses = [MilestoneStatus.Done, MilestoneStatus.Current, MilestoneStatus.Planned]
            for (const theme of NAMED) {
                const slide = SlideTheme.fromTheme(theme)
                for (const status of statuses) {
                    const fill = milestoneChipFill(slide, status)
                    Assert.isFalse(fill.equals(slide.background))
                    Assert.isTrue(fill.contrastWith(slide.background) > 1.05)
                }
            }
        })
    })
}

export function testThemeDensityProjection(): void {
    suite("preso density projection", () => {
        test("re-projecting a theme moves type and spacing, not colour", () => {
            const base = MIDNIGHT_THEME
            const dense = themeWithDensity(base, DENSE_DENSITY)
            // Colours are the identity the projection must preserve.
            Assert.isTrue(dense.colors.background.primary.equals(base.colors.background.primary))
            Assert.isTrue(dense.colors.base.primary.equals(base.colors.base.primary))
            Assert.isTrue(dense.colors.container.primary.equals(base.colors.container.primary))
            Assert.isTrue(dense.isDark == base.isDark)
            // Type and spacing are what it is for.
            Assert.isTrue(dense.typography.h1.fontSize < base.typography.h1.fontSize)
            Assert.isTrue((dense.spacing.get("gap") ?? 0) < (base.spacing.get("gap") ?? 0))
            // The copy keeps the original's style builders, so the component
            // styles it resolves are the same ones.
            Assert.isTrue(dense.styleOf("Text").innerStyles !== undefined)
        })

        test("re-projecting does not mutate the theme it projects", () => {
            const base = LIGHT_THEME
            const before = base.typography.h1.fontSize
            themeWithDensity(base, DENSE_DENSITY)
            Assert.equal(base.typography.h1.fontSize, before)
        })

        test("a derived palette builds a slide theme at any density", () => {
            const palette: ThemePalette = new ThemeTriplet(
                Color.rgb(88, 156, 255), ThemeBrightness.Dark, PaletteModel.M3Expressive).palette()
            const theme = paletteSlideTheme(palette, DENSE_DENSITY, 8)
            Assert.isTrue(theme.isDark)
            Assert.isTrue(theme.colors.base.primary.equals(palette.primary))
            Assert.isTrue(theme.colors.container.tertiary.equals(palette.color(PaletteRole.TertiaryContainer)))
        })
    })
}

export function main(): void {
    testThemeRoleFamilies()
    testThemeDensityProjection()
    testBackdropContrast()
    testMilestoneChipContrast()
    testTextEmphasisRamp()
}
