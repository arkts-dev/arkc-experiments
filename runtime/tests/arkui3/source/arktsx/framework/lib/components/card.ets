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
import { Point } from 'arktsx.graphics'
import { Container } from '../layout'
import { Color } from '../graphics/color'
import { roundedCorners } from '../graphics/corners'
import { stroke } from '../graphics/stroke'
import { indents } from '../layout/indents'
import { SizePolicy } from '../layout/policy'
import { Alignment } from '../layout'
import { Style } from './style'
import { UseComponentInfo, UseStyle } from './component'
import { ThemeStyle, AmbientTheme } from '../theme/theme'
import { Shadow, shadowBlur } from '../graphics/shadow'

export enum CardKind {
    Elevated,
    Filled,
    Outlined,
}

export interface CardStyle extends Style {
    /** Elevation level (1..5); derives an M3 shadow when [shadow] is unset. */
    // @SuppressWarnings("optional-interface-property")
    elevation?: int
    /** Card kind; consulted only where style and theme leave a field unset. */
    // @SuppressWarnings("optional-interface-property")
    kind?: CardKind
}

/** The M3 elevation ladder (1..5); blur shadows, since [shadow]() light is flat at these levels. */
function cardElevationShadow(level: int): Shadow {
    switch (level) {
        case 2:
            return shadowBlur(Point.create(0, 1), 2, Color.Black.withAlpha(77), 0)
                .shadow(shadowBlur(Point.create(0, 2), 6, Color.Black.withAlpha(38), 2))
        case 3:
            return shadowBlur(Point.create(0, 1), 3, Color.Black.withAlpha(77), 0)
                .shadow(shadowBlur(Point.create(0, 4), 8, Color.Black.withAlpha(38), 3))
        case 4:
            return shadowBlur(Point.create(0, 2), 3, Color.Black.withAlpha(77), 0)
                .shadow(shadowBlur(Point.create(0, 6), 10, Color.Black.withAlpha(38), 4))
        case 5:
            return shadowBlur(Point.create(0, 4), 4, Color.Black.withAlpha(77), 0)
                .shadow(shadowBlur(Point.create(0, 8), 12, Color.Black.withAlpha(38), 6))
        default:
            return shadowBlur(Point.create(0, 1), 2, Color.Black.withAlpha(77), 0)
                .shadow(shadowBlur(Point.create(0, 1), 3, Color.Black.withAlpha(38), 1))
    }
}

@memo
export function Card(
    style?: CardStyle,
    @memo
    content?: () => void
): void {
    const themeCard = ThemeStyle("Card")
    const colors = AmbientTheme().colors
    const kind = style?.kind ?? CardKind.Filled
    const elevation = style?.elevation

    // M3 surface rungs: elevated sits on surface-container-low (`background.surface`),
    // filled on surface-container-highest, outlined on the plain surface
    // (`background.primary`). A non-M3 theme leaves the tonal rungs undefined, so
    // the filled card falls back to the plain surface.
    const kindFill = kind === CardKind.Elevated
        ? colors.background.surface
        : kind === CardKind.Outlined
            ? colors.background.primary
            : colors.background.surfaceContainerHighest ?? colors.background.surface
    const kindStroke = kind === CardKind.Outlined
        ? stroke(1, colors.accent.outlineVariant)
        : undefined
    const kindShadow = kind === CardKind.Elevated ? cardElevationShadow(1) : undefined

    Container({
        backgroundColor: style?.backgroundColor ?? themeCard.backgroundColor ?? kindFill,
        corners: style?.corners ?? themeCard.corners ?? roundedCorners(12),
        padding: style?.padding ?? themeCard.padding ?? indents(16),
        stroke: style?.stroke ?? themeCard.stroke ?? kindStroke,
        width: style?.width ?? themeCard.width,
        height: style?.height ?? themeCard.height,
        alignment: style?.alignment ?? themeCard.alignment ?? Alignment.Center,
        widthPolicy: style?.widthPolicy ?? themeCard.widthPolicy ?? SizePolicy.Wrapped,
        heightPolicy: style?.heightPolicy ?? themeCard.heightPolicy ?? SizePolicy.Wrapped,
        shadow: style?.shadow
            ?? (elevation !== undefined ? cardElevationShadow(elevation) : themeCard.shadow)
            ?? kindShadow,
        foreground: style?.foreground ?? themeCard.foreground,
    }) {
        UseComponentInfo({ name: "Card" })
        UseStyle(themeCard)
        // @SuppressWarnings("implicit-truthiness")
        if (style) UseStyle(style)
        content?.()
    }
}
