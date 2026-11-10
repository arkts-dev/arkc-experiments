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
import { Pair } from "arktsx.graphics"
import {
    Theme,
    ThemeDescription,
    withTheme,
    StyleMaker,
    StyleBuilder,
} from "../theme/theme"
import { ThemeSpacing, ThemePadding } from "../theme/borders"
import { Typography } from "../theme/typography"
import { Shapes } from "../theme/shapes"
import { indents, SizePolicy, OrientedFlowStyle } from "../layout"
import { Color } from "../graphics/color"
import { RadialGradient, RoundedCorners } from "../graphics"
import { Style } from "../components/style"
import {
    WIDGET_CELL_SIZE,
    WIDGET_CELL_GAP,
    WIDGET_PADDING,
    WIDGET_CORNERS,
    GAP_WIDGET
} from "./widgetConstants"

// ============================================================================
// Style makers
// ============================================================================

function widgetButtonStyle(description: ThemeDescription, _dark: boolean): Style {
    return {
        innerStyles: new Map<string, Style>()
        .set("Rectangle", {
            widthPolicy: SizePolicy.Wrapped,
            padding: indents(10, 4),
        })
        .set("Equal", {})
        .set("Small", { width: 24, height: 24 })
        .set("Large", { width: 52, height: 52 })
        .set("Filled", {
            corners: Shapes.toBorder(description.shapes.large),
        })
        .set("Rounded", {
            corners: Shapes.toBorder(description.shapes.large),
        })
        .set("FilledHovered", {})
        .set("FilledPressed", {})
        .set("FilledDisabled", {})
        .set("Outlined", {
            corners: Shapes.toBorder(description.shapes.large),
        })
        .set("OutlinedHovered", {})
        .set("OutlinedPressed", {})
        .set("OutlinedDisabled", {})
        .set("Empty", {
            corners: Shapes.toBorder(description.shapes.large),
        })
        .set("EmptyHovered", {})
        .set("EmptyPressed", {})
        .set("EmptyDisabled", {})
        .set("Text", {})
        .set("primary", {})
        .set("borderless", {})
        .set("default", {})
    } as Style
}

/**
 * Theme style maker for WidgetShell.
 *
 * The base style holds structural defaults (padding, corners, size policy).
 * innerStyles keyed by grid size name provide the pixel dimensions for each
 * of the five widget grid sizes.
 *
 * Flow-specific properties (contentGap, contentGapStretched) are applied
 * directly in WidgetShell since they live on OrientedFlowStyle, not Style.
 */
function widgetShellStyle(_description: ThemeDescription, _dark: boolean): Style {
    const style: OrientedFlowStyle = {
        contentGap: GAP_WIDGET,
        contentGapStretched: true,
        sizePolicy: SizePolicy.Fixed,
        padding: indents(WIDGET_PADDING),
        corners: RoundedCorners.dp(WIDGET_CORNERS),
        innerStyles: new Map<string, Style>()
            .set("_1x1", { width: WIDGET_CELL_SIZE, height: WIDGET_CELL_SIZE })
            .set("_2x1", { width: 2 * WIDGET_CELL_SIZE + WIDGET_CELL_GAP, height: WIDGET_CELL_SIZE })
            .set("_2x2", { width: 2 * WIDGET_CELL_SIZE + WIDGET_CELL_GAP, height: 2 * WIDGET_CELL_SIZE + WIDGET_CELL_GAP })
            .set("_4x2", { width: 4 * WIDGET_CELL_SIZE + 3 * WIDGET_CELL_GAP, height: 2 * WIDGET_CELL_SIZE + WIDGET_CELL_GAP })
            .set("_4x4", { width: 4 * WIDGET_CELL_SIZE + 3 * WIDGET_CELL_GAP, height: 4 * WIDGET_CELL_SIZE + 3 * WIDGET_CELL_GAP })
    }

    return style
}

// ============================================================================
// Pre-built theme
// ============================================================================

const WIDGET_STYLE_BUILDERS: Array<StyleBuilder> = [
    Pair.create<string, StyleMaker>("Button", widgetButtonStyle),
    Pair.create<string, StyleMaker>("WidgetShell", widgetShellStyle),
]

export const WidgetThemeInstance: Theme = new Theme(
    new ThemeDescription(),
    false,
    WIDGET_STYLE_BUILDERS,
)

// ============================================================================
// widgetGradient — shared radial gradient helper
// ============================================================================

/**
 * Creates a centered radial gradient from an array of colors.
 * Uses default parameters matching the common widget gradient pattern:
 * centered at 50%/50% with radius 50% and a [0, 1] color stop range.
 */
export function widgetGradient(colors: Color[]): RadialGradient {
    return RadialGradient.makeFromOptions({
        xPct: 50, yPct: 50, rPct: 50,
        colorStops: [0, 1],
        colors: colors,
    })
}

// ============================================================================
// withWidgetTheme
// ============================================================================

@memo
export function withWidgetTheme(
    @memo
    content: () => void
): void {
    withTheme(WidgetThemeInstance, content)
}
