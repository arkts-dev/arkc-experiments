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

import { FontStyle, Point } from "arktsx.graphics"
import { roundedCorners } from "../graphics/corners"
import { Color, LinearGradient } from "../graphics"
import { Colors } from "./colors"
import { shadow, shadowBlur } from "../graphics/shadow"
import { stroke } from "../graphics/stroke"
import { Alignment } from "../layout/alignment"
import { indents } from "../layout/indents"
import { size } from "../layout/size"
import { SizePolicy, Orientation } from "../layout/policy"
import { Shapes } from "./shapes"
import {
    ThemeSpacing
} from "./borders"
import { Styles } from "./styles"
import { Theme, StyleMaker, StyleBuilder, ThemeDescription } from "./theme"
import {
    Pair
} from "arktsx.graphics"
import { Typography } from "./typography"
import { FlowStyle } from "../layout/flow"
import { ButtonStyle, TextStyle, Style } from "../components"

export const ArkThemeColorsLight: Colors = Colors.fromPalette(
    { primary: Color.create(0x0A59F7), error: Color.create(0xE84826), disable: Color.create(0x919293) },
    { primary: Color.create(0xFFFFFF), secondary: Color.create(0xF1F3F5), surface: Color.create(0xC7C7CC) },
    { button: Color.create(0xFFFFFF), level1: Color.create(0xFFFFFF), level2: Color.create(0x000000),
      level3: Color.create(0xFFFFFF), level4: Color.create(0xFFFFFF), select: Color.create(0x0A59F7) },
    { hover: Color.create(0xE50A59F7), press: Color.create(0xCC0A59F7) },
    { rating: Color.create(0xF7CE00), success: Color.create(0x64BB5C), info: Color.create(0x4FB4E3), warning: Color.create(0xED6F21) },
    { h1: Color.create(0xE6000000), h2: Color.create(0xE6000000), h3: Color.create(0xE6000000),
      h4: Color.create(0x99000000), h5: Color.create(0x66000000), caption: Color.create(0x66000000), body: Color.create(0xE6000000) }
)

export const ArkThemeColorsDark: Colors = Colors.fromPalette(
    { primary: Color.create(0x317AF7), error: Color.create(0xD94838), disable: Color.create(0x919293) },
    { primary: Color.create(0x000000), secondary: Color.create(0x000000), surface: Color.create(0x606162) },
    { button: Color.create(0xFFFFFF), level1: Color.create(0xFFFFFF), level2: Color.create(0xFFFFFF),
      level3: Color.create(0xFFFFFF), level4: Color.create(0x262626), select: Color.create(0x317AF7) },
    { hover: Color.create(0xE5317AF7), press: Color.create(0xCC317AF7) },
    { rating: Color.create(0xF7CE00), success: Color.create(0x5BA854), info: Color.create(0x4FB4E3), warning: Color.create(0xDB6B42) },
    { h1: Color.create(0xDBFFFFFF), h2: Color.create(0xDBFFFFFF), h3: Color.create(0xDBFFFFFF),
      h4: Color.create(0x99FFFFFF), h5: Color.create(0x66FFFFFF), caption: Color.create(0x66FFFFFF), body: Color.create(0xDBFFFFFF) }
)

export const ArkThemeLight: Theme = new Theme(
    new ThemeDescription(ArkThemeColorsLight),
    false,
    [
        Pair.create<string, StyleMaker>("Button", ArkButton),
        Pair.create<string, StyleMaker>("CheckBox", ArkCheckBox),
        Pair.create<string, StyleMaker>("RadioButton", ArkRadio),
        Pair.create<string, StyleMaker>("TextField", ArkTextField),
    ]
)

export const ArkThemeDark: Theme = new Theme(
    new ThemeDescription(ArkThemeColorsDark),
    true,
    [
        Pair.create<string, StyleMaker>("Button", ArkButton),
        Pair.create<string, StyleMaker>("CheckBox", ArkCheckBox),
        Pair.create<string, StyleMaker>("RadioButton", ArkRadio),
        Pair.create<string, StyleMaker>("TextField", ArkTextField),
    ]
)

export function ArkButton(description: ThemeDescription, isDark: boolean): Style {
    const textStyle: TextStyle = {
        fontSize: 20,
        fontStyle: FontStyle.NORMAL,
    }
    return {
        focusable: true,
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.level1,
        stroke: undefined,
        innerStyles: new Map<string, Style>()
        .set("Rectangle", {
                    widthPolicy: SizePolicy.Wrapped,
                    padding: indents(30, 0, 30, 0),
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
                    corners: Shapes.toBorder(description.shapes.circular),
                })
        .set("Rounded", {
                    corners: Shapes.toBorder(description.shapes.large),
                })
        .set("FilledHovered", {
                    color: description.colors.state.hover,
                })
        .set("FilledPressed", {
                    color: description.colors.state.press,
                })
        .set("FilledDisabled", {
                    backgroundColor: description.colors.background.surface,
                    shadow: description.shadows.none,
                })
        .set("Outlined", {
                    corners: Shapes.toBorder(description.shapes.circular),
                    stroke: stroke(1, description.colors.base.primary),
                    foreground: description.colors.base.primary,
                })
        .set("OutlinedHovered", {
                    stroke: stroke(1, description.colors.state.hover),
                })
        .set("OutlinedPressed", {
                    stroke: stroke(1, description.colors.state.press),
                })
        .set("OutlinedDisabled", {
                    stroke: stroke(1, description.colors.background.surface),
                    shadow: description.shadows.none,
                })
        .set("Empty", {
                    corners: Shapes.toBorder(description.shapes.circular),
                    foreground: description.colors.base.primary,
                })
        .set("EmptyHovered", {
                    color: description.colors.state.hover.withAlpha(0),
                })
        .set("EmptyPressed", {
                    color: description.colors.base.primary,
                })
        .set("EmptyDisabled", {
                    shadow: description.shadows.none,
                })
        .set("Text", textStyle)
        .set("TextHovered", {
                    color: description.colors.state.hover,
                })
        .set("TextPressed", {
                    color: description.colors.state.press,
                })
        .set("TextDisabledFilled", {
                    color: description.colors.background.primary,
                })
        .set("TextDisabledEmpty", {
                    color: description.colors.background.surface,
                })
    }
}

export function ArkCheckBox(description: ThemeDescription, isDark: boolean): Style {
    return {
        size: size(20),
        padding: description.padding.xs,
        backgroundColor: Color.Transparent,
        foreground: description.colors.foreground.button,
        corners: Shapes.toBorder(description.shapes.circular),
        stroke: stroke(2, description.colors.base.primary),
        innerStyles: new Map<string, Style>()
        .set("Hovered", {
                    backgroundColor: description.colors.state.hover,
                    stroke: stroke(2, description.colors.state.hover),
                })
        .set("Disabled", {
                    stroke: stroke(2, description.colors.background.surface),
                })
        .set("DisabledChecked", {
                    backgroundColor: description.colors.base.disable,
                })
        .set("DisabledUnchecked", {
                    backgroundColor: Color.Transparent,
                })
        .set("Checked", {
                    backgroundColor: description.colors.base.primary,
                    stroke: stroke(2, description.colors.base.primary),
                })
    }
}

export function ArkRadio(description: ThemeDescription, isDark: boolean): Style {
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
                    backgroundColor: description.colors.background.surface,
                })
        .set("Checked", {
                    shadow: description.shadows.lg.withClip(true),
                })
        .set("Marker", {
                    backgroundColor: description.colors.foreground.button,
                })
        .set("MarkerOff", {
                    padding: description.padding.xs
                })
        .set("MarkerOn", {
                    padding: description.padding.md
                })
    }
}

export function ArkTextField(description: ThemeDescription, isDark: boolean): Style {
    return {
        backgroundColor: description.colors.background.primary,
        foreground: description.colors.foreground.level1,
        stroke: stroke(2, description.colors.base.primary),
        padding: indents(14, 5),
        corners: Shapes.toBorder(description.shapes.small),
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.Center,
        innerStyles: new Map<string, Style>()
        .set("Error", {
                    stroke: stroke(2, description.colors.base.error),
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