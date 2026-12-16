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

import { ThemeJSONParser, ThemeMaker, extractColors, paletteModelFor } from "arktsx.a2ui"
import { Color, PaletteModel, PaletteRole, ThemeBrightness, ThemeTriplet } from "arktsx.ui"

/**
 * Regression: A2UI `createSurface.theme` is a flat shorthand
 * ({primaryColor, iconUrl, agentDisplayName}), not the full ThemeJSON shape.
 * A primary-variant Button used to render black text on a black background
 * because `primaryColor` was dropped (primary defaulted to black) and
 * `text.onPrimary` defaulted to black too. This pins both defaults.
 */
export function testThemeContrast(): void {
    console.log("[TEST] Testing flat primaryColor theme contrast...")

    // The exact repro payload from the bug report: only `primaryColor` is set.
    const themeJSON = ThemeJSONParser.parse('{"primaryColor":"#1976D2"}')

    // 1. primaryColor is honored as the primary color (was: black).
    assertEq(themeJSON.colors.primary, "#1976D2", "colors.primary should honor primaryColor")

    // 2. on-primary text defaults to white, never to the primary color itself.
    assertEq(themeJSON.colors.text.onPrimary, "#FFFFFF", "colors.text.onPrimary should default to white")

    // 3. The extracted Colors map on-primary to the button foreground (white),
    //    while the filled button background is the primary color (blue).
    const colors = extractColors(themeJSON.colors)
    if (!colors.base.primary.equals(Color.parse("#1976D2"))) {
        throw new Error("base.primary should be #1976D2, got " + colors.base.primary.toString())
    }
    if (!colors.foreground.button.equals(Color.White)) {
        throw new Error("foreground.button should be white, got " + colors.foreground.button.toString())
    }

    console.log("[TEST] theme-contrast test passed")
}

/**
 * The triplet extension on the same shorthand: `primaryColor` plus the
 * selection model and the brightness. The point of it is that a surface can
 * name *how* its colours were chosen, so it does not have to enumerate every
 * role — and that saying nothing about them leaves the old path untouched.
 */
export function testTripletTheme(): void {
    console.log("[TEST] Testing triplet theme extension...")

    const seed = "#589CFF"
    const parsed = ThemeJSONParser.parse(
        '{"primaryColor":"' + seed + '","colorModel":"expressive","brightness":"dark"}')
    assertEq(parsed.colorModel ?? "", "expressive", "colorModel should parse")
    assertEq(parsed.brightness ?? "", "dark", "brightness should parse")

    // The theme is derived, not read: `base.primary` is the scheme's primary
    // tone (80 in dark), which is not the seed.
    const theme = ThemeMaker.make(parsed)
    const expected = new ThemeTriplet(
        // @SuppressWarnings("redundant-non-null-assertion")
        Color.parse(seed)!, ThemeBrightness.Dark, PaletteModel.M3Expressive).palette()
    if (!theme.isDark) throw new Error("a dark triplet should build a dark theme")
    if (!theme.colors.base.primary.equals(expected.primary)) {
        throw new Error("base.primary should be the derived primary, got " + theme.colors.base.primary.toString())
    }
    // ...and the families a hand-written colour list could not reach are filled.
    if (!theme.colors.container.tertiary.equals(expected.color(PaletteRole.TertiaryContainer))) {
        throw new Error("container.tertiary should come from the derived palette")
    }
    if (!theme.colors.inverse.surface.equals(expected.inverseSurface)) {
        throw new Error("inverse.surface should come from the derived palette")
    }

    // A payload without the extension keeps the old path byte-for-byte.
    const flat = ThemeJSONParser.parse('{"primaryColor":"' + seed + '"}')
    if (flat.colorModel !== undefined || flat.brightness !== undefined) {
        throw new Error("a payload without the extension must not gain one")
    }
    // @SuppressWarnings("redundant-non-null-assertion")
    if (!ThemeMaker.make(flat).colors.base.primary.equals(Color.parse(seed)!)) {
        throw new Error("the flat path should carry the seed through unchanged")
    }

    // Half a triplet is not a triplet: a model with no brightness derives nothing.
    const half = ThemeJSONParser.parse('{"primaryColor":"' + seed + '","colorModel":"expressive"}')
    // @SuppressWarnings("redundant-non-null-assertion")
    if (!ThemeMaker.make(half).colors.base.primary.equals(Color.parse(seed)!)) {
        throw new Error("colorModel without brightness must fall back to the flat path")
    }

    // A grey seed is refused — it carries no hue, so the "primary" asked for
    // would not be the primary delivered.
    const grey = ThemeJSONParser.parse(
        '{"primaryColor":"#808080","colorModel":"expressive","brightness":"dark"}')
    // @SuppressWarnings("redundant-non-null-assertion")
    if (!ThemeMaker.make(grey).colors.base.primary.equals(Color.parse("#808080")!)) {
        throw new Error("an achromatic seed must fall back to the flat path")
    }

    // Unknown model names degrade to the default scheme rather than throwing —
    // same rule as an unknown text role.
    if (paletteModelFor("fruit-salad") !== PaletteModel.M3TonalSpot) {
        throw new Error("an unknown model should degrade to tonal-spot")
    }

    console.log("[TEST] triplet theme extension test passed")
}

export function main(): void {
    testThemeContrast()
    testTripletTheme()
}

function assertEq(actual: string, expected: string, message: string): void {
    if (actual !== expected) {
        throw new Error(message + " (expected " + expected + ", got " + actual + ")")
    }
}
