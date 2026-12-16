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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    contextLocalScope,
} from "arkui.incremental.runtime"
import {
    FontSlant,
    FontStyle,
    FontWeight,
    FontWidth,
    Pair,
} from "arktsx.graphics"
import { Color } from "../graphics"
import { Colors } from "./colors"
import {
    FontFamily,
} from "../graphics/fonts"
import { shadow, shadowBlur } from "../graphics/shadow"
import { stroke } from "../graphics/stroke"
import { Alignment } from "../layout/alignment"
import { indents } from "../layout/indents"
import { size } from "../layout/size"
import { SizePolicy } from "../layout/policy"
import {
    Shapes,
    RoundedCornerShape,
    CircularShape,
    RectangularShape,
} from "./shapes"
import {
    ThemeSpacing,
    ThemePadding,
    ThemeShadows,
    ThemeStroke,
    Padding,
    Stroke,
} from "./borders"
import { Theme, StyleMaker, StyleBuilder, ThemeDescription, setSystemTheme } from "./theme"
import { Typography } from "./typography"
import { TextStyle, Style } from "../components"
import { textOptions } from "../components/text"
import {
    InternalNamedStates
} from "../utils/names"


export const OhosThemeColorsLight: Colors = Colors.fromPalette(
    // base — OpenHarmony system colors (official OHOS values)
    { primary: Color.create(0x007DFF), error: Color.create(0xFA2A2D), disable: Color.create(0x33182431) },
    // background — OHOS hierarchy: primary=#FFFFFF (main), secondary=#F1F3F5 (panels), surface=#FFFFFF
    { primary: Color.create(0xFFFFFF), secondary: Color.create(0xF1F3F5), surface: Color.create(0xFFFFFF) },
    // foreground — OHDS gray scale using #182431 base at standard opacity levels
    // OHDS specifies: 100%, 60%, 40%, 20% opacity
    { button: Color.create(0xFFFFFFFF), level1: Color.create(0xFF182431), level2: Color.create(0x99182431),
      level3: Color.create(0x66182431), level4: Color.create(0x33182431), select: Color.create(0x007DFF).withAlpha(120) },
    // interactive state — OHOS hover/press at 5%/10% opacity
    { hover: Color.create(0x017af9), press: Color.create(0x0377f4) },
    // semantic — OHOS system semantic colors
    { rating: Color.create(0xFF9800), success: Color.create(0x00CB87), info: Color.create(0x007DFF), warning: Color.create(0xFF7500) },
    // text hierarchy — OHDS typographic color scale, 100% opaque
    { h1: Color.create(0xFF182431), h2: Color.create(0xFF182431), h3: Color.create(0xFF182431),
      h4: Color.create(0x99182431), h5: Color.create(0x66182431), caption: Color.create(0x66182431), body: Color.create(0xFF182431) }
)

export const OhosThemeColorsDark: Colors = Colors.fromPalette(
    // base — OHOS dark mode: primary darkens to #006CDE per official spec
    { primary: Color.create(0x006CDE), error: Color.create(0xE64548), disable: Color.create(0x33FFFFFF) },
    // background — OHOS dark hierarchy: primary=#18181A (main), secondary=#000000 (panels), surface=#3A3A3C
    { primary: Color.create(0x18181A), secondary: Color.create(0x000000), surface: Color.create(0x3A3A3C) },
    // foreground — white at OHDS standard opacity levels (100%, 60%, 40%, 20%)
    { button: Color.create(0xFFFFFFFF), level1: Color.create(0xFFFFFFFF), level2: Color.create(0x99FFFFFF),
      level3: Color.create(0x66FFFFFF), level4: Color.create(0x33FFFFFF), select: Color.create(0x006CDE).withAlpha(120) },
    // interactive state — OHOS hover/press at 10%/15% white opacity
    { hover: Color.create(0x016ad9), press: Color.create(0x0367d4) },
    // semantic — OHOS dark-adapted variants
    { rating: Color.create(0xFF9800), success: Color.create(0x00B377), info: Color.create(0x006CDE), warning: Color.create(0xBA5500) },
    // text hierarchy — white at OHDS standard opacity levels
    { h1: Color.create(0xFFFFFFFF), h2: Color.create(0xFFFFFFFF), h3: Color.create(0xFFFFFFFF),
      h4: Color.create(0x99FFFFFF), h5: Color.create(0x66FFFFFF), caption: Color.create(0x66FFFFFF), body: Color.create(0xFFFFFFFF) }
)


// On non-OHOS platforms, loads HarmonyOS Sans from a CDN; OHOS devices use FontFamily.Default.
export function HarmonyOSSans(
    url: string
): FontFamily {
    return FontFamily.fromUrl(url)
}

export function OhosThemeTypography(
    defaultFontFamily: FontFamily = FontFamily.Default
): Typography {
    return new Typography(
        defaultFontFamily,
        textOptions(34, FontStyle.make(FontWeight.BOLD, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(28, FontStyle.make(FontWeight.SEMI_BOLD, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(24, FontStyle.make(FontWeight.SEMI_BOLD, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(20, FontStyle.make(FontWeight.SEMI_BOLD, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(18, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(16, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(16, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(14, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(16, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(14, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(14, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(12, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
        textOptions(10, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily),
    )
}

// Shared typography instance — typography is theme-independent (does not vary by light/dark).
const OhosTypography: Typography = OhosThemeTypography()


export const OhosThemeShapes: Shapes = new Shapes(
    RoundedCornerShape(36),
    RoundedCornerShape(24),
    RoundedCornerShape(18),
    RoundedCornerShape(12),
    RoundedCornerShape(4),
    RectangularShape(),
    CircularShape(),
)


export const OhosThemeSpacing: ThemeSpacing = ((): ThemeSpacing => {
    const s = new ThemeSpacing()
    s.xs = 4; s.sm = 8; s.md = 16; s.lg = 24; s.xl = 32; s.xxl = 48
    return s
})()


export const OhosThemePadding: ThemePadding = ((): ThemePadding => {
    const p = new ThemePadding()
    p.add(Padding.none, indents(0))
    p.add(Padding.xs, indents(4))
    p.sm = indents(8)
    p.md = indents(12)
    p.lg = indents(16)
    p.add(Padding.xl, indents(24))
    p.add(Padding.xxl, indents(32))
    p.containerPadding = indents(16)
    p.textMargin = indents(4, 0, 4, 8)
    p.textMarginLarge = indents(8, 0, 8, 12)
    p.textFieldPadding = indents(12, 16)
    p.buttonPadding = indents(12, 24)
    return p
})()


export const OhosThemeShadows: ThemeShadows = ((): ThemeShadows => {
    const s = new ThemeShadows()
    s.none = shadow(0)
    s.xs = shadow(1, Color.Black.withAlpha(20))
    s.sm = shadow(2, Color.Black.withAlpha(30))
    s.md = shadow(4, Color.Black.withAlpha(40))
    s.lg = shadow(8, Color.Black.withAlpha(50))
    s.xl = shadow(16, Color.Black.withAlpha(60))
    s.xxl = shadow(24, Color.Black.withAlpha(70))
    s.blurSm = shadowBlur(undefined, 4, Color.Black.withAlpha(30))
    s.blurMd = shadowBlur(undefined, 8, Color.Black.withAlpha(40))
    return s
})()


export const OhosThemeStroke: ThemeStroke = ((): ThemeStroke => {
    const s = new ThemeStroke()
    s.add(Stroke.none, 0)
    s.xs = 1; s.sm = 2
    s.add(Stroke.md, 4)
    s.xl = 8
    return s
})()


function ohosThemeDescriptionLight(): ThemeDescription {
    return new ThemeDescription(
        OhosThemeColorsLight,
        OhosTypography,
        OhosThemeShapes,
        OhosThemeSpacing,
        OhosThemePadding,
        OhosThemeShadows,
        OhosThemeStroke,
    )
}

function ohosThemeDescriptionDark(): ThemeDescription {
    return new ThemeDescription(
        OhosThemeColorsDark,
        OhosTypography,
        OhosThemeShapes,
        OhosThemeSpacing,
        OhosThemePadding,
        OhosThemeShadows,
        OhosThemeStroke,
    )
}


export function OhosButton(description: ThemeDescription, isDark: boolean): Style {
    const textStyle: TextStyle = {
        fontSize: 14,
        fontStyle: FontStyle.NORMAL,
    }
    return {
        focusable: true,
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.button,
        stroke: undefined,
        innerStyles: new Map<string, Style>([
            [
                "Rectangle",
                {
                    widthPolicy: SizePolicy.Wrapped,
                    padding: description.padding.buttonPadding,
                }
            ],
            [
                "Equal",
                {
                }
            ],
            [
                "Small",
                {
                    width: 32,
                    height: 32,
                }
            ],
            [
                "Large",
                {
                    width: 56,
                    height: 56,
                }
            ],
            [
                "Filled",
                {
                    color: description.colors.base.primary,
                    foreground: description.colors.foreground.button,
                    shadow: description.shadows.sm,
                    corners: Shapes.toBorder(description.shapes.circular),
                }
            ],
            [
                "Rounded",
                {
                    corners: Shapes.toBorder(description.shapes.medium),
                }
            ],
            [
                "FilledHovered",
                {
                    color: description.colors.state.hover,
                }
            ],
            [
                "FilledPressed",
                {
                    color: description.colors.state.press,
                }
            ],
            [
                "FilledDisabled",
                {
                    backgroundColor: description.colors.background.surface,
                    shadow: description.shadows.none,
                }
            ],
            [
                "Outlined",
                {
                    corners: Shapes.toBorder(description.shapes.circular),
                    stroke: stroke(description.strokes.xs, description.colors.base.primary),
                    foreground: description.colors.base.primary,
                }
            ],
            [
                "OutlinedHovered",
                {
                    stroke: stroke(description.strokes.xs, description.colors.state.hover),
                }
            ],
            [
                "OutlinedPressed",
                {
                    stroke: stroke(description.strokes.xs, description.colors.state.press),
                }
            ],
            [
                "OutlinedDisabled",
                {
                    stroke: stroke(description.strokes.xs, description.colors.background.surface),
                    shadow: description.shadows.none,
                }
            ],
            [
                "Empty",
                {
                    corners: Shapes.toBorder(description.shapes.circular),
                    foreground: description.colors.base.primary,
                }
            ],
            [
                "EmptyHovered",
                {
                    color: description.colors.state.hover.withAlpha(0),
                }
            ],
            [
                "EmptyPressed",
                {
                    color: description.colors.base.primary,
                }
            ],
            [
                "EmptyDisabled",
                {
                    shadow: description.shadows.none,
                }
            ],
            [
                "Text",
                textStyle
            ],
            [
                "TextHovered",
                {
                    color: description.colors.state.hover,
                }
            ],
            [
                "TextPressed",
                {
                    color: description.colors.state.press,
                }
            ],
            [
                "TextDisabledFilled",
                {
                    color: description.colors.background.primary,
                }
            ],
            [
                "TextDisabledEmpty",
                {
                    color: description.colors.background.surface,
                }
            ]
        ])
    }
}

export function OhosCheckBox(description: ThemeDescription, isDark: boolean): Style {
    return {
        size: size(20),
        padding: description.padding.xs,
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.button,
        corners: Shapes.toBorder(description.shapes.verySmall),
        stroke: stroke(description.strokes.sm, description.colors.base.primary),
        innerStyles: new Map<string, Style>()
            .set("Hovered", {
                backgroundColor: description.colors.state.hover,
                stroke: stroke(description.strokes.sm, description.colors.state.hover),
            })
            .set("Disabled", {
                stroke: stroke(description.strokes.sm, description.colors.base.disable),
            })
            .set("DisabledChecked", {
                backgroundColor: description.colors.base.disable,
            })
            .set("DisabledUnchecked", {
                backgroundColor: Color.Transparent,
            })
            .set("Checked", {
                backgroundColor: description.colors.base.primary,
                stroke: stroke(description.strokes.sm, description.colors.base.primary),
            })
    }
}

export function OhosRadio(description: ThemeDescription, isDark: boolean): Style {
    return {
        size: size(20),
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.button,
        innerStyles: new Map<string, Style>()
            .set("Stroke", {
                backgroundColor: description.colors.base.primary,
            })
            .set("Hovered", {
                backgroundColor: description.colors.state.hover,
            })
            .set("Disabled", {
                backgroundColor: description.colors.base.disable,
            })
            .set("Checked", {
                shadow: shadow(4, Color.Black.withAlpha(40)).withClip(true),
            })
            .set("Marker", {
                backgroundColor: description.colors.foreground.button,
            })
            .set("MarkerOff", {
                padding: description.padding.xs,
            })
            .set("MarkerOn", {
                padding: description.padding.md,
            })
    }
}

export function OhosTextField(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.secondary,
        foreground: description.colors.foreground.level1,
        stroke: stroke(description.strokes.sm, description.colors.base.primary),
        padding: description.padding.textFieldPadding,
        corners: Shapes.toBorder(description.shapes.medium),
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.Center,
        innerStyles: new Map<string, Style>()
            .set("Error", {
                stroke: stroke(description.strokes.sm, description.colors.base.error),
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
            })
    }
}

export function OhosCard(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.secondary,
        corners: Shapes.toBorder(description.shapes.large),
        shadow: description.shadows.sm,
        padding: description.padding.lg,
    }
}

export function OhosDivider(description: ThemeDescription, isDark: boolean): Style {
    return {
        color: description.colors.foreground.level4,
        hoverable: false,
        focusable: false,
    }
}

export function OhosToggleButton(description: ThemeDescription, isDark: boolean): Style {
    return {
        color: description.colors.foreground.level4,
        width: 44,
        height: 26,
        padding: indents(2, 1.5, 2, 1.5),
        corners: Shapes.toBorder(description.shapes.circular),
        innerStyles: new Map<string, Style>([
            ["HoveredChecked", {
                color: description.colors.state.hover,
            }],
            ["HoveredUnchecked", {
                color: description.colors.foreground.level3,
            }],
            ["Checked", {
                color: description.colors.base.primary,
                padding: indents(2, 1.5, 2, 1.5),
            }],
            ["Marker", {
                color: Color.White,
                shadow: description.shadows.sm,
                corners: Shapes.toBorder(description.shapes.circular),
            }],
        ])
    }
}

export function OhosSlider(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,
        corners: Shapes.toBorder(description.shapes.circular),
        innerStyles: new Map<string, Style>([
            [
                "Horizontal",
                { height: 40 }
            ],
            [
                "Vertical",
                { width: 40 }
            ],
            [
                "Track",
                {
                    backgroundColor: description.colors.foreground.level4,
                    corners: Shapes.toBorder(description.shapes.circular),
                }
            ],
            [
                "HorizontalTrack",
                { height: 4 }
            ],
            [
                "VerticalTrack",
                { width: 4 }
            ],
            [
                "Handle",
                {
                    backgroundColor: Color.Transparent,
                    corners: Shapes.toBorder(description.shapes.circular),
                }
            ],
            [
                "HandleColor",
                {
                    backgroundColor: Color.Transparent,
                }
            ],
            [
                "HorizontalMarker",
                {
                    size: size(20),
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                    shadow: description.shadows.sm,
                }
            ],
            [
                "VerticalMarker",
                {
                    size: size(20),
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                    shadow: description.shadows.sm,
                }
            ],
            [
                "Progress",
                {
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                }
            ],
        ])
    }
}

export function OhosScrollBar(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,
        alignment: Alignment.EndBottom,
        corners: Shapes.toBorder(description.shapes.circular),
        innerStyles: new Map<string, Style>([
            [
                "Vertical", {
                    width: 4,
                }
            ],
            [
                "Horizontal", {
                    height: 4,
                }
            ],
            [
                "Thumb", {
                    backgroundColor: description.colors.foreground.level4,
                    corners: Shapes.toBorder(description.shapes.circular),
                }
            ]
        ])
    }
}


export const OhosThemeStyleBuilders: Array<StyleBuilder> = [
    Pair.create<string, StyleMaker>("Card", OhosCard),
    Pair.create<string, StyleMaker>("CheckBox", OhosCheckBox),
    Pair.create<string, StyleMaker>("Divider", OhosDivider),
    Pair.create<string, StyleMaker>("RadioButton", OhosRadio),
    Pair.create<string, StyleMaker>("ScrollBar", OhosScrollBar),
    Pair.create<string, StyleMaker>("Slider", OhosSlider),
    Pair.create<string, StyleMaker>("TextField", OhosTextField),
    Pair.create<string, StyleMaker>("ToggleButton", OhosToggleButton),
]


export const OhosThemeLight: Theme = new Theme(
    ohosThemeDescriptionLight(),
    false,
    OhosThemeStyleBuilders
)

export const OhosThemeDark: Theme = new Theme(
    ohosThemeDescriptionDark(),
    true,
    OhosThemeStyleBuilders
)


@memo
export function withOhosLightTheme(
    @memo content: () => void
): void {
    contextLocalScope(InternalNamedStates.THEME, OhosThemeLight, content)
}

@memo
export function withOhosDarkTheme(
    @memo content: () => void
): void {
    contextLocalScope(InternalNamedStates.THEME, OhosThemeDark, content)
}

@memo
export function withOhosTheme(
    isDark: boolean,
    @memo content: () => void
): void {
    contextLocalScope(
        InternalNamedStates.THEME,
        isDark ? OhosThemeDark : OhosThemeLight,
        content
    )
}


export interface OhosThemeColorOverrides {
    // @SuppressWarnings("optional-interface-property")
    primary?: Color
    // @SuppressWarnings("optional-interface-property")
    error?: Color
    // @SuppressWarnings("optional-interface-property")
    disable?: Color
}

export function createOhosTheme(
    isDark: boolean,
    colorsOverride?: OhosThemeColorOverrides,
    extraBuilders?: Array<StyleBuilder>
): Theme {
    const desc = isDark ? ohosThemeDescriptionDark() : ohosThemeDescriptionLight()

    // @SuppressWarnings("implicit-truthiness")
    if (colorsOverride) {
        const orig = desc.colors
        desc.colors = Colors.fromPalette(
            {
                primary: colorsOverride.primary ?? orig.base.primary,
                error: colorsOverride.error ?? orig.base.error,
                disable: colorsOverride.disable ?? orig.base.disable,
            },
            orig.background,
            orig.foreground,
            orig.state,
            orig.special,
            orig.text,
        )
    }

    const builders = [...OhosThemeStyleBuilders]
    if (extraBuilders) {
        builders.push(...extraBuilders)
    }

    return new Theme(desc, isDark, builders)
}

// Note: setSystemTheme(OhosThemeLight) is NOT called here.
// Application entry points (application.ets, demo main.ets) must
// explicitly choose their system theme — this avoids hidden import-time
// side effects and lets each app pick Classic or OHOS independently.
