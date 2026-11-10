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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    Repeat,
} from "arkui.incremental.runtime"
import {
    Point,
    FontStyle,
} from "arktsx.graphics"
import { Color } from "../graphics"
import { shadowBlur } from "../graphics/shadow"
import { stroke } from "../graphics/stroke"
import { Alignment } from "../layout/alignment"
import { SizePolicy } from "../layout/policy"
import { indents } from "../layout/indents"
import { Container } from "../layout/box"
import { Row, Column, OrientedFlowStyle } from "../layout/flow"
import { ScrollableRow } from "../layout/scrollable"
import { Spacer } from "../components/spacer"
import { OnClick } from "../components/component"
import {
    Text,
    TextOptions,
    withMemoTextOptions,
    TextAlignment,
} from "../components/text"
import { ImageByPathSVG, ImageStyle } from "../components/image"
import { Button } from "../components/button"
import { Colors } from "./colors"
import { Shapes, Shape } from "./shapes"
import { Typography } from "./typography"
import { Theme, AmbientTheme } from "./theme"

// Hoisted constants — palette property names grouped by category.
// These mirror the Palette.* interfaces in colors.ets.
const BASE_NAMES: string[] = ["primary", "error", "disable"]
const BG_NAMES: string[] = ["primary", "secondary", "surface"]
const FG_NAMES: string[] = ["button", "level1 (90%)", "level2 (60%)", "level3 (40%)", "level4 (20%)", "select"]
const STATE_NAMES: string[] = ["hover", "press"]
const SPECIAL_NAMES: string[] = ["rating", "success", "info", "warning"]
const TEXT_NAMES: string[] = ["h1", "h2", "h3", "h4", "h5", "caption", "body"]

const CARD_SHADOW_OFFSET = Point.create(0f, 1f)

// ── Theme option (for ThemeSwitcher) ──

/**
 * Describes a single theme choice in the theme switcher.
 * Each option maps a display key to a Theme and an SVG icon.
 */
export interface ThemeOption {
    key: string
    theme: Theme
    iconSvg: string
}

// ── Theme switcher ──

@memo
export function ThemeSwitcher(
    appTheme: MutableState<Theme>,
    activeKey: MutableState<string>,
    options: ThemeOption[]
): void {
    Row({
        sticky: true,
        contentAlignment: Alignment.Center,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(0, 0, 16, 0),
        color: AmbientTheme().colors.background.surface,
        stroke: stroke(1, AmbientTheme().colors.foreground.level4),
        corners: Shapes.toBorder(AmbientTheme().shapes.veryLarge),
    }, () => {
        Column({
            heightPolicy: SizePolicy.Wrapped,
            color: Color.Transparent,
            contentGap: 12
        }) {
            Text(`${activeKey.value}`)
            Row({
                height: 52,
                hoverable: false,
                focusable: false,
                color: Color.Transparent,
                contentAlignment: Alignment.Center,
                padding: indents(6, 2, 6, 2),
                contentGap: 12,
            }) {
                Repeat(options.length, (index: int) => {
                    const opt = options[index]
                    ChooseThemeButton(appTheme, activeKey, opt)
                })
            }
        }
    })
}

@memo
function ChooseThemeButton(
    appTheme: MutableState<Theme>,
    activeKey: MutableState<string>,
    option: ThemeOption,
): void {
    Button({
        width: 40,
        height: 40,
        corners: Shapes.toBorder(AmbientTheme().shapes.large),
        sizePolicy: SizePolicy.Fixed,
        color: activeKey.value == option.key
            ? AmbientTheme().colors.base.primary
            : Color.Transparent,
    }, () => {
        ImageByPathSVG(
            option.iconSvg,
            {
                width: 18, height: 18,
                overlay: true,
                foreground: activeKey.value == option.key
                    ? AmbientTheme().colors.foreground.button
                    : AmbientTheme().colors.foreground.level2
            } as ImageStyle
        )
        OnClick(() => {
            appTheme.value = option.theme
            activeKey.value = option.key
        })
    })
}

// ── Section header ──

@memo
export function SectionHeader(title: string, colors: Colors): void {
    Row({
        color: Color.Transparent,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        contentGap: 14,
    }) {
        Container({
            width: 40,
            height: 3,
            color: colors.base.primary,
            corners: Shapes.toBorder(AmbientTheme().shapes.circular),
        })
        Text(title, {
            fontSize: 22,
            fontStyle: FontStyle.BOLD,
            color: colors.foreground.level2,
        })
        Container({
            widthPolicy: SizePolicy.Stretched,
            height: 1,
            color: colors.foreground.level2.withAlpha(40),
        })
    }
}

// ── Color card ──

@memo
function ColorCard(
    color: Color,
    name: string,
    textStyle: TextOptions,
    widthPx: float = 100,
    heightPx: float = 64,
): void {
    Container({
        width: widthPx,
        height: heightPx,
        hoverable: false,
        focusable: false,
        corners: Shapes.toBorder(AmbientTheme().shapes.medium),
        shadow: shadowBlur(CARD_SHADOW_OFFSET, 2,
            Color.Black.withAlpha(AmbientTheme().isDark ? 100 : 40)),
        color: color,
        stroke: stroke(1, AmbientTheme().colors.foreground.level2.withAlpha(50)),
        padding: indents(10, 8),
    }) {
        Column({
            color: Color.Transparent,
            heightPolicy: SizePolicy.Stretched,
            widthPolicy: SizePolicy.Stretched,
            contentAlignment: Alignment.StartBottom,
        }) {
            const fg = color.contrastColor()
            Text(name, withMemoTextOptions(textStyle, {
                alignment: Alignment.StartCenter,
                color: fg,
            }))
            Text(`#${color.toString()}`, withMemoTextOptions(textStyle, {
                alignment: Alignment.StartCenter,
                color: fg.withAlpha(180),
            }))
        }
    }
}

// ── Palette section ──

@memo
function PaletteGroup(
    groupName: string,
    entryNames: string[],
    entryColors: Color[],
    colors: Colors,
    typography: Typography,
): void {
    Column({
        contentAlignment: Alignment.CenterTop,
        color: Color.Transparent,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        contentGap: 8,
    }) {
        Row({
            color: Color.Transparent,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 12,
        }) {
            Container({
                width: 4,
                height: 18,
                color: colors.base.primary,
                corners: Shapes.toBorder(AmbientTheme().shapes.circular),
            })
            Text(groupName, {
                fontSize: 14,
                fontStyle: FontStyle.BOLD,
                color: colors.foreground.level2,
            })
        }

        ScrollableRow({
            color: Color.Transparent,
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 10,
        }) {
            Repeat(entryNames.length, (idx: int) => {
                ColorCard(entryColors[idx], entryNames[idx], typography.caption)
            })
        }
    }
}

@memo
export function PaletteSection(colors: Colors, typography: Typography): void {
    Column({
        contentAlignment: Alignment.CenterTop,
        color: Color.Transparent,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
    }) {
        SectionHeader("Modern Palette", colors)

        PaletteGroup("base", BASE_NAMES,
            [colors.base.primary, colors.base.error, colors.base.disable],
            colors, typography)

        PaletteGroup("background", BG_NAMES,
            [colors.background.primary, colors.background.secondary, colors.background.surface],
            colors, typography)

        PaletteGroup("foreground", FG_NAMES,
            [colors.foreground.button, colors.foreground.level1, colors.foreground.level2,
             colors.foreground.level3, colors.foreground.level4, colors.foreground.select],
            colors, typography)

        PaletteGroup("state", STATE_NAMES,
            [colors.state.hover, colors.state.press],
            colors, typography)

        PaletteGroup("special", SPECIAL_NAMES,
            [colors.special.rating, colors.special.success, colors.special.info, colors.special.warning],
            colors, typography)

        PaletteGroup("text", TEXT_NAMES,
            [colors.text.h1, colors.text.h2, colors.text.h3, colors.text.h4,
             colors.text.h5, colors.text.caption, colors.text.body],
            colors, typography)
    }
}

// ── Shapes section ──

@memo
export function ShapesSection(shapes: Shapes): void {
    Column({
        contentAlignment: Alignment.CenterTop,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        contentGap: 12,
        color: Color.Transparent,
    } as OrientedFlowStyle) {
        SectionHeader("Shapes", AmbientTheme().colors)
        Spacer(0, 8)

        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 12,
            color: Color.Transparent,
        } as OrientedFlowStyle) {
            ShapesCard(`VeryLarge\n(${shapes.veryLarge.value()} dp)`, shapes.veryLarge)
            ShapesCard(`Large\n(${shapes.large.value()} dp)`, shapes.large)
            ShapesCard(`Medium\n(${shapes.medium.value()} dp)`, shapes.medium)
            ShapesCard(`Small\n(${shapes.small.value()} dp)`, shapes.small)
        }
        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 12,
            color: Color.Transparent,
        } as OrientedFlowStyle) {
            ShapesCard(`VerySmall\n(${shapes.verySmall.value()} dp)`, shapes.verySmall)
            ShapesCard(`Circular\n(circular)`, shapes.circular)
            ShapesCard(`Rectangle\n(rectangular)`, shapes.rectangle)
        }
    }
}

@memo
function ShapesCard(text: string, shape: Shape): void {
    Container({
        height: 90,
        width: 170,
        color: AmbientTheme().colors.background.surface,
        corners: Shapes.toBorder(shape),
        stroke: stroke(3, AmbientTheme().colors.base.primary),
        padding: indents(12),
        alignment: Alignment.Center,
    }) {
        Text(text, {
            fontSize: 13,
            color: AmbientTheme().colors.foreground.level2,
            textAlign: TextAlignment.Center
        })
    }
}
