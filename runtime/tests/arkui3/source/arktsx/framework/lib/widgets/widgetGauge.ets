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
import { FontStyle } from "arktsx.graphics"
import { Column } from "../layout/flow"
import { ZStack } from "../layout/zstack"
import { SizePolicy } from "../layout/policy"
import { Alignment } from "../layout/alignment"
import { Color } from "../graphics/color"
import { Text } from "../components/text"
import { CircularProgress } from "../components/progressbar"
import { GAUGE_SIZE, GAUGE_STROKE, GAP_MICRO, FONT_BODY } from "./widgetConstants"

// ============================================================================
// CircularGaugeStyle
// ============================================================================

/** Style configuration for {@link CircularGauge}. */
export interface CircularGaugeStyle {
    /** Gauge diameter in dp. Default 64. */
    // @SuppressWarnings("optional-interface-property")
    indicatorSize?: number
    /** Stroke width in dp. Default 6. */
    // @SuppressWarnings("optional-interface-property")
    strokeWidth?: number
    /** Color of the progress arc. Default White. */
    // @SuppressWarnings("optional-interface-property")
    progressColor?: Color
    /** Color of the track circle. Default semi-transparent white. */
    // @SuppressWarnings("optional-interface-property")
    trackColor?: Color
    /** Font size for the label. Default 14. */
    // @SuppressWarnings("optional-interface-property")
    labelFontSize?: number
    /** Color for the label. Default White. */
    // @SuppressWarnings("optional-interface-property")
    labelColor?: Color
    /** Gap between the gauge and label. Default 2. */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
}

// ============================================================================
// CircularGauge — ring progress + centered label
// ============================================================================

/**
 * A circular progress indicator with a centered percentage/value label below.
 *
 * The most common gauge pattern across all widget types — used in memory cleanup,
 * battery saver, sleep monitoring, and activity widgets. Replaces the
 * repetitive manual composition of {@link CircularProgress} + {@link Text}.
 *
 * Usage:
 * ```
 * CircularGauge(72, "72%")
 * CircularGauge(20, "20%", { progressColor: Color.create(0xFF6B6B), labelColor: Color.create(0xFF6B6B) })
 * ```
 *
 * @param value  - progress value (0–100)
 * @param label  - text label displayed below the gauge
 * @param style  - optional style overrides
 */
@memo
export function CircularGauge(
    value: number,
    label: string,
    style?: CircularGaugeStyle
): void {
    const indicatorSize: number = style?.indicatorSize ?? GAUGE_SIZE
    const strokeWidth: number = style?.strokeWidth ?? GAUGE_STROKE
    const progressColor: Color = style?.progressColor ?? Color.White
    const trackColor: Color = style?.trackColor ?? Color.create(0x44FFFFFF)
    const labelFontSize: number = style?.labelFontSize ?? FONT_BODY
    const labelColor: Color = style?.labelColor ?? Color.White
    const gap: number = style?.gap ?? GAP_MICRO

    Column({
        color: Color.Transparent,
        sizePolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.Center,
        contentGap: gap,
    }) {
        CircularProgress(value, {
            indicatorSize: indicatorSize,
            strokeWidth: strokeWidth,
            trackColor: trackColor,
            progressColor: progressColor,
        })
        Text(label, {
            fontSize: labelFontSize,
            color: labelColor,
            fontStyle: FontStyle.BOLD,
        })
    }
}

// ============================================================================
// CircularGaugeCenterStyle
// ============================================================================

/** Style configuration for {@link CircularGaugeCenter}. */
export interface CircularGaugeCenterStyle {
    /** Gauge diameter in dp. Default 64. */
    // @SuppressWarnings("optional-interface-property")
    indicatorSize?: number
    /** Stroke width in dp. Default 6. */
    // @SuppressWarnings("optional-interface-property")
    strokeWidth?: number
    /** Color of the progress arc. Default White. */
    // @SuppressWarnings("optional-interface-property")
    progressColor?: Color
    /** Color of the track circle. Default semi-transparent white. */
    // @SuppressWarnings("optional-interface-property")
    trackColor?: Color
}

// ============================================================================
// CircularGaugeCenter — ring with centered content overlay
// ============================================================================

/**
 * A circular progress ring with arbitrary content overlaid in the center.
 *
 * Uses {@link ZStack} to layer the centered content on top of the
 * {@link CircularProgress} ring. The content can be text, an icon, or any
 * other component — it is automatically centered inside the gauge.
 *
 * Usage:
 * ```
 * // Percentage in the middle:
 * CircularGaugeCenter(72) {
 *     Text("72%", { fontSize: 14, color: Color.White, fontStyle: FontStyle.BOLD })
 * }
 *
 * // Icon in the middle:
 * CircularGaugeCenter(82, { progressColor: Color.create(0xF7CE00) }) {
 *     IconByPathSVG(20, SvgIcons.MoonSleep, { foreground: Color.White })
 * }
 * ```
 *
 * @param value   - progress value (0–100)
 * @param style   - optional gauge style overrides
 * @param content - content rendered centered inside the ring
 */
@memo
export function CircularGaugeCenter(
    value: number,
    style: CircularGaugeCenterStyle | undefined,
    @memo
    content: () => void
): void {
    const indicatorSize: number = style?.indicatorSize ?? GAUGE_SIZE
    const strokeWidth: number = style?.strokeWidth ?? GAUGE_STROKE
    const progressColor: Color = style?.progressColor ?? Color.White
    const trackColor: Color = style?.trackColor ?? Color.create(0x44FFFFFF)

    ZStack({
        color: Color.Transparent,
        width: indicatorSize,
        height: indicatorSize,
        alignment: Alignment.Center,
    }, () => {
        CircularProgress(value, {
            indicatorSize: indicatorSize,
            strokeWidth: strokeWidth,
            trackColor: trackColor,
            progressColor: progressColor,
        })
        content()
    })
}
