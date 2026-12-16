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

/**
 * A2UI theme spec — the domain type for a parsed theme (ThemeJSON).
 *
 * This is a leaf module (only type declarations, no `./` imports) so any other
 * module — state, surfaceManager, a2uiThemeMaker, a2uiParser — can reference it
 * without import cycles. The a2ui analogue of the framework's ThemeDescription.
 *
 * jsonx.JsonElement must NOT appear here: it is a parsing/serialization type and
 * stays at the parser boundary (a2uiParser / ThemeOptions.fromJSON).
 */

// API design of a2ui json theme
// source
export interface ThemeJSON {
    name: string
    // @SuppressWarnings("optional-interface-property")
    description?: string
    // @SuppressWarnings("optional-interface-property")
    version?: string
    colors: ThemeColors
    typography: ThemeTypography
    spacing: ThemeSpacing
    borders: ThemeBorders
    shadows: ThemeShadows
    transitions: ThemeTransitions
    /**
     * Triplet extension — *how the colours were chosen*, rather than what they
     * are. `primaryColor` plus a selection model plus a brightness is enough to
     * produce every one of the scheme's roles, so a surface that names all three
     * does not have to enumerate the other fifty-odd.
     *
     * When both are present `colors.primary` is read as the seed and the rest of
     * `colors` is ignored; the palette is derived instead. When either is absent
     * the theme is built from `colors` exactly as before, so a surface that does
     * not know about the extension is unaffected.
     *
     * Wire names: `colorModel` is one of `tonal-spot`, `vibrant`, `expressive`,
     * `neutral`, `monochrome`; `brightness` is `light` or `dark`.
     */
    // @SuppressWarnings("optional-interface-property")
    colorModel?: string
    // @SuppressWarnings("optional-interface-property")
    brightness?: string
}

// colors
export interface ThemeColors {
    primary: string
    primaryVariant: string
    secondary: string
    secondaryVariant: string
    success: string
    warning: string
    error: string
    info: string
    text: ThemeTextColors
    background: ThemeBackgroundColors
    border: ThemeBorderColors
}

export interface ThemeTextColors {
    onPrimary: string
    onSecondary: string
    onBackground: string
    disabled: string
}

export interface ThemeBackgroundColors {
    primary: string
    secondary: string
    surface: string
    disabled: string
}

export interface ThemeBorderColors {
    primary: string
    pressed: string
    hover: string
    focus: string
}

// typography
export interface ThemeTypographyFontSize {
    h1: string
    h2: string
    h3: string
    h4: string
    h5: string
    body: string
    caption: string
    button: string
}
export interface ThemeTypographyFontWeight {
    h1: string
    h2: string
    h3: string
    h4: string
    h5: string
    body: string
    caption: string
    button: string
}
export interface ThemeTypographyLineHeight {
    h1: string
    h2: string
    h3: string
    h4: string
    h5: string
    body: string
    caption: string
    button: string
}
export interface ThemeTypographyLetterSpacing {
    h1: string
    h2: string
    h3: string
    h4: string
    h5: string
    body: string
    caption: string
    button: string
}
export interface ThemeTypography {
    fontFamily: string
    fontSize: ThemeTypographyFontSize
    fontWeight: ThemeTypographyFontWeight
    lineHeight: ThemeTypographyLineHeight
    letterSpacing: ThemeTypographyLetterSpacing
}

// spacing
export interface ThemeSpacing {
    xs: string
    sm: string
    md: string
    lg: string
    xl: string
    xxl: string
    textMargin: string
    cardPadding: string
    buttonPadding: string
    inputPadding: string
}

// borders
export interface ThemeBordersRadius {
    xs: string
    sm: string
    md: string
    lg: string
    xl: string
    xxl: string
    full: string
    card: string
}
export interface ThemeBordersWidth {
    thin: string
    medium: string
    thick: string
}

export interface ThemeBorders {
    radius: ThemeBordersRadius
    width: ThemeBordersWidth
}

// shadows
export interface ThemeShadows {
    xs: string
    sm: string
    md: string
    lg: string
    xl: string
    xxl: string
}

// animations
export interface ThemeTransitionsDuration {
    fast: string
    base: string
    slow: string
}

// TODO: useless
export interface ThemeTransitionsEasing {
    linear: string
    ease: string
    easeIn: string
    easeOut: string
    easeInOut: string
}

export interface ThemeTransitions {
    duration: ThemeTransitionsDuration
    easing: ThemeTransitionsEasing
}
