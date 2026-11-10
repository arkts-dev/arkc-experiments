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

import { Cursor, FontStyle, Point } from "arktsx.graphics"
// import { CollapsibleStyle } from "../animation/components"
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
import { Typography } from "./typography"
import { FlowStyle } from "../layout/flow"
import { ButtonStyle, TextStyle, Style } from "../components"
// import { AlphabetIndexerStyle } from "../components/AlphabetIndexer"
import { StyleMaker, StyleBuilder, ThemeDescription } from "./theme"
import {
    Pair
} from "arktsx.graphics"

export const ThemeStylesBuildersBase: Array<StyleBuilder> = [
    Pair.create<string, StyleMaker>("Root", ThemeStyles.Root),
    Pair.create<string, StyleMaker>("Container", ThemeStyles.Container),
    Pair.create<string, StyleMaker>("Badge", ThemeStyles.Badge),
    Pair.create<string, StyleMaker>("Button", ThemeStyles.Button),
    Pair.create<string, StyleMaker>("Divider", ThemeStyles.Divider),
    Pair.create<string, StyleMaker>("ToggleButton", ThemeStyles.ToggleButton),
    Pair.create<string, StyleMaker>("CheckBox", ThemeStyles.CheckBox),
    Pair.create<string, StyleMaker>("RadioButton", ThemeStyles.RadioButton),
    Pair.create<string, StyleMaker>("Icon", ThemeStyles.IconView),
    Pair.create<string, StyleMaker>("Image", ThemeStyles.ImageView),
    Pair.create<string, StyleMaker>("Text", ThemeStyles.TextCore),
    Pair.create<string, StyleMaker>("ProgressBar", ThemeStyles.ProgressBar),
    Pair.create<string, StyleMaker>("CapsuleProgressBar", ThemeStyles.CapsuleProgressBar),
    Pair.create<string, StyleMaker>("CircularProgressBar", ThemeStyles.CircularProgressBar),
    Pair.create<string, StyleMaker>("CircularProgressScale", ThemeStyles.CircularProgressScale),
    Pair.create<string, StyleMaker>("TextField", ThemeStyles.TextField),
    Pair.create<string, StyleMaker>("SelectionMenu", ThemeStyles.SelectionMenu),
    Pair.create<string, StyleMaker>("Slider", ThemeStyles.Slider),
    Pair.create<string, StyleMaker>("SplitView", ThemeStyles.SplitView),
    Pair.create<string, StyleMaker>("Keyboard", ThemeStyles.Keyboard),
    Pair.create<string, StyleMaker>("Tooltip", ThemeStyles.Tooltip),
    Pair.create<string, StyleMaker>("Stepper", ThemeStyles.StepperStyle),
    Pair.create<string, StyleMaker>("Calendar", ThemeStyles.Calendar),
    Pair.create<string, StyleMaker>("SmallCalendar", ThemeStyles.SmallCalendar),
    Pair.create<string, StyleMaker>("Clock", ThemeStyles.Clock),
    Pair.create<string, StyleMaker>("DatePicker", ThemeStyles.DatePicker),
    Pair.create<string, StyleMaker>("Swiper", ThemeStyles.SwiperStyle),
    Pair.create<string, StyleMaker>("ContextMenu", ThemeStyles.ContextMenu),
    Pair.create<string, StyleMaker>("SideBar", ThemeStyles.SideBar),
    Pair.create<string, StyleMaker>("Dropdown", ThemeStyles.Dropdown),
    Pair.create<string, StyleMaker>("ComboBox", ThemeStyles.ComboBox),
    Pair.create<string, StyleMaker>("ScrollBar", ThemeStyles.ScrollBar),
    Pair.create<string, StyleMaker>("RefreshLoader", ThemeStyles.RefreshLoader),
]

/*
A lazily-evaluated collection of component [Style] objects.

Used by [Theme.styleOf] to cache resolved styles by component name.
Styles are built on first access via the registered [StyleMaker] and
cached for subsequent lookups.

See also: [Theme], [StyleMaker], [Style]
*/
export class Styles {
    private lazyStyles: Map<string, Style>

    constructor() {
        this.lazyStyles = new Map<string, Style>()
    }

    remove(key: string): boolean {
        return this.lazyStyles.delete(key)
    }

    clear(): void {
        this.lazyStyles.clear()
    }

    has(key: string): boolean {
        return this.lazyStyles.has(key)
    }

    get(key: string): Style {
        return this.lazyStyles.get(key) ?? {} as Style
    }

    add(key: string, style: Style): Styles {
        if (this.lazyStyles.has(key)) {
            throw new Error(`Style for key [${key}] is already exist. Use [set] instead.`)
        }
        this.lazyStyles.set(key, style)
        return this
    }

    set(key: string, style: Style): Styles {
        this.lazyStyles.set(key, style)
        return this
    }

    static innerStylesList(style: Style): string[] {
        if (style.innerStyles === undefined) {
            throw Error(`Style does not contain any inner styles.`)
        }
        //return [...style.innerStyles!.keys()]
        return []
    }

    static innerStyleOf(style: Style, key: string): Style {
        if (style.innerStyles === undefined) {
            throw Error(`Style does not contain any inner styles.`)
        }
        if (style.innerStyles !== undefined && !style.innerStyles!.has(key)) {
            throw Error(`Style does not contain inner style: ${key}. \n \
            You can get inner style names via [Styles.innerStylesList]\.`)
        }
        return style.innerStyles!.get(key)!
    }

    static substyle(style: Style | undefined, key: string): Style | undefined {
        return style?.innerStyles?.get(key)
    }
}

/**
 * Set of standard themed styles for different components. They are initialized from theme colors and put
 * to AmbientTheme styles map so that they can be used later in the code without having to explicitly
 * set colors, indents, sizes, shapes etc.
 */
export namespace ThemeStyles {
    export function Root(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: description.colors.background.primary,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            corners: Shapes.toBorder(description.shapes.rectangle),
        }
    }

    export function Container(description: ThemeDescription, isDark: boolean): Style {
        return {
            foreground: description.colors.foreground.level1,
            corners: Shapes.toBorder(description.shapes.rectangle),
        }
    }

    export function ToggleButton(description: ThemeDescription, isDark: boolean): Style {
        return {
            color: description.colors.foreground.level4,
            width: 44,
            height: 26,
            padding: indents(2, 1.5, 2, 1.5),
            foreground: description.colors.foreground.button,
            corners: Shapes.toBorder(description.shapes.circular),
            innerStyles: new Map<string, Style>([
                [
                    "HoveredChecked", {
                        color: description.colors.state.hover,
                    }
                ],
                [
                    "HoveredUnchecked", {
                        color: description.colors.foreground.level3,
                    }
                ],
                [
                    "Checked", {
                        color: description.colors.base.primary,
                        padding: indents(2, 1.5, 2, 1.5),
                    }
                ],
                [
                    "Marker", {
                        color: Color.White,
                        shadow: description.shadows.md,
                        corners: Shapes.toBorder(description.shapes.circular),
                    }
                ],
            ])
        }
    }

    // /**
    //  * @param colors - colors from a theme
    //  * @param shapes - shapes from a theme
    //  * @returns base style for the Badge component
    //  * @internal
    //  */
    export function Badge(description: ThemeDescription, isDark: boolean): Style {
        return {
            alignment: Alignment.EndTop,
            backgroundColor: description.colors.base.error,
            corners: Shapes.toBorder(description.shapes.circular),
            foreground: Color.White,
            padding: indents(3, 1, 3, 0),
            sizePolicy: SizePolicy.Wrapped,
        }
    }

    export function Button(description: ThemeDescription, isDark: boolean): Style {
        const textStyle: TextStyle = {
            fontSize: 20,
            fontStyle: FontStyle.NORMAL,
            fontFamily: description.typography.button.fontFamily,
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
                        padding: indents(30, 0, 30, 0),
                    }
                ],
                [
                    "Equal",
                    {
                        // Empty
                    }
                ],
                [
                    "Small",
                    {
                        width: 42,
                        height: 42,
                    }
                ],
                [
                    "primary",
                    {
                        backgroundColor: description.colors.base.primary,
                        color: description.colors.foreground.button,
                        shadow: description.shadows.lg,
                        corners: Shapes.toBorder(description.shapes.circular),
                    }
                ],
                [
                    "primaryHovered",
                    {
                        backgroundColor: description.colors.state.hover,
                    }
                ],
                [
                    "Large",
                    {
                        width: 50,
                        height: 50,
                    }
                ],
                [
                    "Filled",
                    {
                        color: description.colors.base.primary,
                        shadow: description.shadows.lg,
                        corners: Shapes.toBorder(description.shapes.circular),
                    }
                ],
                [
                    "Rounded",
                    {
                        corners: Shapes.toBorder(description.shapes.large),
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
                        shadow: description.shadows.none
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
                        shadow: description.shadows.none
                    }
                ],
                [
                    "Empty",
                    {
                        corners: Shapes.toBorder(description.shapes.circular),
                        foreground: description.colors.base.primary,
                        // Text-only at rest: the Button component's Empty branch
                        // falls back to base.primary when this has no color, which
                        // would paint a solid fill behind the label (and, since the
                        // label is also base.primary, render it invisible).
                        color: Color.Transparent,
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
                        shadow: description.shadows.none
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

    export function Divider(description: ThemeDescription, isDark: boolean): Style {
        return {
            color: description.colors.state.hover,
            hoverable: false,
            focusable: false,
        }
    }

    export function CheckBox(description: ThemeDescription, isDark: boolean): Style {
        return {
            size: size(22),
            padding: description.padding.xs,
            backgroundColor: Color.Transparent,
            foreground: description.colors.foreground.button,
            corners: Shapes.toBorder(description.shapes.verySmall),
            stroke: stroke(description.strokes.sm, description.colors.base.primary),
            innerStyles: new Map<string, Style>([
                [
                    "Hovered", {
                        backgroundColor: description.colors.state.hover,
                        stroke: stroke(description.strokes.sm, description.colors.state.hover),
                    }
                ],
                [
                    "Disabled", {
                        stroke: stroke(description.strokes.sm, description.colors.background.surface),
                    }
                ],
                [
                    "DisabledChecked", {
                        backgroundColor: description.colors.base.disable,
                    }
                ],
                [
                    "DisabledUnchecked", {
                        backgroundColor: Color.Transparent,
                    }
                ],
                [
                    "Checked", {
                        backgroundColor: description.colors.base.primary,
                        stroke: stroke(description.strokes.sm, description.colors.base.primary),
                    }
                ],
            ])
        }
    }

    export function RadioButton(description: ThemeDescription, isDark: boolean): Style {
        return {
            size: size(22),
            backgroundColor: Color.Transparent,
            foreground: description.colors.foreground.button,
            innerStyles: new Map<string, Style>([
                [
                    "Stroke", {
                        backgroundColor: description.colors.base.primary,
                    }
                ],
                [
                    "Hovered", {
                        backgroundColor: description.colors.state.hover,
                    }
                ],
                [
                    "Disabled", {
                        backgroundColor: description.colors.background.surface,
                    }
                ],
                [
                    "Checked", {
                        shadow: description.shadows.lg.withClip(true)
                    }
                ],
                [
                    "Marker", {
                        backgroundColor: description.colors.foreground.level1,
                    }
                ],
                [
                    "MarkerOff", {
                        padding: description.padding.xs
                    }
                ],
                [
                    "MarkerOn", {
                        padding: description.padding.md
                    }
                ],
            ])
        }
    }

    export function ProgressBar(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            foreground: description.colors.base.primary,
            corners: Shapes.toBorder(description.shapes.circular),
            innerStyles: new Map<string, Style>([
                [
                    "Vertical",
                    {
                        width: 12,
                    }
                ],
                [
                    "Horizontal",
                    {
                        height: 12,
                    }
                ],
                [
                    "Indicator",
                    {
                        backgroundColor: description.colors.base.primary,
                        corners: Shapes.toBorder(description.shapes.circular),
                        alignment: Alignment.StartCenter,
                        shadow: shadowBlur(undefined, 5, isDark ? description.colors.base.primary.withAlpha(165) : description.colors.base.primary.withAlpha(165), -1)
                    }
                ],
                [
                    "IndicatorVertical",
                    {
                        gradient: LinearGradient.makeForAngle(
                            0,
                            [description.colors.base.primary, description.colors.base.primary.darker(0.9f)],
                            [0.5, 1]
                        ),
                    }
                ],
                [
                    "IndicatorHorizontal",
                    {
                        gradient: LinearGradient.makeForAngle(
                            90,
                            [description.colors.base.primary, description.colors.base.primary.darker(0.9f)],
                            [0.5, 1]
                        ),
                    }
                ],
                [
                    "TrackVertical",
                    {
                        alignment: Alignment.Center,
                        corners: Shapes.toBorder(description.shapes.circular),
                        backgroundColor: description.colors.background.surface,
                        width: 8,
                    }
                ],
                [
                    "TrackHorizontal",
                    {
                        alignment: Alignment.Center,
                        corners: Shapes.toBorder(description.shapes.circular),
                        backgroundColor: description.colors.background.surface,
                        height: 8,
                    }
                ],
            ])
        }
    }

    export function CapsuleProgressBar(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: description.colors.background.surface,
            foreground: description.colors.base.primary,
            corners: Shapes.toBorder(description.shapes.circular),
            innerStyles: new Map<string, Style>([
                [
                    "Indicator",
                    {
                        backgroundColor: description.colors.base.primary,
                        alignment: Alignment.StartCenter,
                    }
                ],
                [
                    "Vertical",
                    {
                        gradient: LinearGradient.makeForAngle(
                            90,
                            [description.colors.base.primary, description.colors.base.primary.darker(0.8f)],
                            [0, 1]
                        )
                    }
                ],
                [
                    "Horizontal",
                    {
                        gradient: LinearGradient.makeForAngle(
                            0,
                            [description.colors.base.primary, description.colors.base.primary.darker(0.8f)],
                            [0, 1]
                        )
                    }
                ],
            ])
        }
    }

    export function CircularProgressBar(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            stroke: stroke(description.strokes.xl, description.colors.base.primary),
            innerStyles: new Map<string, Style>([
                [
                    "Track",
                    {
                        backgroundColor: description.colors.background.surface,
                        width: 8,
                    }
                ]
            ])
        }
    }

    export function CircularProgressScale(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            innerStyles: new Map<string, Style>([
                [
                    "Indicator",
                    {
                        backgroundColor: description.colors.background.surface,
                        foreground: description.colors.base.primary,
                    }
                ]
            ])
        }
    }

    export function IconView(description: ThemeDescription, isDark: boolean): Style {
        return {
            foreground: description.colors.foreground.level2,
            backgroundColor: Color.Transparent,
        }
    }

    export function ImageView(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            alignment: Alignment.Center,
        }
    }

    export function TextCore(description: ThemeDescription, isDark: boolean): Style {
        const body = description.typography.body1
        const style: TextStyle = {
            fontFamily: body.fontFamily,
            fontSize: body.fontSize,
            fontStyle: body.fontStyle,
            alignment: Alignment.Center,
            sizePolicy: SizePolicy.Wrapped,
            innerStyles: new Map<string, Style>([
                [
                    "Selection",
                    {
                        color: description.colors.foreground.select,
                    }
                ]
            ])
        }
        return style
    }

    export function TextField(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: description.colors.background.primary,
            foreground: description.colors.foreground.level2,
            stroke: stroke(description.strokes.sm, description.colors.base.primary),
            padding: indents(14, 5),
            corners: Shapes.toBorder(description.shapes.small),
            height: 40,
            alignment: Alignment.Center,
            cursor: Cursor.Text,
            innerStyles: new Map<string, Style>([
                [
                    "Error",
                    {
                        stroke: stroke(description.strokes.sm, description.colors.base.error),
                    }
                ],
                [
                    "FocusedSelection",
                    {
                        color: description.colors.foreground.select,
                        foreground: Color.White
                    }
                ],
                [
                    "NotFocusedSelection",
                    {
                        color: description.colors.foreground.level4,
                        foreground: Color.White
                    }
                ],
                [
                    "Cursor",
                    {
                        backgroundColor: description.colors.foreground.level2,
                        width: 2,
                        heightPolicy: SizePolicy.Fixed
                    }
                ],
                [
                    "Placeholder",
                    {
                        backgroundColor: Color.Gray,
                    }
                ]
            ])
        }
    }

    export function SelectionMenu(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: description.colors.background.primary,
            stroke: stroke(description.strokes.xs, description.colors.base.primary),
            corners: Shapes.toBorder(description.shapes.small),
            innerStyles: new Map<string, Style>([
                [
                    "MenuButton",
                    {
                        padding: description.padding.sm,
                        corners: Shapes.toBorder(description.shapes.verySmall),
                    }
                ],
            ])
        }
    }

    export function Tooltip(description: ThemeDescription, isDark: boolean): Style {
        return {
            innerStyles: new Map<string, Style>([
                [
                    "Header",
                    {
                        backgroundColor: description.colors.state.press,
                        foreground: description.colors.foreground.level1,
                        padding: description.padding.md
                    }
                ],
                [
                    "Content",
                    {
                        shadow: description.shadows.xxl,
                        backgroundColor: description.colors.background.primary,
                        foreground: description.colors.foreground.level2,
                        padding: description.padding.lg
                    }
                ],
                [
                    "CloseButton",
                    {
                        backgroundColor: Color.gray(0xcc),
                    }
                ],
                [
                    "HoveredCloseButton",
                    {
                        backgroundColor: Color.White
                    }
                ]
            ])
        }
    }

    export function Slider(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            corners: Shapes.toBorder(description.shapes.circular),
            innerStyles: new Map<string, Style>([
                [
                    "Horizontal",
                    { height: 46 }
                ],
                [
                    "Vertical",
                    { width: 46 }
                ],
                [
                    "Track",
                    {
                        backgroundColor: description.colors.background.surface,
                        corners: Shapes.toBorder(description.shapes.circular),
                    }
                ],
                [
                    "HorizontalTrack",
                    { height: 6 }
                ],
                [
                    "VerticalTrack",
                    { width: 6 }
                ],
                [
                    "Handle",
                    {
                        backgroundColor: Color.Transparent,
                        corners: Shapes.toBorder(description.shapes.circular)
                    }
                ],
                [
                    "HandleColor",
                    {
                        backgroundColor: Color.Transparent,
                    }
                ],
                [
                    "VerticalMarker",
                    {
                        size: size(26),
                        backgroundColor: description.colors.base.primary,
                        corners: Shapes.toBorder(description.shapes.circular),
                        shadow: description.shadows.sm
                    }
                ],
                [
                    "HorizontalMarker",
                    {
                        size: size(26),
                        backgroundColor: description.colors.base.primary,
                        corners: Shapes.toBorder(description.shapes.circular),
                        shadow: description.shadows.sm
                    }
                ],
                [
                    "Progress",
                    {
                        backgroundColor: Color.Transparent,
                        corners: Shapes.toBorder(description.shapes.circular)
                    }
                ],
            ])
        }
    }

    export function SplitView(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            innerStyles: new Map<string, Style>([
                [
                    "Splitter",
                    {
                        backgroundColor: description.colors.base.primary
                    }
                ],
            ])
        }
    }

    export function Keyboard(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: description.colors.background.surface,
            alignment: Alignment.CenterBottom,
            corners: Shapes.toBorder(description.shapes.rectangle),
            innerStyles: new Map<string, Style>([
                [
                    "Layout",
                    {
                        backgroundColor: Color.Transparent,
                        padding: indents(14, 0, 14, 20),
                        corners: Shapes.toBorder(description.shapes.rectangle),
                    }
                ],
                [
                    "KeyRow",
                    {
                        backgroundColor: Color.Transparent,
                        padding: indents(0, 4),
                    }
                ],
                [
                    "Wrapper",
                    {
                        backgroundColor: Color.Transparent,
                        padding: indents(2, 0),
                    }
                ],
                [
                    "TextKey",
                    {
                        backgroundColor: description.colors.background.primary,
                        foreground: description.colors.foreground.level2,
                        corners: Shapes.toBorder(description.shapes.verySmall),
                        shadow: description.shadows.md
                    }
                ],
                [
                    "Tooltip",
                    {
                        backgroundColor: description.colors.background.primary,
                        foreground: description.colors.foreground.level2,
                        corners: Shapes.toBorder(description.shapes.verySmall),
                        height: 60,
                        width: 50,
                        stroke: stroke(description.strokes.xs, description.colors.foreground.level4),
                        shadow: description.shadows.lg
                    }
                ],
                [
                    "SpecialKey",
                    {
                        backgroundColor: isDark ? description.colors.background.primary.brighter(0.6f) : description.colors.background.primary.darker(0.8f),
                        foreground: isDark ? description.colors.foreground.level2.darker(0.8f) : description.colors.foreground.level2.brighter(0.2f),
                        corners: Shapes.toBorder(description.shapes.verySmall),
                        shadow: description.shadows.md
                    }
                ],
                [
                    "ShapeKey",
                    {
                        backgroundColor: isDark ? description.colors.background.primary.brighter(0.6f) : description.colors.background.primary.darker(0.8f),
                        foreground: description.colors.foreground.level2,
                        corners: Shapes.toBorder(description.shapes.verySmall),
                        shadow: description.shadows.md
                    }
                ],
                [
                    "Shape",
                    {
                        foreground: isDark ? description.colors.foreground.level2.darker(0.8f) : description.colors.foreground.level2.brighter(0.2f),
                        maxWidth: 20,
                        maxHeight: 20
                    }
                ],
            ])
        }
    }

    export function StepperStyle(description: ThemeDescription, isDark: boolean): Style {
        const counterTextStyle: TextStyle = {
            fontSize: 18,
            fontStyle: FontStyle.BOLD,
        }
        return {
            shadow: description.shadows.lg.withClip(true),
            innerStyles: new Map<string, Style>([
                [
                    "PillHorizontal",
                    {
                        backgroundColor: description.colors.base.primary,
                        size: size(74, 30),
                        corners: Shapes.toBorder(description.shapes.medium),
                    }
                ],
                [
                    "PillVertical",
                    {
                        backgroundColor: description.colors.base.primary,
                        size: size(30, 74),
                        corners: Shapes.toBorder(description.shapes.medium),
                    }
                ],
                [
                    "PillShortVertical",
                    {
                        size: size(30, 74),
                    }
                ],
                [
                    "Simple",
                    {
                        backgroundColor: Color.Transparent,
                        sizePolicy: SizePolicy.Wrapped,
                    }
                ],
                [
                    "FieldedHorizontal",
                    {
                        backgroundColor: description.colors.foreground.button,
                        size: size(280, 38),
                        padding: description.padding.sm,
                        corners: Shapes.toBorder(description.shapes.large),
                    }
                ],
                [
                    "FieldedVertical",
                    {
                        backgroundColor: description.colors.foreground.button,
                        size: size(280, 74),
                        padding: description.padding.sm,
                        corners: Shapes.toBorder(description.shapes.large),
                    }
                ],
                [
                    "ButtonPillLeft",
                    {
                        backgroundColor: description.colors.base.primary,
                        sizePolicy: SizePolicy.Stretched,
                        corners: roundedCorners(10, 0, 0, 10),
                    }
                ],
                [
                    "ButtonPillRight",
                    {
                        backgroundColor: description.colors.base.primary,
                        sizePolicy: SizePolicy.Stretched,
                        corners: roundedCorners(0, 10, 10, 0),
                    }
                ],
                [
                    "ButtonPillTop",
                    {
                        backgroundColor: description.colors.base.primary,
                        sizePolicy: SizePolicy.Stretched,
                        corners: roundedCorners(10, 10, 0, 0),
                    }
                ],
                [
                    "ButtonPillBottom",
                    {
                        backgroundColor: description.colors.base.primary,
                        sizePolicy: SizePolicy.Stretched,
                        corners: roundedCorners(0, 0, 10, 10),
                    }
                ],
                [
                    "Button",
                    {
                        backgroundColor: description.colors.base.primary,
                        size: size(30, 30),
                        corners: Shapes.toBorder(description.shapes.medium),
                        shadow: description.shadows.lg
                    }
                ],
                [
                    "ButtonPressed",
                    {
                        backgroundColor: description.colors.state.press,
                    }
                ],
                [
                    "ButtonUnfilledPressed",
                    {
                        backgroundColor: description.colors.background.surface,
                    }
                ],
                [
                    "DividerVertical",
                    {
                        backgroundColor: description.colors.state.hover,
                        size: size(2, 18),
                        hoverable: false,
                        focusable: false,
                    }
                ],
                [
                    "DividerHorizontal",
                    {
                        backgroundColor: description.colors.state.hover,
                        size: size(18, 2),
                        hoverable: false,
                        focusable: false,
                    }
                ],
                [
                    "PlusMinusIcon",
                    {
                        foreground: Color.White,
                        size: size(14),
                    }
                ],
                [
                    "ArrowIcon",
                    {
                        foreground: Color.White,
                        size: size(16),
                    }
                ],
                [
                    "CounterHorizontal",
                    {
                        backgroundColor: Color.Transparent,
                        foreground: description.colors.foreground.level2,
                        sizePolicy: SizePolicy.Wrapped,
                        padding: indents(15, 0, 15, 0),
                    }
                ],
                [
                    "CounterVertical",
                    {
                        backgroundColor: Color.Transparent,
                        foreground: description.colors.foreground.level2,
                        sizePolicy: SizePolicy.Wrapped,
                        padding: indents(0, 15, 0, 15),
                    }
                ],
                [
                    "Text", counterTextStyle
                ],
                [
                    "Empty",
                    {
                        foreground: description.colors.base.primary
                    }
                ],
            ])
        }
    }

    // export function CollapsibleStyle(description: ThemeDescription, isDark: boolean): Style {
    //     return {
    //         backgroundColor: Color.Transparent,
    //         padding: indents(12, 4, 12, 10),
    //         iconAfterText: false,
    //         innerStyles: new Map<string, Style>([
    //             [
    //                 "Header", {
    //                     height: 38,
    //                     padding: indents(12, 0),
    //                     backgroundColor: Color.Transparent,
    //                     corners: Shapes.toBorder(description.shapes.medium),
    //                 }
    //             ],
    //             [
    //                 "Content", {
    //                     backgroundColor: description.colors.foreground.button,
    //                     corners: Shapes.toBorder(description.shapes.medium),
    //                     shadow: shadowBlur({}, 4, Color.Black.withAlpha(40)),
    //                 }
    //             ],
    //             [
    //                 "Icon",
    //                 {
    //                     backgroundColor: description.colors.background.primary,
    //                     corners: Shapes.toBorder(description.shapes.circular)
    //                 }
    //             ],
    //             [
    //                 "Text",
    //                 {
    //                     foreground: description.colors.foreground.level4,
    //                 }
    //             ],
    //         ])
    //     }
    // }

    export function Calendar(description: ThemeDescription, isDark: boolean): Style {
        // ---- TextStyle presets, using our palette and typography ----
        // Day number — normal (16px, NORMAL, dark text)
        const dayNumberStyle: TextStyle = {
            fontSize: description.typography.body1.fontSize, // 16
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.foreground.level2,   // medium-emphasis text
        }
        // Day number — today (white on blue circle)
        const dayNumberCurrentStyle: TextStyle = {
            fontSize: description.typography.body1.fontSize, // 16
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.button,    // white on primary bg
        }
        // Day number — outside current month (faded gray)
        const dayNumberOtherMonthStyle: TextStyle = {
            fontSize: description.typography.body1.fontSize, // 16
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.foreground.level4,    // very low-emphasis
        }
        // Day number — weekend (red)
        const dayNumberWeekendStyle: TextStyle = {
            fontSize: description.typography.body1.fontSize, // 16
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.base.error,            // red for weekends
        }
        // Week day headers (M, T, W, …) — 16px BOLD, medium gray
        const weekDayStyle: TextStyle = {
            fontSize: description.typography.body1.fontSize, // 16
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.level3,    // medium gray
        }
        // Inline accent label — small bold, blue (used for current-month name color,
        // event times, selected-date highlight). Keep fontSize small for DayView/CalendarEntryView.
        const inlineAccentStyle: TextStyle = {
            fontSize: description.typography.caption.fontSize, // 12
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.primary,          // accent blue
        }
        // Month title (e.g. "February") — large bold header
        const monthTitleStyle: TextStyle = {
            fontSize: description.typography.h4.fontSize,    // 34 — big but fits our scale
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.level1,    // high-emphasis
        }
        // Month title — current month (large, blue accent)
        const monthTitleCurrentStyle: TextStyle = {
            fontSize: description.typography.h4.fontSize,    // 34
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.primary,          // accent blue
        }
        // Year / header title (e.g. "2026")
        const headerTitleStyle: TextStyle = {
            fontSize: description.typography.h5.fontSize,    // 24
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.primary,          // accent blue
        }
        // Toggle button text ("Month" / "Year")
        const toggleTextStyle: TextStyle = {
            fontSize: description.typography.h6.fontSize,    // 20
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.level3,    // medium gray
        }
        // Event optional / error text (red)
        const tertiaryTextStyle: TextStyle = {
            fontSize: description.typography.body1.fontSize, // 16
            fontStyle: FontStyle.BOLD,
            oneline: true,
            alignment: Alignment.StartCenter,
            color: description.colors.base.error,
        }
        // Day-view header — "Wednesday 29" (like koala-ui Schedule)
        const scheduleHeaderStyle: TextStyle = {
            fontSize: description.typography.h6.fontSize,    // 20
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.level1,    // high-emphasis
        }
        // Schedule time label — "09:00" on each hour slot
        const timeSlotLabelStyle: TextStyle = {
            fontSize: description.typography.subtitle2.fontSize, // 14
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.foreground.level3,    // medium gray
        }
        // Event time label — bold, accent color (used inside event entries)
        const scheduleTimeStyle: TextStyle = {
            fontSize: description.typography.caption.fontSize, // 12
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.primary,          // accent blue
        }

        // ---- Inner styles map ----
        return {
            innerStyles: new Map<string, Style>()
                // ============= Container-level styles =============

                // Overall calendar card: white bg + rounded corners + tight shadow
                .set("CalendarCard", {
                    backgroundColor: description.colors.foreground.button,
                    corners: Shapes.toBorder(description.shapes.veryLarge),
                    shadow: description.shadows.sm,
                })
                // Month / Year view background
                .set("Month", {
                    backgroundColor: description.colors.foreground.button,
                })
                .set("Year", {
                    backgroundColor: description.colors.foreground.button,
                })
                // Day cell — base: transparent, circular (koala-ui style)
                .set("Day", {
                    backgroundColor: Color.Transparent,
                    corners: Shapes.toBorder(description.shapes.circular),
                    padding: description.padding.xs
                })
                // Day cell — today: filled blue circle
                .set("CurrentDay", {
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                // Day cell — hovered: light gray overlay (like koala-ui backgroundVariant)
                .set("Hovered", {
                    backgroundColor: description.colors.base.disable,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                // Day cell — selected: blue stroke outline, preserves existing bg (e.g. today fill)
                .set("Selected", {
                    stroke: stroke(description.strokes.xs, description.colors.base.primary),
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                // Schedule / day-view card (white bg, rounded, shadow)
                .set("Schedule", {
                    backgroundColor: description.colors.foreground.button,
                    corners: Shapes.toBorder(description.shapes.veryLarge),
                    shadow: description.shadows.sm,
                })
                // Schedule time-slot card — rounded light-gray row (koala-ui style)
                .set("TimeSlot", {
                    backgroundColor: description.colors.base.disable,
                    corners: Shapes.toBorder(description.shapes.large),
                    height: 60,
                    padding: indents(8, 14, 8, 14),
                })
                // Event dot below day number
                .set("EventDot", {
                    width: 8,
                    height: 8,
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                // Event dot on current day — lighter, visible on filled circle
                .set("EventDotCurrent", {
                    width: 8,
                    height: 8,
                    backgroundColor: description.colors.foreground.button,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                // Horizontal divider (1px, medium gray)
                .set("Divider", {
                    backgroundColor: description.colors.foreground.level3,
                    height: 1,
                    hoverable: false,
                    focusable: false,
                })

                // ============= Text-level styles =============

                // Day number — normal
                .set("PrimaryText", dayNumberStyle)
                // Day number — today (white on blue)
                .set("DayTextCurrent", dayNumberCurrentStyle)
                // Day number — weekend (red)
                .set("DayTextWeekend", dayNumberWeekendStyle)
                // Day number — other month (faded)
                .set("DayTextOtherMonth", dayNumberOtherMonthStyle)
                // Week day headers (M, T, W, …)
                .set("WeekDayText", weekDayStyle)
                // Inline accent label (event times, current-date highlight)
                .set("SecondaryText", inlineAccentStyle)
                // Month title — normal
                .set("MonthTitleText", monthTitleStyle)
                // Month title — current month (large, blue)
                .set("MonthTitleCurrent", monthTitleCurrentStyle)
                // Year / header
                .set("HeaderTitle", headerTitleStyle)
                // "Month" / "Year" toggle
                .set("ToggleText", toggleTextStyle)
                // Error (event optional)
                .set("TertiaryText", tertiaryTextStyle)
                // Day-view header ("Wednesday 29")
                .set("ScheduleHeader", scheduleHeaderStyle)
                // Hour slot time label ("09:00")
                .set("TimeSlotLabel", timeSlotLabelStyle)
                // Event time label
                .set("ScheduleTime", scheduleTimeStyle),
        }
    }

    /**
     * Compact calendar variant for widgets and small screens.
     * Smaller cells, smaller fonts, tighter spacing.
     */
    export function SmallCalendar(description: ThemeDescription, isDark: boolean): Style {
        // ---- TextStyle presets (compact sizes) ----
        const dayNumberStyle: TextStyle = {
            fontSize: description.typography.caption.fontSize, // 12
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.foreground.level2,
        }
        const dayNumberCurrentStyle: TextStyle = {
            fontSize: description.typography.caption.fontSize, // 12
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.button,
        }
        const dayNumberWeekendStyle: TextStyle = {
            fontSize: description.typography.caption.fontSize, // 12
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.base.error,
        }
        const dayNumberOtherMonthStyle: TextStyle = {
            fontSize: description.typography.caption.fontSize, // 12
            fontStyle: FontStyle.NORMAL,
            oneline: true,
            color: description.colors.foreground.level4,
        }
        const weekDayStyle: TextStyle = {
            fontSize: description.typography.overline.fontSize, // 10
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.level3,
        }
        const monthTitleStyle: TextStyle = {
            fontSize: description.typography.h6.fontSize,    // 20
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.foreground.level1,
        }
        const monthTitleCurrentStyle: TextStyle = {
            fontSize: description.typography.h6.fontSize,    // 20
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.primary,
        }
        const inlineAccentStyle: TextStyle = {
            fontSize: description.typography.overline.fontSize, // 10
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.primary,
        }
        const tertiaryTextStyle: TextStyle = {
            fontSize: description.typography.overline.fontSize, // 10
            fontStyle: FontStyle.BOLD,
            oneline: true,
            color: description.colors.base.error,
        }

        return {
            innerStyles: new Map<string, Style>()
                // --- Container-level ---
                .set("CalendarCard", {
                    backgroundColor: description.colors.foreground.button,
                    corners: Shapes.toBorder(description.shapes.large),
                    shadow: description.shadows.sm,
                })
                .set("Month", {
                    backgroundColor: description.colors.foreground.button,
                })
                .set("Day", {
                    backgroundColor: Color.Transparent,
                    corners: Shapes.toBorder(description.shapes.circular),
                    padding: description.padding.xs,      // tight cell padding
                })
                .set("CurrentDay", {
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                .set("Hovered", {
                    backgroundColor: description.colors.base.disable,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                .set("Selected", {
                    stroke: stroke(description.strokes.xs, description.colors.base.primary),
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                .set("EventDot", {
                    width: 6,
                    height: 6,
                    backgroundColor: description.colors.base.primary,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                .set("EventDotCurrent", {
                    width: 6,
                    height: 6,
                    backgroundColor: description.colors.foreground.button,
                    corners: Shapes.toBorder(description.shapes.circular),
                })
                .set("Divider", {
                    backgroundColor: description.colors.foreground.level3,
                    height: 1,
                    hoverable: false,
                    focusable: false,
                })
                // --- Text-level ---
                .set("PrimaryText", dayNumberStyle)
                .set("DayTextCurrent", dayNumberCurrentStyle)
                .set("DayTextWeekend", dayNumberWeekendStyle)
                .set("DayTextOtherMonth", dayNumberOtherMonthStyle)
                .set("WeekDayText", weekDayStyle)
                .set("SecondaryText", inlineAccentStyle)
                .set("MonthTitleText", monthTitleStyle)
                .set("MonthTitleCurrent", monthTitleCurrentStyle)
                .set("TertiaryText", tertiaryTextStyle),
        }
    }

    export function DatePicker(description: ThemeDescription, isDark: boolean): Style {
        const buttonStyle: ButtonStyle = {
            size: size(90, 30),
            padding: description.padding.none,
            sizePolicy: SizePolicy.Fixed,
            textStyle: { fontSize: 14 }
        }
        return {
            innerStyles: new Map<string, Style>([
                [
                    "Button", buttonStyle
                ],
                [
                    "Picker",
                    {
                        size: size(400, 400),
                        padding: description.padding.lg,
                        alignment: Alignment.CenterBottom,
                    }
                ],
            ])
        }
    }

    export function Clock(description: ThemeDescription, isDark: boolean): Style {
        const separatorStyle: TextStyle = {
            color: description.colors.foreground.level2,
            fontSize: 50,
            fontStyle: FontStyle.BOLD,
        }
        const selectedStyle: TextStyle = {
            color: description.colors.foreground.level2,
            fontSize: 50,
            fontStyle: FontStyle.NORMAL,
            oneline: true,
        }
        const unselectedStyle: TextStyle = {
            color: description.colors.base.disable,
            fontSize: 50,
            fontStyle: FontStyle.BOLD,
            oneline: true,
            padding: indents(5, 0),
        }
        return {
            foreground: description.colors.foreground.level2,
            innerStyles: new Map<string, Style>([
                ["Separator", separatorStyle],
                ["Selected", selectedStyle],
                ["Unselected", unselectedStyle],
            ])
        }
    }

    export function SwiperStyle(description: ThemeDescription, isDark: boolean): Style {
        const indicatorBarStyle: FlowStyle = {
            contentAlignment: Alignment.Center,
            padding: description.padding.sm,
            backgroundColor: Color.Transparent,
            hoverable: false,
        }
        return {
            backgroundColor: description.colors.background.primary,
            foreground: description.colors.background.primary,
            corners: Shapes.toBorder(description.shapes.rectangle),
            sizePolicy: SizePolicy.Stretched,
            clippable: true,
            innerStyles: new Map<string, Style>([
                [
                    "IndicatorBar", indicatorBarStyle
                ],
                [
                    "Vertical", {
                        alignment: Alignment.EndCenter,
                    }
                ],
                [
                    "Horizontal", {
                        alignment: Alignment.CenterBottom,
                    }
                ],
                [
                    "IndicatorMarker", {
                        backgroundColor: description.colors.state.press,
                        size: size(6),
                        corners: Shapes.toBorder(description.shapes.circular),
                        consumeEvents: true
                    }
                ],
                [
                    "IndicatorSelected", {
                        backgroundColor: description.colors.base.primary,
                        size: size(10),
                        corners: Shapes.toBorder(description.shapes.circular),
                    }
                ],
            ])
        }
    }

    export function ContextMenu(description: ThemeDescription, isDark: boolean): Style {
        const textStyle: TextStyle = {
            fontSize: 12,
            fontStyle: FontStyle.NORMAL,
            backgroundColor: isDark
                ? description.colors.foreground.level4
                : description.colors.background.surface
        }
        const iconStyle: Style = {}
        // TODO: ImageStyle
        // const iconStyle: Partial<ImageStyle> = {
        //     foreground: isDark
        //         ? description.colors.foreground.level4
        //         : description.colors.background.surface,
        //     overlay: true,
        //     size: size(14)
        // }
        const result: FlowStyle = {
            backgroundColor: description.colors.foreground.button,
            foreground: description.colors.foreground.level2,
            corners: Shapes.toBorder(description.shapes.large),
            shadow: shadowBlur(Point.create(0f, 0f), 4, description.colors.foreground.level1.withAlpha(isDark ? 180 : 60)),
            padding: description.padding.sm,
            contentGap: description.spacing.xs,
            innerStyles: new Map<string, Style>([
                [
                    "ContextMenuItem",
                    {
                        padding: indents(24, 10, 8, 10),
                        corners: Shapes.toBorder(description.shapes.verySmall),
                        backgroundColor: Color.Transparent,
                        foreground: description.colors.foreground.level2
                    }
                ],
                [
                    "ContextMenuItemHovered",
                    {
                        padding: indents(24, 10, 8, 10),
                        corners: Shapes.toBorder(description.shapes.medium),
                        backgroundColor: description.colors.background.secondary,
                        foreground: description.colors.foreground.level2
                    }
                ],
                [
                    "Description",
                    textStyle
                ],
                [
                    "Icons",
                    iconStyle
                ],
            ])
        }
        return result
    }

    export function SideBar(description: ThemeDescription, isDark: boolean): Style {
        const textStyle: TextStyle = {
            fontSize: 14,
            fontStyle: FontStyle.BOLD,
        }
        return {
            backgroundColor: description.colors.foreground.button,
            corners: Shapes.toBorder(description.shapes.medium),
            padding: indents(14, 30, 14, 14),
            foreground: description.colors.foreground.level2,
            shadow: shadowBlur(Point.create(0f, 0f), 5, Color.Black.withAlpha(
                isDark ? 200 : 40
            )),
            innerStyles: new Map<string, Style>([
                [
                    "SideBarContainer",
                    {
                        backgroundColor: Color.Transparent,
                        padding: description.padding.xxl,
                    }
                ],
                [
                    "SideBarContainerMobile",
                    {
                        backgroundColor: Color.Transparent,
                        padding: description.padding.none,
                    }
                ],
                [
                    "SideBarItem",
                    {
                        corners: Shapes.toBorder(description.shapes.medium),
                        padding: indents(14, 0, 14, 0),
                        backgroundColor: Color.Transparent,
                        foreground: description.colors.foreground.level2
                    }
                ],
                [
                    "SideBarItemHovered",
                    {
                        corners: Shapes.toBorder(description.shapes.medium),
                        padding: indents(14, 0, 14, 0),
                        backgroundColor: description.colors.background.surface,
                        foreground: description.colors.foreground.level2
                    }
                ],
                [
                    "SideBarItemPressed",
                    {
                        backgroundColor: description.colors.background.surface.brighter(0.94f),
                        foreground: description.colors.foreground.level2
                    }
                ],
                [
                    "SideBarItemSelected",
                    {
                        corners: Shapes.toBorder(description.shapes.medium),
                        padding: indents(14, 0, 14, 0),
                        backgroundColor: description.colors.background.primary,
                        foreground: description.colors.foreground.level2
                    }
                ],
                [
                    "SideBarItemSelectedHovered",
                    {
                        corners: Shapes.toBorder(description.shapes.medium),
                        padding: indents(14, 0, 14, 0),
                        backgroundColor: description.colors.base.primary.darker(0.9f),
                        foreground: description.colors.background.primary
                    }
                ],
                [
                    "SideBarItemSelectedPressed",
                    {
                        backgroundColor: description.colors.base.primary.darker(0.8f),
                        foreground: description.colors.background.primary
                    }
                ],
                [
                    "Mobile",
                    {
                        corners: undefined,
                    }
                ],
                [
                    "Default",
                    {
                        corners: Shapes.toBorder(description.shapes.medium),
                    }
                ],
                [
                    "Text",
                    textStyle
                ]
            ])
        }
    }

    export function Dropdown(description: ThemeDescription, isDark: boolean): Style {
        return {
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            corners: Shapes.toBorder(description.shapes.medium),
            backgroundColor: description.colors.background.primary,
            shadow: shadowBlur(Point.create(0f, 0f), 4, Color.Black.withAlpha(isDark ? 80 : 40), 0, true),
            consumeEvents: true
        }
    }

    export function ComboBox(description: ThemeDescription, isDark: boolean): Style {
        return {
            corners: Shapes.toBorder(description.shapes.medium),
            stroke: stroke(description.strokes.xs, description.colors.foreground.level2),
            backgroundColor: description.colors.background.primary,
            padding: indents(14, 8, 14, 8),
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
                        width: 14,
                        height: 14,
                        foreground: description.colors.foreground.level2,
                        alignment: Alignment.EndCenter,
                        backgroundColor: Color.Transparent
                    }
                ],
            ])
        }
    }

    export function ScrollBar(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: Color.Transparent,
            alignment: Alignment.EndBottom,
            corners: Shapes.toBorder(description.shapes.circular),
            innerStyles: new Map<string, Style>([
                [
                    "Vertical", {
                        width: 14,
                    }
                ],
                [
                    "Horizontal", {
                        height: 14,
                    }
                ],
                [
                    "Thumb", {
                        corners: Shapes.toBorder(description.shapes.circular),
                    }
                ]
            ])
        }
    }

    export function RefreshLoader(description: ThemeDescription, isDark: boolean): Style {
        return {
            backgroundColor: description.colors.base.primary,
            foreground: description.colors.background.surface,
        }
    }

    // export function AlphabetIndexer(description: ThemeDescription, isDark: boolean): Style {
    //     const textStyle: TextStyle = {
    //         alignment: Alignment.StartCenter,
    //         backgroundColor: Color.Black,
    //         fontSize: 11,
    //         oneline: true,
    //     }
    //     const style: Partial<AlphabetIndexerStyle> = {
    //         contentGap: 4,
    //         backgroundColor: Color.Transparent,
    //         orientation: Orientation.Vertical,
    //         itemSize: 22,

    //         selectedColor: description.colors.foreground.level2,

    //         innerStyles: new Map<string, Style>([
    //             [
    //                 "ColorState", {
    //                     backgroundColor: Color.Transparent
    //                 }
    //             ],
    //             [
    //                 'ItemCornersVertical', {
    //                     corners: Shapes.toBorder(description.shapes.small),
    //                 }
    //             ],
    //             [
    //                 'ItemText', textStyle
    //             ],
    //         ])
    //     }
    //     return style
    // }
}

