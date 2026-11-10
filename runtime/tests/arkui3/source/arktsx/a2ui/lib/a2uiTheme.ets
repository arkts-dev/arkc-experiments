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

import {
    FontStyle,
    FontWeight,
    FontWidth,
    FontSlant,
    Pair
} from "arktsx.graphics"
import {
    roundedCorners,
    Color,
    roundedCornersPct,
    shadow,
    FontFamily,
    stroke,
    RadialGradient,
    Alignment,
    HorizontalAlignment,
    indents,
    SizePolicy,
    size,
    OrientedFlowStyle,
    ScrollableFlowStyle,
    Orientation,
    Colors,
    Palette,
    Typography,
    ThemeSpacing,
    Theme,
    Styles,
    Shapes,
    ThemeDescription,
    ThemeStyles,
    ArkCheckBox,
    ArkRadio,
    ArkTextField,
    StyleMaker,
    StyleBuilder,
    Style,
    ButtonStyle,
    ButtonViewType,
    ButtonCornersType,
    DividerStyle,
    textOptions,
    TextStyle,
    TextOverflow,
    VisualFilters,
    withTextOptions,
    filters
} from "arktsx.ui"

export const A2UIThemeColorsLight: Colors = Colors.fromPalette(
    {
        primary: Color.create(0x0A59F7),
        error: Color.create(0xE84826),
        disable: Color.create(0x919293)
    },
    {
        primary: Color.create(0xF1F3F5),
        secondary: Color.create(0xFFFFFF),
        surface: Color.create(0xFFFFFF)
    },
    {
        button: Color.create(0xFFFFFF),
        level1: Color.create(0xE6000000), //90%
        level2: Color.create(0x99000000), //60%
        level3: Color.create(0x66000000), //40%
        level4: Color.create(0x33000000), //20%
        select: Color.create(0x0A59F7),
    },
    {
        hover: Color.create(0xE50A59F7), //90%
        press: Color.create(0xCC0A59F7), //80%
    },
    {
        rating: Color.create(0xF7CE00),
        success: Color.create(0x64BB5C),
        info: Color.create(0x4FB4E3),
        warning: Color.create(0xED6F21)
    },
    {
        h1: Color.create(0x000000),
        h2: Color.create(0x000000),
        h3: Color.create(0x000000),
        h4: Color.create(0x404040),
        h5: Color.create(0x848484),
        caption: Color.SlateGray,
        body: Color.create(0x000000)
    }
)

export const A2UIThemeColorsDark: Colors = Colors.fromPalette(
    {
        primary: Color.create(0x317AF7),
        error: Color.create(0xD94838),
        disable: Color.create(0x1AFFFFFF) //10%
    },
    {
        primary: Color.create(0x000000),
        secondary: Color.create(0x000000),
        surface: Color.create(0x191A1C)
    },
    {
        button: Color.create(0xFFFFFF),
        level1: Color.create(0xDBFFFFFF), //86%
        level2: Color.create(0x99FFFFFF), //60%
        level3: Color.create(0x66FFFFFF), //40%
        level4: Color.create(0x33FFFFFF), //20% 
        select: Color.create(0x5291FF),
    },
    {
        hover: Color.create(0xE6317AF7), //90%
        press: Color.create(0xCC317AF7), //80%
    },
    {
        rating: Color.create(0xF7CE00),
        success: Color.create(0x5BA854),
        info: Color.create(0x5291FF),
        warning: Color.create(0xF7CE00)
    },
    {
        h1: Color.create(0xFFFFFF),
        h2: Color.create(0xFFFFFF),
        h3: Color.create(0xFFFFFF),
        h4: Color.create(0xC5C5C5),
        h5: Color.create(0x848484),
        caption: Color.SlateGray,
        body: Color.create(0xFFFFFF)
    }
)

const DEFAULT_FONT_SIZE = 10

/** Build the A2UI typography scales with the given default font family. */
export function createA2UITypography(defaultFontFamily: FontFamily = FontFamily.Default): Typography {
    return new Typography(
    defaultFontFamily,
    textOptions(
        DEFAULT_FONT_SIZE * 1.75,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h1
    textOptions(
        DEFAULT_FONT_SIZE * 1.5,
        FontStyle.make(
            FontWeight.BOLD,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h2
    textOptions(
        DEFAULT_FONT_SIZE * 1.25,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h3
    textOptions(
        DEFAULT_FONT_SIZE * 1.25,
        FontStyle.NORMAL
    ), // h4
    textOptions(
        DEFAULT_FONT_SIZE * 1.125,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h5
    textOptions(
        DEFAULT_FONT_SIZE,
        FontStyle.NORMAL
    ), // h6
    textOptions(DEFAULT_FONT_SIZE), // subtitle1
    textOptions(DEFAULT_FONT_SIZE * 0.875), // subtitle2
    textOptions(DEFAULT_FONT_SIZE), // body1
    textOptions(DEFAULT_FONT_SIZE * 0.875), // body2
    textOptions(DEFAULT_FONT_SIZE * 1.8), // button
    textOptions(
        DEFAULT_FONT_SIZE * 0.8,
        FontStyle.ITALIC
    ), // caption
    textOptions(/** ???? */), // overline
    )
}

export const A2UIThemeTypography: Typography = createA2UITypography()

/**
 * Card typography — a purpose-built, larger scale for card surfaces (spark
 * cards, extended cards). Cards read better at a body size of 16 than at the
 * app-wide default of 10, and a hero message can fill a 3-cell grid span. The
 * button factor is deliberately smaller than the base scale (18px text → 36px
 * touch target) so action rows don't balloon alongside the larger text.
 */
export function createA2UICardTypography(defaultFontFamily: FontFamily = FontFamily.Default): Typography {
    const base = 16
    return new Typography(
        defaultFontFamily,
        textOptions(base * 1.75, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT)), // h1 = 28 hero / 3-cell span
        textOptions(base * 1.5, FontStyle.make(FontWeight.BOLD, FontWidth.NORMAL, FontSlant.UPRIGHT)),     // h2 = 24
        textOptions(base * 1.25, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT)),  // h3 = 20 message
        textOptions(base * 1.25, FontStyle.NORMAL),                                                        // h4 = 20
        textOptions(base * 1.125, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT)), // h5 = 18
        textOptions(base, FontStyle.NORMAL),                                                               // h6 = 16
        textOptions(base),                                                                                 // subtitle1 = 16
        textOptions(base * 0.875),                                                                         // subtitle2 = 14
        textOptions(base),                                                                                 // body1 = 16 label
        textOptions(base * 0.875),                                                                         // body2 = 14
        textOptions(base * 1.125),                                                                         // button = 18
        textOptions(base * 0.875, FontStyle.ITALIC),                                                       // caption = 14 badge
        textOptions(),                                                                                     // overline
    )
}

export const A2UICardTypography: Typography = createA2UICardTypography()

export const A2UIThemeStylesBuilders: Array<StyleBuilder> = new Array<StyleBuilder>(
    Pair.create<string, StyleMaker>("Container", A2UIContainer),
    Pair.create<string, StyleMaker>("Flow", A2UIFlowContainer),
    Pair.create<string, StyleMaker>("Scrollable", A2UIScrollableContainer),
    Pair.create<string, StyleMaker>("Button", A2UIButton),
    Pair.create<string, StyleMaker>("Divider", A2UIDivider),
    Pair.create<string, StyleMaker>("ComboBox", A2UIComboBox),
    Pair.create<string, StyleMaker>("Image", A2UIImage),
    Pair.create<string, StyleMaker>("SVGImage", A2UISVGImageStyle),
    Pair.create<string, StyleMaker>("Icon", A2UIIcon),
    Pair.create<string, StyleMaker>("CheckBox", A2UICheckBox),
    Pair.create<string, StyleMaker>("RadioButton", ArkRadio),
    Pair.create<string, StyleMaker>("ToggleButton", A2UIToggleButton),
    Pair.create<string, StyleMaker>("TextField", A2UITextField),
    Pair.create<string, StyleMaker>("Text", A2UIText),
    Pair.create<string, StyleMaker>("Card", A2UICard),
    Pair.create<string, StyleMaker>("AudioPlayer", A2UIAudioPlayer),
    Pair.create<string, StyleMaker>("ChoicePicker", A2UIChoicePicker),
    Pair.create<string, StyleMaker>("DateTimeInput", A2UIDateTimeInput),
    Pair.create<string, StyleMaker>("Modal", A2UIModal),
    Pair.create<string, StyleMaker>("Stocks", A2UIStocks),
    Pair.create<string, StyleMaker>("Graph", A2UIStocks),
    Pair.create<string, StyleMaker>("Slider", A2UISlider),
    Pair.create<string, StyleMaker>("Tabs", A2UITabs),
    Pair.create<string, StyleMaker>("Video", A2UIVideo),
    Pair.create<string, StyleMaker>("Weather", A2UIWeather),
    Pair.create<string, StyleMaker>("Calendar", ThemeStyles.Calendar),
    Pair.create<string, StyleMaker>("SmallCalendar", ThemeStyles.SmallCalendar),
    Pair.create<string, StyleMaker>("ImageMap", A2UIImageMap)
)

export const A2UIThemeLight: Theme = new Theme(
    new ThemeDescription(
        A2UIThemeColorsLight,
        A2UIThemeTypography,
    ),
    false,
    A2UIThemeStylesBuilders
)

export const A2UIThemeDark: Theme = new Theme(
    new ThemeDescription(
        A2UIThemeColorsDark,
        A2UIThemeTypography,
    ),
    true,
    A2UIThemeStylesBuilders
)

/** Build a new light A2UI theme with the given typography. Unlike calling
 *  withTypography() on the shared A2UIThemeLight, this leaves every other
 *  consumer of A2UIThemeLight in the process untouched. */
export function createA2UIThemeLight(typography: Typography): Theme {
    return new Theme(
        new ThemeDescription(
            A2UIThemeColorsLight,
            typography,
        ),
        false,
        A2UIThemeStylesBuilders
    )
}

/** Build a new dark A2UI theme with the given typography (see createA2UIThemeLight). */
export function createA2UIThemeDark(typography: Typography): Theme {
    return new Theme(
        new ThemeDescription(
            A2UIThemeColorsDark,
            typography,
        ),
        true,
        A2UIThemeStylesBuilders
    )
}

/**
 * Rebuild `colors` with the on-surface *content* roles remapped to `onColor`,
 * leaving every hue/semantic role untouched (base, container, inverse, state,
 * special, and foreground.button/select). `onColor` is the "on-<container>"
 * colour a card variant pairs with its fill — on-secondary-container,
 * on-tertiary-container, or inverse-on-surface. Text and the foreground ladder
 * are the only groups a surface variant legitimately re-tints; `button`/`select`
 * are on-primary/selection colours and must not follow the surface.
 */
function withSurfaceContentColors(colors: Colors, onColor: Color | undefined, surface?: Color): Colors {
    // A variant recolours BOTH halves of the surface contract: the ink moves to
    // the variant's "on-" colour, and the backgrounds move onto the variant's
    // fill. Remapping only the ink left every child that paints its own surface
    // — choice-picker chips, cards, containers — on the *ambient* background, so
    // a light inverse card came out with dark chips and dark ink on them.
    const background: Palette.Background = surface === undefined ? colors.background : {
        primary: surface,
        secondary: surface,
        surface: surface,
    } as Palette.Background
    // A surface variant (filled/elevated/outlined/translucent) recolours only the
    // fill and keeps on-surface ink, so it passes no `onColor`: only the
    // background roles move onto the variant's fill, and every content role stays
    // ambient. The branches below that move the accent and ink onto `onColor`
    // apply only when the variant also re-tints its content (tonal/inverse/
    // accented).
    if (onColor === undefined) {
        return Colors.fromPalette(
            colors.base,
            background,
            colors.foreground,
            colors.state,
            colors.special,
            colors.text,
            colors.container,
            colors.inverse,
            colors.fixed,
            colors.dim,
            colors.accent,
            colors.scrim,
        )
    }
    // The accent family moves too, and it is the half that is easy to forget: a
    // filled button and a `var(--primary)` illustration both paint `base.primary`,
    // so on a variant card they were painted in the *ambient* accent — the very
    // colour a tonal or accented card is made of. The button disappeared into the
    // card it was sitting on. On a variant surface the accent becomes the
    // surface's own "on-" colour and the ink that sits on it becomes the surface:
    // the pair inverts, so it reads against the card rather than blending in.
    const base: Palette.Base = surface === undefined ? colors.base : {
        primary: onColor,
        error: colors.base.error,
        disable: colors.base.disable,
    } as Palette.Base
    return Colors.fromPalette(
        base,
        background,
        {
            button: surface ?? colors.foreground.button,
            level1: onColor,
            level2: onColor.withAlpha(0x99), //60%
            level3: onColor.withAlpha(0x66), //40%
            level4: onColor.withAlpha(0x33), //20%
            select: colors.foreground.select,
        },
        colors.state,
        colors.special,
        {
            h1: onColor,
            h2: onColor,
            h3: onColor,
            h4: onColor,
            h5: onColor,
            caption: onColor.withAlpha(0x99),
            body: onColor,
        },
        colors.container,
        colors.inverse,
    )
}

/** Build a card-scoped theme from an arbitrary colour set: same colours/shape
 *  builders as the caller's ambient theme, only the typography is swapped for
 *  the larger card scale. Cards wrap their content in this so inner Text uses
 *  card-sized type while still inheriting the surface palette (JSON themes,
 *  billboard, dark mode) instead of falling back to the default A2UI colours.
 *
 *  When `onColor` is given (a card variant's "on-" colour), the on-surface
 *  content roles are remapped to it so text/foreground on a tonal, inverse or
 *  accented fill stay legible — `foreground` on a Container does not cascade to
 *  Text, so the recolor has to be baked into the scoped theme's [Colors].
 *
 *  `surface`, when given, is the variant's fill, and moves the background roles
 *  onto it so children that paint their own surface sit on the card rather than
 *  on the ambient background. Every variant has a fill now (an outlined card's
 *  is the base surface, not a hole), so a card always passes one. */
export function createA2UICardTheme(
    colors: Colors | undefined,
    isDark: boolean,
    onColor?: Color,
    surface?: Color
): Theme {
    const base = colors ?? (isDark ? A2UIThemeColorsDark : A2UIThemeColorsLight)
    const effective = withSurfaceContentColors(base, onColor, surface)
    return new Theme(
        new ThemeDescription(effective, A2UICardTypography),
        isDark,
        A2UIThemeStylesBuilders
    )
}

export function A2UIContainer(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,//description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        corners: Shapes.toBorder(description.shapes.rectangle),
    }
}

export function A2UIFlowContainer(description: ThemeDescription, isDark: boolean): Style {
    const columnStyle: OrientedFlowStyle = {
        backgroundColor: Color.Transparent,//description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        corners: Shapes.toBorder(description.shapes.rectangle),
        clippable: true,
        contentGap: description.spacing.xs
    }
    const rowStyle: OrientedFlowStyle = {
        backgroundColor: Color.Transparent,//description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        corners: Shapes.toBorder(description.shapes.rectangle),
        clippable: true,
        contentGap: description.spacing.md
    }
    const debugStyle: OrientedFlowStyle = {
        backgroundColor: description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        corners: Shapes.toBorder(description.shapes.rectangle),
        clippable: true,
        contentGap: description.spacing.xs,
        stroke: stroke(description.strokes.sm, Color.SteelBlue)
    }
    return {
        innerStyles: new Map<string, Style>()
            .set("Column", columnStyle)
            .set("Row", rowStyle)
            .set("Debug", debugStyle)
    }
}

export function A2UIScrollableContainer(description: ThemeDescription, isDark: boolean): Style {
    const columnStyle: ScrollableFlowStyle = {
        backgroundColor: Color.Transparent,//description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        padding: description.padding.containerPadding,
        contentGap: description.spacing.lg,
        clippable: true
    }
    const rowStyle: ScrollableFlowStyle = {
        backgroundColor: Color.Transparent,//description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        padding: description.padding.containerPadding,
        contentGap: description.spacing.lg,
        clippable: true
    }
    const debugStyle: ScrollableFlowStyle = {
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.level2,
        padding: description.padding.containerPadding,
        contentGap: description.spacing.lg,
        clippable: true,
        stroke: stroke(description.strokes.sm, Color.Orange)
    }
    return {
        innerStyles: new Map<string, Style>()
            .set("Column", columnStyle)
            .set("Row", rowStyle)
            .set("Debug", debugStyle)
    }
}

export function A2UIIcon(description: ThemeDescription, isDark: boolean): Style {
    return {
        width: 24,
        height: 24,
        foreground: description.colors.foreground.level2,
        backgroundColor: Color.Transparent,
    }
}

export function A2UICheckBox(description: ThemeDescription, isDark: boolean): Style {
    return {
        size: size(20),
        padding: description.padding.xs,
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.button,
        corners: Shapes.toBorder(description.shapes.circular),
        stroke: stroke(description.strokes.sm, description.colors.base.primary),
        innerStyles: new Map<string, Style>()
            .set("Hovered", {
                backgroundColor: description.colors.state.hover,
                stroke: stroke(description.strokes.sm, description.colors.state.hover),
            })
            .set("Disabled", {
                stroke: stroke(description.strokes.sm, description.colors.background.surface),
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

export function A2UIToggleButton(description: ThemeDescription, isDark: boolean): Style {
    return {
        color: description.colors.foreground.level4,
        width: 36,
        height: 18,
        padding: indents(2, 1.5, 2, 1.5),
        foreground: description.colors.foreground.button,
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

export function A2UIButton(description: ThemeDescription, isDark: boolean): Style {
    // Button text size from theme typography (CSS-like: button { font-size: ... })
    const btt = description.typography.button
    const btnFs: number = btt.fontSize > 0 ? btt.fontSize : 20
    const btnSz: number = btnFs * 2

    const primaryButtonStyle: ButtonStyle = {
        minWidth: btnSz,
        minHeight: btnSz,
        buttonView: ButtonViewType.Filled,
        foreground: description.colors.foreground.button,
    }
    const borderlessButtonStyle: ButtonStyle = {
        minWidth: btnSz,
        minHeight: btnSz,
        color: Color.Transparent
    }
    const defaultButtonStyle: ButtonStyle = {
        minWidth: btnSz,
        minHeight: btnSz,
        buttonView: ButtonViewType.Empty,
        buttonCorners: ButtonCornersType.Full,
        foreground: description.colors.base.primary,
    }
    // A tonal button is a filled one wearing the other accent family: same view,
    // but container and ink are stated rather than left to the theme's `Filled`
    // entry, which knows only the primary. The style the caller passes is applied
    // after the theme's, so naming `color` here is what makes it stick.
    const tonalButtonStyle: ButtonStyle = {
        minWidth: btnSz,
        minHeight: btnSz,
        buttonView: ButtonViewType.Filled,
        color: description.colors.container.secondary,
        foreground: description.colors.container.onSecondary,
    }
    // Outlined states its own stroke for the same reason: the framework's
    // Outlined branch falls back to the primary for the border colour, which is a
    // full accent line where Material asks for a hairline in the outline role.
    const outlinedButtonStyle: ButtonStyle = {
        minWidth: btnSz,
        minHeight: btnSz,
        buttonView: ButtonViewType.Outlined,
        stroke: stroke(description.strokes.sm, description.colors.accent.outline),
        foreground: description.colors.base.primary,
    }
    const textStyle: TextStyle = {
        fontSize: btnFs,
        fontStyle: btt.fontStyle,
        fontFamily: btt.fontFamily,
    }

    return {
        focusable: true,
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.button,
        stroke: undefined,
        innerStyles: new Map<string, Style>()
            .set("primary", primaryButtonStyle)
            .set("borderless", borderlessButtonStyle)
            .set("default", defaultButtonStyle)
            .set("tonal", tonalButtonStyle)
            .set("outlined", outlinedButtonStyle)
            .set("Rectangle", {
                widthPolicy: SizePolicy.Wrapped,
                padding: description.padding.buttonPadding
            })
            .set("Equal", {
                // Empty
            })
            .set("Small", {
                width: 24,
                height: 24,
            })
            .set("Large", {
                width: 52,
                height: 52,
            })
            .set("Filled", {
                color: description.colors.base.primary,
                shadow: description.shadows.none,
                corners: Shapes.toBorder(description.shapes.large),
            })
            .set("Rounded", {
                corners: Shapes.toBorder(description.shapes.large),
            })
            .set("FilledHovered", {
                color: description.colors.state.hover,
            })
            .set("FilledPressed", {
                color: description.colors.state.press,
                filters: filters().brightness(0.85),
            })
            .set("FilledDisabled", {
                backgroundColor: description.colors.background.surface,
                shadow: description.shadows.none,
                filters: filters().brightness(1.1).saturate(0.5),
            })
            .set("Outlined", {
                corners: Shapes.toBorder(description.shapes.large),
                stroke: stroke(description.strokes.xs, description.colors.base.primary),
                foreground: description.colors.base.primary,
            })
            .set("OutlinedHovered", {
                stroke: stroke(description.strokes.xs, description.colors.state.hover),
            })
            .set("OutlinedPressed", {
                stroke: stroke(description.strokes.xs, description.colors.state.press),
                filters: filters().brightness(0.85),
            })
            .set("OutlinedDisabled", {
                stroke: stroke(description.strokes.xs, description.colors.background.surface),
                shadow: description.shadows.none,
            })
            // The framework gives an Empty button a fill even though "empty"
            // means no container, so the fill has to be chosen deliberately. It
            // used to be `foreground.level4` -- a neutral at 20% alpha, which is
            // a grey disc whatever the palette says. The secondary container is
            // the reference's answer for a subtle filled control: the same hue
            // family as the surface, one tone away, so it carries a theme's
            // colour instead of ignoring it.
            .set("Empty", {
                color: description.colors.container.secondary,
                corners: Shapes.toBorder(description.shapes.large),
                foreground: description.colors.container.onSecondary,
            })
            .set("Text", textStyle)
            .set("TextHovered", {
                color: description.colors.state.hover,
            })
            .set("TextPressed", {
                color: description.colors.state.press,
            })
            .set("TextDisabledFilled", {
                filters: filters().opacity(0.5),
            })
            .set("TextDisabledEmpty", {
                color: description.colors.background.surface,
            })
            .set("EmptyHovered", {
                color: description.colors.state.hover.withAlpha(0),
            })
            .set("EmptyPressed", {
                color: description.colors.base.primary,
                filters: filters().brightness(0.85),
            })
            .set("EmptyDisabled", {
                shadow: description.shadows.none,
            })
    }
}

export function A2UIDivider(description: ThemeDescription, isDark: boolean): Style {
    const a2uiDividerStyle: DividerStyle = {
        color: description.colors.foreground.level4,
        hoverable: false,
        focusable: false,
        lineWidth: 1
    }
    return a2uiDividerStyle
}

export function A2UIImage(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,//description.colors.background.surface,
        alignment: Alignment.Center,
        innerStyles: new Map<string, Style>()
            .set("icon", {
                width: 24,
                height: 24
            })
            .set("avatar", {
                width: 40,
                height: 40,
                corners: roundedCorners(15)
            })
            .set("smallFeature", {
                width: 120,
                heightPolicy: SizePolicy.Wrapped,
                minHeight: 120,
                corners: Shapes.toBorder(description.shapes.large),
            })
            .set("mediumFeature", {
                minWidth: 320,
                maxWidth: 440,
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                corners: Shapes.toBorder(description.shapes.large),
            })
            .set("largeFeature", {
                // No minWidth: an absolute minimum wider than the box it is given (440 on
                // a 376-wide phone, inside a 344-wide content area) cannot be satisfied,
                // so the image overflowed its container and took the layout with it.
                // Stretched already fills whatever width is available, up to maxWidth.
                maxWidth: 600,
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                corners: Shapes.toBorder(description.shapes.large),
            })
            .set("header", {
                widthPolicy: SizePolicy.Stretched,
                height: 200,
                alignment: Alignment.CenterTop,
                corners: Shapes.toBorder(description.shapes.large),
                // todo: scaling mode set to cover/crop
            })
    }
}

export function A2UISVGImageStyle(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,
        alignment: Alignment.Center,
        innerStyles: new Map<string, Style>()
            .set("icon", {
                width: 24,
                heightPolicy: SizePolicy.Wrapped,
            })
            .set("smallFeature", {
                minWidth: 120,
                heightPolicy: SizePolicy.Wrapped,
            })
            .set("mediumFeature", {
                minWidth: 320,
                maxWidth: 440,
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
            })
            .set("largeFeature", {
                // No minWidth: an absolute minimum wider than the box it is given (440 on
                // a 376-wide phone, inside a 344-wide content area) cannot be satisfied,
                // so the image overflowed its container and took the layout with it.
                // Stretched already fills whatever width is available, up to maxWidth.
                maxWidth: 600,
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
            })
            .set("header", {
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
            })
    }
}

export function A2UITextField(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.primary,
        foreground: description.colors.foreground.level2,
        stroke: stroke(description.strokes.sm, description.colors.base.primary),
        padding: description.padding.textFieldPadding,
        corners: Shapes.toBorder(description.shapes.small),
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.Center,
        innerStyles: new Map<string, Style>()
            .set("Error", {
                stroke: stroke(description.strokes.sm, description.colors.base.error),
            })
            .set("FocusedSelection", {
                backgroundColor: Color.RoyalBlue,
                foreground: Color.White
            })
            .set("NotFocusedSelection", {
                backgroundColor: Color.Gray,
                foreground: Color.White
            })
            .set("Cursor", {
                backgroundColor: description.colors.base.primary,
                width: 2,
                heightPolicy: SizePolicy.Fixed
            })
            .set("Placeholder", {
                backgroundColor: Color.Gray,
            })
    }
}

export function A2UIText(description: ThemeDescription, isDark: boolean): Style {
    const h1TextStyle: TextStyle = withTextOptions(
        description.typography.h1,
        { color: description.colors.text.h1 }
    )
    const h2TextStyle: TextStyle = withTextOptions(
        description.typography.h2,
        { color: description.colors.text.h2 }
    )
    const h3TextStyle: TextStyle = withTextOptions(
        description.typography.h3,
        { color: description.colors.text.h3 }
    )
    const h4TextStyle: TextStyle = withTextOptions(
        description.typography.h4,
        { color: description.colors.text.h4 }
    )
    const h5TextStyle: TextStyle = withTextOptions(
        description.typography.h5,
        { color: description.colors.text.h5 }
    )
    const captionTextStyle: TextStyle = withTextOptions(
        description.typography.caption,
        { color: description.colors.text.caption }
    )
    const bodyTextStyle: TextStyle = withTextOptions(
        description.typography.body1,
        { color: description.colors.text.body }
    )

    const style: TextStyle = {
        fontFamily: description.typography.subtitle1.fontFamily,
        alignment: Alignment.Center,
        sizePolicy: SizePolicy.Wrapped,
        color: description.colors.text.body,
        innerStyles: new Map<string, Style>()
            .set("Selection", {
                backgroundColor: Color.DeepSkyBlue,
            })
            .set("h1", h1TextStyle)
            .set("h2", h2TextStyle)
            .set("h3", h3TextStyle)
            .set("h4", h4TextStyle)
            .set("h5", h5TextStyle)
            .set("caption", captionTextStyle)
            .set("body", bodyTextStyle)
    }
    return style
}

export function A2UICard(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.surface,
        foreground: description.colors.foreground.level2,
        padding: description.padding.containerPadding,
        corners: Shapes.toBorder(description.shapes.veryLarge),
        shadow: description.shadows.none
    }
}

export function A2UIAudioPlayer(description: ThemeDescription, isDark: boolean): Style {
    return {
        foreground: description.colors.foreground.level2,
        backgroundColor: description.colors.background.primary,
    }
}

/**
 * Create chip style with pill shape and proper colors.
 * White background for unselected, #333 for selected.
 * No borders, button-like padding and font size.
 */
export function A2UIChoicePicker(description: ThemeDescription, isDark: boolean): Style {
    const textStyle: TextStyle = {
        color: description.colors.foreground.level2,
        fontSize: description.typography.body1.fontSize,
        oneline: true,
        textOverflow: TextOverflow.WrappingOverflow
    }
    const checkedTextStyle: TextStyle = {
        color: description.colors.foreground.button,
        fontSize: description.typography.body1.fontSize,
        oneline: true,
        textOverflow: TextOverflow.WrappingOverflow
    }
    return {
        foreground: description.colors.foreground.level2,
        backgroundColor: description.colors.background.surface,
        stroke: stroke(description.strokes.xs, description.colors.foreground.level2),
        corners: roundedCorners(16),
        padding: indents(14, 8),
        innerStyles: new Map<string, Style>()
            .set("Checked", {
                backgroundColor: description.colors.base.primary,
                stroke: stroke(description.strokes.none)
            })
            .set("Text", textStyle)
            .set("TextChecked", checkedTextStyle)
    }
}

export function A2UIComboBox(description: ThemeDescription, isDark: boolean): Style {
    return {
        corners: Shapes.toBorder(description.shapes.medium),
        stroke: stroke(description.strokes.xs, description.colors.foreground.level2),
        backgroundColor: description.colors.background.primary,
        padding: indents(10, 8, 10, 8),
        innerStyles: new Map<string, Style>([
            [
                "Underline",
                {
                    backgroundColor: description.colors.foreground.level2,
                    alignment: Alignment.CenterBottom,
                }
            ],
            [
                "Icon",
                {
                    width: 9,
                    height: 9,
                    foreground: description.colors.foreground.level2,
                    alignment: Alignment.EndCenter,
                    backgroundColor: Color.Transparent
                }
            ],
        ])
    }
}

export function A2UIDateTimeInput(description: ThemeDescription, isDark: boolean): Style {
    return {
        foreground: description.colors.foreground.level2,
        backgroundColor: description.colors.background.primary,
    }
}

export function A2UIModal(description: ThemeDescription, isDark: boolean): Style {
    return {
        foreground: description.colors.foreground.level2,
        backgroundColor: description.colors.background.surface,
        padding: description.padding.xl,
        corners: Shapes.toBorder(description.shapes.veryLarge),
        shadow: description.shadows.xl.withClip(true)
    }
}

export function A2UISlider(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: Color.Transparent,
        corners: Shapes.toBorder(description.shapes.circular),
        innerStyles: new Map<string, Style>()
            .set("Horizontal", { height: 46 })
            .set("Vertical", { width: 46 })
            .set("Track", {
                backgroundColor: description.colors.foreground.level2.withAlpha(30),
                corners: Shapes.toBorder(description.shapes.circular),
            })
            .set("HorizontalTrack", { height: 6 })
            .set("VerticalTrack", { width: 6 })
            .set("Handle", {
                backgroundColor: Color.Transparent,
                corners: Shapes.toBorder(description.shapes.circular)
            })
            .set("HandleColor", {
                backgroundColor: Color.Transparent,
            })
            .set("VerticalMarker", {
                size: size(26),
                backgroundColor: description.colors.base.primary,
                corners: Shapes.toBorder(description.shapes.circular),
                shadow: description.shadows.sm,
            })
            .set("HorizontalMarker", {
                size: size(26),
                backgroundColor: description.colors.base.primary,
                corners: Shapes.toBorder(description.shapes.circular),
                shadow: description.shadows.sm,
            })
            .set("Progress", {
                backgroundColor: Color.Transparent,
                corners: Shapes.toBorder(description.shapes.circular)
            })
    }
}

export function A2UITabs(description: ThemeDescription, isDark: boolean): Style {
    const headerStyle: Style = {
        backgroundColor: description.colors.background.primary,
        stroke: stroke(description.strokes.xs, description.colors.foreground.level1),
        minWidth: 32,
        minHeight: 32,
        corners: Shapes.toBorder(description.shapes.large),
        padding: description.padding.buttonPadding,
    }
    return {
        foreground: description.colors.foreground.level2,
        backgroundColor: description.colors.background.primary,
        corners: Shapes.toBorder(description.shapes.rectangle),
        innerStyles: new Map<string, Style>()
            .set("Header", headerStyle)
    }
}

export function A2UIStocks(description: ThemeDescription, isDark: boolean): Style {
    const summaryRow: OrientedFlowStyle = {
        color: Color.Transparent,
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.StartTop,
        contentGap: description.spacing.lg,
        padding: description.padding.lg
    }
    const title: TextStyle = withTextOptions(
        description.typography.h2,
        { color: description.colors.state.hover }
    )
    // A chart legend is part of the chart, so its label is styled here rather
    // than read out of the app-wide `Text` family — see `GraphWidget` in
    // `arktsx.ui`, which resolves `Graph/LegendLabel`.
    const legendLabel: TextStyle = withTextOptions(
        description.typography.caption,
        { color: description.colors.foreground.level2 }
    )
    const descriptionRow: OrientedFlowStyle = {
        heightPolicy: SizePolicy.Wrapped,
        color: Color.Transparent,
        padding: indents(12, 0, 12, 0),
    }
    const columnStyle: OrientedFlowStyle = {
        corners: Shapes.toBorder(description.shapes.large),
        contentGap: description.spacing.xxl,
        backgroundColor: description.colors.background.primary,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(0, 20, 0, 0),
        hoverable: false,
        innerStyles: new Map<string, Style>()
            .set("Title", title)
            .set("Description", descriptionRow)
            .set("View", {
                padding: indents(52, 0, 0, 32),
            })
            .set("Legend", {
                width: 14,
                height: 6,
                corners: Shapes.toBorder(description.shapes.circular),
                hoverable: false,
            })
            .set("LegendLabel", legendLabel)
            .set("Separate", {
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
                corners: Shapes.toBorder(description.shapes.medium),
                hoverable: false,
                clippable: true,
                stroke: stroke(description.strokes.xs, description.colors.foreground.level2.withAlpha(10)),
            })
            .set("SummaryRow", summaryRow)
            .set("Compact", {
                padding: description.padding.lg
            })
    }

    return columnStyle
}

export function A2UIVideo(description: ThemeDescription, isDark: boolean): Style {
    return {
        foreground: description.colors.foreground.level2,
        backgroundColor: description.colors.background.primary,
    }
}

function getConditionGradient(condition: string): RadialGradient {
    switch (condition) {
        case "partly_cloudy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(90, 160, 240), Color.rgb(60, 120, 200)]
        })
        case "cloudy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(120, 140, 165), Color.rgb(85, 100, 125)]
        })
        case "rainy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(70, 80, 100), Color.rgb(45, 55, 75)]
        })
        case "stormy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(45, 45, 65), Color.rgb(30, 30, 50)]
        })
        case "snowy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(170, 190, 215), Color.rgb(140, 160, 190)]
        })
        case "foggy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(160, 170, 180), Color.rgb(130, 140, 155)]
        })
        case "windy": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(80, 145, 210), Color.rgb(55, 110, 175)]
        })
        case "clear_night": return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.rgb(20, 25, 55), Color.rgb(10, 12, 35)]
        })
        case "sunny":
        default: return RadialGradient.makeFromOptions({
            xPct: 50, yPct: 50, rPct: 50,
            colorStops: [0, 1],
            colors: [
                Color.create(0x3677E6),
                Color.create(0x052BAE)
            ]
        })
    }
}

export function A2UIWeather(description: ThemeDescription, isDark: boolean): Style {
    const locationTextStyle: TextStyle = withTextOptions(
        textOptions(
            17,
            FontStyle.make(
                FontWeight.NORMAL,
                FontWidth.NORMAL,
                FontSlant.UPRIGHT
            )
        ),
        { color: description.colors.foreground.button }
    )
    const temperatureTextStyle: TextStyle = withTextOptions(
        textOptions(
            40,
            FontStyle.make(
                FontWeight.BOLD,
                FontWidth.NORMAL,
                FontSlant.UPRIGHT
            )
        ),
        { color: description.colors.foreground.button }
    )
    const infoTextStyle: TextStyle = withTextOptions(
        textOptions(
            14,
            FontStyle.make(
                FontWeight.NORMAL,
                FontWidth.NORMAL,
                FontSlant.UPRIGHT
            )
        ),
        { color: description.colors.foreground.button }
    )
    const timeTitleTextStyle: TextStyle = withTextOptions(
        textOptions(
            13,
            FontStyle.make(
                FontWeight.NORMAL,
                FontWidth.NORMAL,
                FontSlant.UPRIGHT
            )
        ),
        { color: description.colors.foreground.button }
    )
    const timeTemperatureTextStyle: TextStyle = withTextOptions(
        textOptions(
            14,
            FontStyle.make(
                FontWeight.BOLD,
                FontWidth.NORMAL,
                FontSlant.UPRIGHT
            )
        ),
        { color: description.colors.foreground.button }
    )
    const style: Style = {
        backgroundColor: description.colors.background.primary,
        padding: indents(15, 15, 15, 20),
        corners: Shapes.toBorder(description.shapes.large),
        gradient: getConditionGradient('default'),
        innerStyles: new Map<string, Style>()
            .set("Location", locationTextStyle)
            .set("Temperature", temperatureTextStyle)
            .set("Info", infoTextStyle)
            .set("TimeTitle", timeTitleTextStyle)
            .set("TimeTemperature", timeTemperatureTextStyle)
            .set("sunny", {
                gradient: getConditionGradient("sunny"),
                stroke: stroke(description.strokes.xs, Color.create(0x3677E6))
            } as Style)
            .set("partly_cloudy", { gradient: getConditionGradient("partly_cloudy") } as Style)
            .set("cloudy", { gradient: getConditionGradient("cloudy") } as Style)
            .set("rainy", { gradient: getConditionGradient("rainy") } as Style)
            .set("stormy", { gradient: getConditionGradient("stormy") } as Style)
            .set("snowy", { gradient: getConditionGradient("snowy") } as Style)
            .set("foggy", { gradient: getConditionGradient("foggy") } as Style)
            .set("windy", { gradient: getConditionGradient("windy") } as Style)
            .set("clear_night", { gradient: getConditionGradient("clear_night") } as Style)
            .set("loading", { gradient: getConditionGradient("cloudy") } as Style)
    }
    return style
}

export function A2UIImageMap(description: ThemeDescription, isDark: boolean): Style {
    const areaStyle: Style = {
        color: Color.rgba(0x5D, 0x5D, 0x5D, 80),
        corners: roundedCorners(8),
        filters: VisualFilters.parse({ blur: 8 }).glass(),
    }
    return {
        color: Color.Transparent,
        innerStyles: new Map<string, Style>()
            .set("Area", areaStyle)
    }
}

// "Lavender Garden" — a warm custom theme distinct from Light and Dark
export const CrazyColors: Colors = Colors.fromPalette(
    {
        primary: Color.create(0x6C3FA0),
        error: Color.create(0xD94A4A),
        disable: Color.create(0xB0B0B0)
    },
    {
        primary: Color.create(0xE8E0F0),
        secondary: Color.create(0xF5F0FA),
        surface: Color.create(0xFFFFFF)
    },
    {
        button: Color.create(0xFFFFFF),
        level1: Color.create(0x1A1A2E),
        level2: Color.create(0x4A4060),
        level3: Color.create(0x807090),
        level4: Color.create(0xB0A8C0),
        select: Color.create(0x6C3FA0)
    },
    {
        hover: Color.create(0xE66C3FA0),
        press: Color.create(0xCC6C3FA0)
    },
    {
        rating: Color.create(0xF5A623),
        success: Color.create(0x4CAF50),
        info: Color.create(0x5C9CEE),
        warning: Color.create(0xE8843A)
    },
    {
        h1: Color.create(0x1A1A2E),
        h2: Color.create(0x1A1A2E),
        h3: Color.create(0x1A1A2E),
        h4: Color.create(0x4A4060),
        h5: Color.create(0x807090),
        caption: Color.create(0x807090),
        body: Color.create(0x1A1A2E)
    }
)

export const CustomTypography: Typography = new Typography(
    FontFamily.Default,
    textOptions(
        DEFAULT_FONT_SIZE * 1.75,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h1
    textOptions(
        DEFAULT_FONT_SIZE * 1.5,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h2
    textOptions(
        DEFAULT_FONT_SIZE * 1.25,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h3
    textOptions(
        DEFAULT_FONT_SIZE * 1.25,
        FontStyle.make(
            FontWeight.NORMAL,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h4
    textOptions(
        DEFAULT_FONT_SIZE * 1.125,
        FontStyle.make(
            FontWeight.MEDIUM,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h5
    textOptions(
        DEFAULT_FONT_SIZE * 1.1,
        FontStyle.make(
            FontWeight.NORMAL,
            FontWidth.NORMAL,
            FontSlant.UPRIGHT
        )
    ), // h6
    textOptions(DEFAULT_FONT_SIZE), // subtitle1
    textOptions(DEFAULT_FONT_SIZE * 0.875), // subtitle2
    textOptions(DEFAULT_FONT_SIZE), // body1
    textOptions(DEFAULT_FONT_SIZE * 0.875), // body2
    textOptions(DEFAULT_FONT_SIZE * 1.8), // button
    textOptions(
        DEFAULT_FONT_SIZE * 0.8,
        FontStyle.make(
            FontWeight.NORMAL,
            FontWidth.NORMAL,
            FontSlant.ITALIC
        )
    ), // caption
    textOptions(/** ???? */), // overline
)

export const CustomTheme: Theme = new Theme(
    new ThemeDescription(
        CrazyColors,
        CustomTypography,
    ),
    false,
    A2UIThemeStylesBuilders
)

