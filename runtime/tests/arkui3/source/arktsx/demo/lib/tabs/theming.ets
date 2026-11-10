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
import { Title } from "../utils/headers"
import {
    Alignment,
    AmbientTheme,
    Button,
    CheckBox,
    CircularProgress,
    Color,
    Colors,
    Column,
    indents,
    ProgressBar,
    rememberSliderState,
    rememberTextFieldState,
    Row,
    ScrollableColumn,
    SizePolicy,
    Slider,
    Spacer,
    Stepper,
    Text,
    TextField,
    TextOptions,
    Theme,
    ToggleButton,
    Typography,
    withTheme,
    Shapes,
    ImageByPathSVG,
    ImageStyle,
    withMemoTextOptions,
    OrientedFlowStyle,
    ClassicThemeLight,
    ClassicThemeDark,
    OhosThemeLight,
    OhosThemeDark,
    // showcase widgets
    ThemeOption,
    ThemeSwitcher,
    PaletteSection,
    ShapesSection,
    SectionHeader,
    SvgIcons,
    IconByPathSVG,
    tr
} from "arktsx.ui"
import {
    Easing,
    remember,
    rememberMutableState,
    MutableState,
} from "arkui.incremental.runtime"

// ── Entry point ──

@memo
export function TabTheme(): void {
    ThemeView()
}

@memo
export function ThemeView(): void {
    const themeOptions = remember(() => [
        { key: "OH Light", theme: OhosThemeLight, iconSvg: SvgIcons.Sun },
        { key: "OH Dark", theme: OhosThemeDark, iconSvg: SvgIcons.Moon },
        { key: "Classic Light", theme: ClassicThemeLight, iconSvg: SvgIcons.Sun },
        { key: "Classic Dark", theme: ClassicThemeDark, iconSvg: SvgIcons.Moon },
    ] as ThemeOption[])
    const appTheme: MutableState<Theme> = rememberMutableState<Theme>(OhosThemeLight)
    const activeKey: MutableState<string> = rememberMutableState<string>("OH Light")
    Column({
        contentAlignment: Alignment.CenterTop,
        color: appTheme.value.colors.background.primary,
        padding: indents(20),
        corners: Shapes.toBorder(appTheme.value.shapes.large),
    } as OrientedFlowStyle) {
        withTheme(appTheme.value, () => {
            Title("theming", appTheme.value.colors.foreground.level2)
            ThemeSwitcher(appTheme, activeKey, themeOptions)
            ScrollableColumn({
                contentAlignment: Alignment.CenterTop,
                color: Color.Transparent,
                heightPolicy: SizePolicy.Stretched,
                contentGap: 40,
            }) {
                PaletteSection(appTheme.value.colors, appTheme.value.typography)

                Spacer(0, 20)
                ComponentsSection()

                Spacer(0, 20)
                TypographySection(appTheme.value.typography, appTheme.value.colors)

                Spacer(0, 20)
                ShapesSection(appTheme.value.shapes)
            }
        })
    }
}

// ── Components showcase ──

@memo
function ComponentsSection(): void {
    Column({
        contentAlignment: Alignment.CenterTop,
        color: Color.Transparent,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
    }) {
        SectionHeader("Components", AmbientTheme().colors)
        Spacer(0, 16)

        const toggled = rememberMutableState(false)
        const sliderState = rememberSliderState(45.0)
        const textState = rememberTextFieldState("hello text")

        // Row 1: Button, CheckBox, ToggleButton, SvgIcons
        Row({
            contentAlignment: Alignment.Center,
            color: Color.Transparent,
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 18,
        } as OrientedFlowStyle) {
            Button({}) { Text("Button") }
            const checked = rememberMutableState(false)
            CheckBox(checked.value, {
                onClick: () => {
                    checked.value = !checked.value
                },
                text: tr("sunOrMoon")
            }) {
                IconByPathSVG(16, checked.value ? SvgIcons.Sun : SvgIcons.Moon, { foreground: Color.Gold })
            }
            ToggleButton(toggled.value, {
                duration: 100,
                easing: Easing.EaseInOut,
                onClick: () => { toggled.value = !toggled.value },
            })
        }

        Spacer(0, 14)

        // Row 2: Slider, ProgressBar, CircularProgress
        Row({
            contentAlignment: Alignment.Center,
            color: Color.Transparent,
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 16,
        } as OrientedFlowStyle) {
            Column({
                color: Color.Transparent, heightPolicy: SizePolicy.Wrapped, width: 140,
            }) {
                Slider(sliderState)
            }
            ProgressBar(65, { width: 90 })
            CircularProgress(65, { indicatorSize: 36, strokeWidth: 4 })
        }

        Spacer(0, 14)

        // Row 3: TextField
        TextField(textState, { widthSpec: "280" })
    }
}

// ── Typography showcase ──

@memo
function TypographySection(typography: Typography, colors: Colors): void {
    Column({
        contentAlignment: Alignment.StartTop,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        contentGap: 12,
        color: Color.Transparent,
    } as OrientedFlowStyle) {
        SectionHeader("Typography", colors)
        Spacer(0, 8)
        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 24,
            color: Color.Transparent,
        } as OrientedFlowStyle) {
            TypographyCard("h1", typography.h1, colors.text.h1)
            TypographyCard("h2", typography.h2, colors.text.h2)
            TypographyCard("h3", typography.h3, colors.text.h3)
        }
        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 24,
            color: Color.Transparent,
        } as OrientedFlowStyle) {
            TypographyCard("h4", typography.h4, colors.text.h4)
            TypographyCard("h5", typography.h5, colors.text.h5)
            TypographyCard("h6", typography.h6, colors.text.h5)
        }
        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 24,
            color: Color.Transparent,
        } as OrientedFlowStyle) {
            TypographyCard("subtitle1", typography.subtitle1, colors.text.body)
            TypographyCard("subtitle2", typography.subtitle2, colors.text.body)
            TypographyCard("body1", typography.body1, colors.text.body)
        }
        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            contentGap: 24,
            color: Color.Transparent,
        } as OrientedFlowStyle) {
            TypographyCard("body2", typography.body2, colors.text.body)
            TypographyCard("button", typography.button, colors.text.body)
            TypographyCard("caption", typography.caption, colors.text.caption)
            TypographyCard("overline", typography.overline, colors.text.caption)
        }
    }
}

@memo
function TypographyCard(type: string, textOptions: TextOptions, textColor: Color): void {
    Text(type, withMemoTextOptions(textOptions, {
        alignment: Alignment.StartCenter,
        color: textColor
    }))
}
