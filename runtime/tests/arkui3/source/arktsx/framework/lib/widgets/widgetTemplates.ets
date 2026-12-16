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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Repeat } from 'arkui.incremental.runtime'
import { FontStyle } from "arktsx.graphics"
import { Row, Column } from "../layout/flow"
import { Container } from "../layout/box"
import { SizePolicy } from "../layout/policy"
import { HorizontalAlignment, Alignment } from "../layout/alignment"
import { Color } from "../graphics/color"
import { Text, TextStyle } from "../components/text"
import { IconByPathSVG, ImageStyle } from "../components/image"
import { Row2, TitleRow } from "./widgetRow"
import { Button, ButtonViewType, ButtonCornersType, ButtonShapeType } from "../components/button"

// ============================================================================
// Constants
// ============================================================================

const DEFAULT_TEMPLATE_GAP: number = 8

// ============================================================================
// HeroMetric — large centered metric
// ============================================================================

/** Style configuration for {@link HeroMetric}. */
export interface HeroMetricStyle {
    // @SuppressWarnings("optional-interface-property")
    valueFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    valueColor?: Color
    // @SuppressWarnings("optional-interface-property")
    labelFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    labelColor?: Color
}

/**
 * A large centered metric value with a label below.
 *
 * Usage:
 * ```
 * HeroMetric("31", "Shenzhen")
 * HeroMetric("8,420", "Steps today", { valueFontSize: 36, valueColor: Color.Green })
 * ```
 */
@memo
export function HeroMetric(
    value: string,
    label: string,
    style: HeroMetricStyle | undefined
): void {
    const valFontSize: number = style?.valueFontSize ?? 48
    const valColor: Color = style?.valueColor ?? Color.White
    const lblFontSize: number = style?.labelFontSize ?? 12
    const lblColor: Color = style?.labelColor ?? Color.create(0xBBFFFFFF)

    Column({
        color: Color.Transparent,
        sizePolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        Text(value, { fontSize: valFontSize, color: valColor, fontStyle: FontStyle.BOLD })
        Text(label, { fontSize: lblFontSize, color: lblColor })
    }
}

// ============================================================================
// InfoAndIcon — value + icon at edges
// ============================================================================

/** Style configuration for {@link InfoAndIcon}. */
export interface InfoAndIconStyle {
    // @SuppressWarnings("optional-interface-property")
    valueFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    valueColor?: Color
    // @SuppressWarnings("optional-interface-property")
    iconSize?: number
    // @SuppressWarnings("optional-interface-property")
    iconColor?: Color
}

/**
 * A row with a large value on the left and an icon on the right.
 * Uses {@link Row2} (space-between) for left-right distribution.
 *
 * Usage:
 * ```
 * InfoAndIcon("31°", SvgIcons.Sun, { iconColor: Color.create(0xF7CE00) })
 * ```
 */
@memo
export function InfoAndIcon(
    value: string,
    iconPath: string,
    style: InfoAndIconStyle | undefined
): void {
    const valFontSize: number = style?.valueFontSize ?? 48
    const valColor: Color = style?.valueColor ?? Color.White
    const icoSize: number = style?.iconSize ?? 48
    const icoColor: Color = style?.iconColor ?? Color.create(0xF7CE00)
    const iconStyle: ImageStyle = { foreground: icoColor }

    Row2(undefined) {
        Text(value, { fontSize: valFontSize, color: valColor, fontStyle: FontStyle.BOLD })
        IconByPathSVG(icoSize, iconPath, iconStyle)
    }
}

// ============================================================================
// HeaderPlusGauge — title + control below
// ============================================================================

/**
 * A template with a title row on top and a gauge/control below.
 *
 * Usage:
 * ```
 * HeaderPlusGauge("Free Clip 2") {
 *     CircularProgress({ value: 47, indicatorSize: 64 })
 * }
 * ```
 */
@memo
export function HeaderPlusGauge(
    title: string,
    @memo
    gauge: () => void,
    titleStyle: TextStyle | undefined
): void {
    const titleTS: TextStyle = titleStyle ?? { fontSize: 24, color: Color.White }

    Column({
        contentGap: DEFAULT_TEMPLATE_GAP,
        color: Color.Transparent,
        sizePolicy: SizePolicy.Wrapped,
    }) {
        TitleRow(undefined) {
            Text(title, titleTS)
        }
        Container({
            heightPolicy: SizePolicy.Stretched,
            widthPolicy: SizePolicy.Stretched,
            color: Color.Transparent,
            alignment: Alignment.Center,
        }, gauge)
    }
}

// ============================================================================
// TimelineEvent — event with colored bar on the left
// ============================================================================

/** Style configuration for {@link TimelineEvent}. */
export interface TimelineEventStyle {
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    // @SuppressWarnings("optional-interface-property")
    barColor?: Color
    // @SuppressWarnings("optional-interface-property")
    barWidth?: number
    // @SuppressWarnings("optional-interface-property")
    contentGap?: number
    // @SuppressWarnings("optional-interface-property")
    timeFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    timeColor?: Color
    // @SuppressWarnings("optional-interface-property")
    titleFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    titleColor?: Color
    // @SuppressWarnings("optional-interface-property")
    description?: string
    // @SuppressWarnings("optional-interface-property")
    descFontSize?: number
    // @SuppressWarnings("optional-interface-property")
    descColor?: Color
}

/**
 * A single event card with a colored vertical bar on the left.
 * Follows the same visual pattern as {@link Blockquote}.
 *
 * Usage:
 * ```
 * TimelineEvent("10:00", "Design review")
 * TimelineEvent("12:30", "Lunch with team", { color: Color.Orange, description: "3rd floor" })
 * ```
 */
@memo
export function TimelineEvent(
    time: string,
    title: string,
    style: TimelineEventStyle | undefined
): void {
    const barColor: Color = style?.color ?? style?.barColor ?? Color.SteelBlue
    const barW: number = style?.barWidth ?? 4
    const cGap: number = style?.contentGap ?? 12
    const tFontSize: number = style?.timeFontSize ?? 12
    const tColor: Color = style?.timeColor ?? Color.Gray
    const tlFontSize: number = style?.titleFontSize ?? 14
    const tlColor: Color = style?.titleColor ?? Color.White
    const desc: string | undefined = style?.description

    Row({
        contentGap: cGap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.Transparent,
    }) {
        // Vertical accent bar
        Container({
            width: barW,
            heightPolicy: SizePolicy.Stretched,
            color: barColor,
        })
        // Time + Title + optional description
        Column({
            contentGap: 4,
            color: Color.Transparent,
            sizePolicy: SizePolicy.Wrapped,
        }) {
            Text(title, { fontSize: tlFontSize, color: tlColor, fontStyle: FontStyle.BOLD })
            Text(time, { fontSize: tFontSize, color: tColor })
            if (desc !== undefined) {
                const dFontSize: number = style?.descFontSize ?? 11
                const dColor: Color = style?.descColor ?? Color.create(0xBBFFFFFF)
                Text(desc, { fontSize: dFontSize, color: dColor })
            }
        }
    }
}

// ============================================================================
// LabeledRow — icon + text + trailing text
// ============================================================================

/** Configuration for a single labeled row item. */
export interface LabeledRowItem {
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    // @SuppressWarnings("optional-interface-property")
    iconColor?: Color
    label: string
    // @SuppressWarnings("optional-interface-property")
    subtitle?: string
    // @SuppressWarnings("optional-interface-property")
    trailing?: string
}

/**
 * A utility row with optional leading icon, label, subtitle, and trailing text.
 * Building block for list-like templates.
 */
@memo
export function LabeledRow(item: LabeledRowItem): void {
    const iconPath: string | undefined = item.icon
    const iconClr: Color | undefined = item.iconColor
    const subtitle: string | undefined = item.subtitle
    const trailing: string | undefined = item.trailing

    Row2(undefined) {
        Row({
            contentGap: 10,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.Transparent,
        }) {
            if (iconPath !== undefined) {
                const icoSize: number = 16
                const iconStyle: ImageStyle = iconClr !== undefined
                    ? { foreground: iconClr }
                    : {}
                IconByPathSVG(icoSize, iconPath, iconStyle)
            }
            Column({
                contentGap: 2,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
            }) {
                Text(item.label, { fontSize: 14, color: Color.White })
                if (subtitle !== undefined) {
                    Text(subtitle, { fontSize: 12, color: Color.Gray })
                }
            }
        }
        if (trailing !== undefined) {
            Text(trailing, { fontSize: 12, color: Color.Gray })
        }
    }
}

// ============================================================================
// ListStack — vertical list of LabeledRow items
// ============================================================================

/**
 * A vertical stack of {@link LabeledRow} items.
 *
 * Usage:
 * ```
 * ListStack([
 *     { icon: SvgIcons.Calendar, label: "Design review", trailing: "10:00" },
 *     { icon: SvgIcons.Bell, label: "Standup", trailing: "11:30" },
 * ])
 * ```
 */
@memo
export function ListStack(
    items: LabeledRowItem[],
    gap: number | undefined
): void {
    const listGap: number = gap ?? 6
    Column({
        contentGap: listGap,
        color: Color.Transparent,
        sizePolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
    }) {
        Repeat(items.length, (index: int) => {
            LabeledRow(items[index])
        })
    }
}

// ============================================================================
// IconLabel — icon + text in a row
// ============================================================================

/**
 * A compact row with an SVG icon and a text label.
 *
 * The single most common pattern across all widget types — used 27+ times
 * in the demo widgets. Eliminates the repetitive manual composition of
 * `Row` + `IconByPathSVG` + `Text`.
 *
 * Usage:
 * ```
 * IconLabel(SvgIcons.Check, 14, "Buy groceries", Color.Green, Color.Black)
 * IconLabel(SvgIcons.Thermometer, 12, "High temp warning", Color.Red, Color.White, { gap: 6 })
 * ```
 *
 * @param iconPath  - SVG path string for the icon
 * @param iconSize  - icon size in dp
 * @param label     - text label
 * @param iconColor - icon tint color
 * @param textColor - text color
 * @param style     - optional overrides (gap)
 */
export interface IconLabelStyle {
    /** Gap between icon and text. Default 6. */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
    /** Font size for the label. Default 12. */
    // @SuppressWarnings("optional-interface-property")
    fontSize?: number
    /** Font style for the label (e.g. FontStyle.BOLD). */
    // @SuppressWarnings("optional-interface-property")
    fontStyle?: FontStyle
}

@memo
export function IconLabel(
    iconPath: string,
    iconSize: number,
    label: string,
    iconColor: Color,
    textColor: Color,
    style?: IconLabelStyle
): void {
    const gap: number = style?.gap ?? 6
    const fontSize: number = style?.fontSize ?? 12
    const fontStyle: FontStyle | undefined = style?.fontStyle

    Row({
        contentGap: gap,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        color: Color.Transparent,
        contentAlignment: Alignment.StartCenter,
    }) {
        IconByPathSVG(iconSize, iconPath, { foreground: iconColor })
        Text(label, { fontSize: fontSize, color: textColor, fontStyle: fontStyle })
    }
}

// ============================================================================
// IconTile — icon above text in a centered column
// ============================================================================

/** Style configuration for {@link IconTile}. */
export interface IconTileStyle {
    /** Gap between icon and text. Default 4. */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
    /** Font size for the label. Default 10. */
    // @SuppressWarnings("optional-interface-property")
    fontSize?: number
    /** Font style for the label (e.g. FontStyle.BOLD). */
    // @SuppressWarnings("optional-interface-property")
    fontStyle?: FontStyle
}

/**
 * A vertical tile with an SVG icon above a text label.
 *
 * The vertical counterpart of {@link IconLabel} — used for icon+text pairs
 * arranged top-to-bottom (e.g. action tiles in media/headphone widgets).
 *
 * Usage:
 * ```
 * IconTile(SvgIcons.MusicNotes, 18, "Daily 30", Color.Blue, Color.Gray)
 * IconTile(SvgIcons.Heart, 28, "Summer 2026", Color.White, Color.White, { fontStyle: FontStyle.BOLD })
 * ```
 *
 * @param iconPath  - SVG path string for the icon
 * @param iconSize  - icon size in dp
 * @param label     - text label below the icon
 * @param iconColor - icon tint color
 * @param textColor - text color
 * @param style     - optional overrides (gap, fontSize, fontStyle)
 */
@memo
export function IconTile(
    iconPath: string,
    iconSize: number,
    label: string,
    iconColor: Color,
    textColor: Color,
    style?: IconTileStyle
): void {
    const gap: number = style?.gap ?? 4
    const fontSize: number = style?.fontSize ?? 10
    const fontStyle: FontStyle | undefined = style?.fontStyle

    Column({
        color: Color.Transparent,
        sizePolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.Center,
        contentGap: gap,
    }) {
        IconByPathSVG(iconSize, iconPath, { foreground: iconColor })
        Text(label, { fontSize: fontSize, color: textColor, fontStyle: fontStyle })
    }
}

// ============================================================================
// RoundIconButton — circular button with centered icon
// ============================================================================

/** Style configuration for {@link RoundIconButton}. */
export interface RoundIconButtonStyle {
    /** Button view type. Default {@link ButtonViewType.Filled}. */
    // @SuppressWarnings("optional-interface-property")
    buttonView?: ButtonViewType
}

/**
 * A circular (equal-shape) button with a centered SVG icon.
 *
 * Eliminates the repetitive manual composition of a round {@link Button}
 * with `buttonCorners: Rounded`, `buttonShape: Equal`, and a centered
 * {@link IconByPathSVG}.
 *
 * Usage:
 * ```
 * RoundIconButton(38, 24, SvgIcons.Phone, Color.Blue, Color.White, handleClick)
 * RoundIconButton(52, 26, SvgIcons.Broom, Color.Green, Color.White, handleClean, { buttonView: ButtonViewType.Empty })
 * ```
 *
 * @param size      - button outer width/height in dp
 * @param iconSize  - icon size in dp
 * @param iconPath  - SVG path string for the icon
 * @param color     - button background color
 * @param iconColor - icon tint color
 * @param onClick   - click handler
 * @param style     - optional overrides (buttonView)
 */
@memo
export function RoundIconButton(
    size: number,
    iconSize: number,
    iconPath: string,
    color: Color,
    iconColor: Color,
    onClick: () => void,
    style?: RoundIconButtonStyle
): void {
    const buttonView: ButtonViewType = style?.buttonView ?? ButtonViewType.Filled

    Button({
        width: size,
        height: size,
        buttonCorners: ButtonCornersType.Rounded,
        buttonShape: ButtonShapeType.Equal,
        buttonView: buttonView,
        color: color,
        onClick: () => onClick(),
    }) {
        IconByPathSVG(iconSize, iconPath, { foreground: iconColor })
    }
}
