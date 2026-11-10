/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License")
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

import { readFileSync } from "arktsx.io"
import { ThemeJSONParser } from "arktsx.a2ui"

export async function main(): Promise<void> {
    console.log("[DEBUG] Testing JSON parser...")

    const jsonString = readFileSync("./resources/theme-v8-purple.json")
    const defaultString = readFileSync("./resources/theme-v1-default.json")

    console.log("[DEBUG] Parsing JSON...")
    const themeJSON = ThemeJSONParser.parse(jsonString, defaultString)


    console.log("[DEBUG] Parsed theme name: " + themeJSON.name)
    console.log("[TEST] === Parsed ThemeJSON ===")
    
    console.log("[TEST] Name: " + themeJSON.name)
    console.log("[TEST] Description: " + (themeJSON.description ?? "none"))
    console.log("[TEST] Version: " + (themeJSON.version ?? "none"))

    console.log("[TEST] === Colors ===")
    console.log("[TEST] Primary: " + themeJSON.colors.primary)
    console.log("[TEST] Primary Variant: " + themeJSON.colors.primaryVariant)
    console.log("[TEST] Secondary: " + themeJSON.colors.secondary)
    console.log("[TEST] Secondary Variant: " + themeJSON.colors.secondaryVariant)
    console.log("[TEST] Success: " + themeJSON.colors.success)
    console.log("[TEST] Warning: " + themeJSON.colors.warning)
    console.log("[TEST] Error: " + themeJSON.colors.error)
    console.log("[TEST] Info: " + themeJSON.colors.info)

    console.log("[TEST] === Text Colors ===")
    console.log("[TEST] On Primary: " + themeJSON.colors.text.onPrimary)
    console.log("[TEST] On Secondary: " + themeJSON.colors.text.onSecondary)
    console.log("[TEST] On Background: " + themeJSON.colors.text.onBackground)
    console.log("[TEST] Disabled: " + themeJSON.colors.text.disabled)

    console.log("[TEST] === Background Colors ===")
    console.log("[TEST] Primary: " + themeJSON.colors.background.primary)
    console.log("[TEST] Secondary: " + themeJSON.colors.background.secondary)
    console.log("[TEST] Surface: " + themeJSON.colors.background.surface)
    console.log("[TEST] Disabled: " + themeJSON.colors.background.disabled)

    console.log("[TEST] === Border Colors ===")
    console.log("[TEST] Primary: " + themeJSON.colors.border.primary)
    console.log("[TEST] Pressed: " + themeJSON.colors.border.pressed)
    console.log("[TEST] Hover: " + themeJSON.colors.border.hover)
    console.log("[TEST] Focus: " + themeJSON.colors.border.focus)

    console.log("[TEST] === Typography ===")
    console.log("[TEST] Font Family: " + themeJSON.typography.fontFamily)
    console.log("[TEST] === Font Sizes ===")
    console.log("[TEST] H1: " + themeJSON.typography.fontSize.h1)
    console.log("[TEST] H2: " + themeJSON.typography.fontSize.h2)
    console.log("[TEST] H3: " + themeJSON.typography.fontSize.h3)
    console.log("[TEST] H4: " + themeJSON.typography.fontSize.h4)
    console.log("[TEST] H5: " + themeJSON.typography.fontSize.h5)
    console.log("[TEST] Body: " + themeJSON.typography.fontSize.body)
    console.log("[TEST] Caption: " + themeJSON.typography.fontSize.caption)
    console.log("[TEST] === Font Weights ===")
    console.log("[TEST] H1: " + themeJSON.typography.fontWeight.h1)
    console.log("[TEST] H2: " + themeJSON.typography.fontWeight.h2)
    console.log("[TEST] H3: " + themeJSON.typography.fontWeight.h3)
    console.log("[TEST] H4: " + themeJSON.typography.fontWeight.h4)
    console.log("[TEST] H5: " + themeJSON.typography.fontWeight.h5)
    console.log("[TEST] Body: " + themeJSON.typography.fontWeight.body)
    console.log("[TEST] Caption: " + themeJSON.typography.fontWeight.caption)
    console.log("[TEST] === Line Heights ===")
    console.log("[TEST] H1: " + themeJSON.typography.lineHeight.h1)
    console.log("[TEST] H2: " + themeJSON.typography.lineHeight.h2)
    console.log("[TEST] H3: " + themeJSON.typography.lineHeight.h3)
    console.log("[TEST] H4: " + themeJSON.typography.lineHeight.h4)
    console.log("[TEST] H5: " + themeJSON.typography.lineHeight.h5)
    console.log("[TEST] Body: " + themeJSON.typography.lineHeight.body)
    console.log("[TEST] Caption: " + themeJSON.typography.lineHeight.caption)
    console.log("[TEST] === Letter Spacing ===")
    console.log("[TEST] H1: " + themeJSON.typography.letterSpacing.h1)
    console.log("[TEST] H2: " + themeJSON.typography.letterSpacing.h2)
    console.log("[TEST] H3: " + themeJSON.typography.letterSpacing.h3)
    console.log("[TEST] H4: " + themeJSON.typography.letterSpacing.h4)
    console.log("[TEST] H5: " + themeJSON.typography.letterSpacing.h5)
    console.log("[TEST] Body: " + themeJSON.typography.letterSpacing.body)
    console.log("[TEST] Caption: " + themeJSON.typography.letterSpacing.caption)

    console.log("[TEST] === Spacing ===")
    console.log("[TEST] XS: " + themeJSON.spacing.xs)
    console.log("[TEST] SM: " + themeJSON.spacing.sm)
    console.log("[TEST] MD: " + themeJSON.spacing.md)
    console.log("[TEST] LG: " + themeJSON.spacing.lg)
    console.log("[TEST] XL: " + themeJSON.spacing.xl)
    console.log("[TEST] XXL: " + themeJSON.spacing.xxl)
    console.log("[TEST] Text Margin: " + themeJSON.spacing.textMargin)
    console.log("[TEST] Card Padding: " + themeJSON.spacing.cardPadding)
    console.log("[TEST] Button Padding: " + themeJSON.spacing.buttonPadding)
    console.log("[TEST] Input Padding: " + themeJSON.spacing.inputPadding)

    console.log("[TEST] === Border Radius ===")
    console.log("[TEST] XS: " + themeJSON.borders.radius.xs)
    console.log("[TEST] SM: " + themeJSON.borders.radius.sm)
    console.log("[TEST] MD: " + themeJSON.borders.radius.md)
    console.log("[TEST] LG: " + themeJSON.borders.radius.lg)
    console.log("[TEST] XL: " + themeJSON.borders.radius.xl)
    console.log("[TEST] XXL: " + themeJSON.borders.radius.xxl)
    console.log("[TEST] Full: " + themeJSON.borders.radius.full)
    console.log("[TEST] Card: " + themeJSON.borders.radius.card)

    console.log("[TEST] === Border Width ===")
    console.log("[TEST] Thin: " + themeJSON.borders.width.thin)
    console.log("[TEST] Medium: " + themeJSON.borders.width.medium)
    console.log("[TEST] Thick: " + themeJSON.borders.width.thick)

    console.log("[TEST] === Shadows ===")
    console.log("[TEST] XS: " + themeJSON.shadows.xs)
    console.log("[TEST] SM: " + themeJSON.shadows.sm)
    console.log("[TEST] MD: " + themeJSON.shadows.md)
    console.log("[TEST] LG: " + themeJSON.shadows.lg)
    console.log("[TEST] XL: " + themeJSON.shadows.xl)
    console.log("[TEST] XXL: " + themeJSON.shadows.xxl)

    console.log("[TEST] === Transitions Duration ===")
    console.log("[TEST] Fast: " + themeJSON.transitions.duration.fast)
    console.log("[TEST] Base: " + themeJSON.transitions.duration.base)
    console.log("[TEST] Slow: " + themeJSON.transitions.duration.slow)

    console.log("[TEST] === Transitions Easing ===")
    console.log("[TEST] Linear: " + themeJSON.transitions.easing.linear)
    console.log("[TEST] Ease: " + themeJSON.transitions.easing.ease)
    console.log("[TEST] Ease In: " + themeJSON.transitions.easing.easeIn)
    console.log("[TEST] Ease Out: " + themeJSON.transitions.easing.easeOut)
    console.log("[TEST] Ease In Out: " + themeJSON.transitions.easing.easeInOut)

    console.log("[DEBUG] Test completed!")
}
