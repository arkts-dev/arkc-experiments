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
    Alignment,
    AmbientTheme,
    Color,
    Colors,
    Column,
    indents,
    Row,
    ScrollableColumn,
    SizePolicy,
    Spacer,
    Theme,
    Typography,
    withTheme,
    Shapes,
    OrientedFlowStyle,
    UseStyle,
    // showcase widgets
    ThemeOption,
    ThemeSwitcher,
    PaletteSection,
    ShapesSection,
    SectionHeader,
    SvgIcons,
} from "arktsx.ui"
import {
    remember,
    rememberMutableState,
    MutableState,
} from "arkui.incremental.runtime"

import {
    A2UIThemeDark,
    A2UIThemeLight,
    CustomTheme,
    Button as A2UIButton,
    ButtonVariant,
    CheckBox as A2UICheckBox,
    CheckBoxDisplayStyle,
    ChoicePicker,
    ChoicePickerVariant,
    ChoicePickerDisplayStyle,
    Icon,
    Slider as A2UISlider,
    Text as A2UIText,
    TextVariant,
    TextField as A2UITextField,
    Action,
    DynamicValueResolver,
    MockSurface,
} from "arktsx.a2ui"

// ── Entry point ──

@memo
export function TabTheme(): void {
    ThemeView()
}

@memo
export function ThemeView(): void {
    const themeOptions = remember(() => [
        { key: "Light", theme: A2UIThemeLight, iconSvg: SvgIcons.Sun },
        { key: "Dark", theme: A2UIThemeDark, iconSvg: SvgIcons.Moon },
        { key: "Custom", theme: CustomTheme, iconSvg: SvgIcons.Star },
    ] as ThemeOption[])
    const appTheme: MutableState<Theme> = rememberMutableState<Theme>(AmbientTheme())
    const activeKey: MutableState<string> = rememberMutableState<string>("Light")
    Column({
        contentAlignment: Alignment.CenterTop,
        color: appTheme.value.colors.background.primary,
        padding: indents(20),
        corners: Shapes.toBorder(appTheme.value.shapes.large),
    } as OrientedFlowStyle) {
        ThemeSwitcher(appTheme, activeKey, themeOptions)

        withTheme(appTheme.value, () => {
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

// ── Components showcase (A2UI widgets) ──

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

        MockSurface() {
            Column({
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 16,
            }) {
                // Row 1: three buttons + icon
                Row({
                    contentAlignment: Alignment.Center,
                    color: Color.Transparent,
                    heightPolicy: SizePolicy.Wrapped,
                    widthPolicy: SizePolicy.Stretched,
                    contentGap: 12,
                } as OrientedFlowStyle) {
                    A2UIButton({
                        variant: ButtonVariant.Primary,
                        action: { invoke: (_r: DynamicValueResolver) => { } } as Action
                    }) { A2UIText({ text: "Primary" }) }
                    A2UIButton({
                        variant: ButtonVariant.Default,
                        action: { invoke: (_r: DynamicValueResolver) => { } } as Action
                    }) { A2UIText({ text: "Default" }) }
                    A2UIButton({
                        variant: ButtonVariant.Borderless,
                        action: { invoke: (_r: DynamicValueResolver) => { } } as Action
                    }) { A2UIText({ text: "Borderless" }) }
                    Icon({ name: "star" })
                }

                // Row 2: CheckBox (checkbox + radio)
                Row({
                    contentAlignment: Alignment.Center,
                    color: Color.Transparent,
                    heightPolicy: SizePolicy.Wrapped,
                    widthPolicy: SizePolicy.Stretched,
                    contentGap: 14,
                } as OrientedFlowStyle) {
                    A2UICheckBox({
                        value: true,
                        label: "Checkbox",
                        displayStyle: CheckBoxDisplayStyle.Checkbox
                    })
                    A2UICheckBox({
                        value: false,
                        label: "Radio",
                        displayStyle: CheckBoxDisplayStyle.RadioButton
                    })
                }

                // Row 3: Slider + ChoicePicker chips
                Row({
                    contentAlignment: Alignment.Center,
                    color: Color.Transparent,
                    heightPolicy: SizePolicy.Wrapped,
                    widthPolicy: SizePolicy.Stretched,
                    contentGap: 14,
                } as OrientedFlowStyle) {
                    Column({
                        color: Color.Transparent, heightPolicy: SizePolicy.Wrapped, width: 180,
                    }) {
                        A2UISlider({ value: 35, min: 0, max: 100, label: "Slider" })
                    }
                    ChoicePicker({
                        variant: ChoicePickerVariant.MutuallyExclusive,
                        displayStyle: ChoicePickerDisplayStyle.Chips,
                        options: [
                            { label: "Chip 1", value: "first" },
                            { label: "Chip 2", value: "second" },
                            { label: "Chip 3", value: "third" },
                        ],
                    })
                }

                // Row 4: ChoicePicker checkbox
                ChoicePicker({
                    variant: ChoicePickerVariant.MutuallyExclusive,
                    displayStyle: ChoicePickerDisplayStyle.Checkbox,
                    options: [
                        { label: "Option A", value: "a" },
                        { label: "Option B", value: "b" },
                        { label: "Option C", value: "c" },
                    ],
                })

                // Row 5: TextField
                A2UITextField({})
            }
        }
    }
}

// ── Typography showcase (A2UI Text variants) ──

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

        MockSurface() {
            Row({
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentGap: 16,
                color: Color.Transparent,
            } as OrientedFlowStyle) {
                A2UIText({ text: "H1 heading", variant: TextVariant.H1 })
                A2UIText({ text: "H2 heading", variant: TextVariant.H2 })
                A2UIText({ text: "H3 heading", variant: TextVariant.H3 })
            }
            Row({
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentGap: 16,
                color: Color.Transparent,
            } as OrientedFlowStyle) {
                A2UIText({ text: "H4 heading", variant: TextVariant.H4 })
                A2UIText({ text: "H5 heading", variant: TextVariant.H5 })
                A2UIText({ text: "Caption text", variant: TextVariant.Caption })
            }
            Row({
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentGap: 16,
                color: Color.Transparent,
            } as OrientedFlowStyle) {
                A2UIText({ text: "Body text default", variant: TextVariant.Body })
            }
        }
    }
}
