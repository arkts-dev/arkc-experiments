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
import { Component, UseComponentInfo, UseStyle } from './component'
import { Style } from './style'
import { Color } from '../graphics/color'
import { UseBoxLayout } from "../layout/box"
import { Indents, indents } from '../layout/indents'
import { SizePolicy } from '../layout/policy'
import { ThemeStyle } from '../theme/theme'

/**
 * Orientation axis for {@link Divider} components.
 * Determines whether a divider renders
 * as a horizontal line or a vertical line.
 * @see DividerStyle
 */
export enum DividerAxis {
    /** Horizontal divider line to separate vertically stacked content. */
    Horizontal,
    /** Vertical divider line to separate horizontally stacked content. */
    Vertical,
}

/**
 * Style configuration for {@link Divider} components.
 * It extends {@link Style} with divider-specific properties
 * for orientation and line thickness.
 * @see DividerAxis
 */
export interface DividerStyle extends Style {
    /**
     * Divider orientation axis controls
     * whether divider renders horizontally or vertically.
     */
    // @SuppressWarnings("optional-interface-property")
    axis?: DividerAxis
    /**
     * Line thickness in device-independent pixels (1, by default).
     * It affects visual weight of the divider line.
     */
    // @SuppressWarnings("optional-interface-property")
    lineWidth?: number
}

/**
 * Divider component for visual separation of content.
 * It renders a simple line that can be oriented horizontally or vertically.
 * The component supports custom line thickness
 * and integrates with theme styling for consistent appearance.
 * It automatically applies appropriate padding based on orientation.
 * @param style - optional style configuration
 * @see DividerAxis
 * @see DividerStyle
 */
@memo
export function Divider(style?: DividerStyle): void {
    Component({ sizePolicy: SizePolicy.Wrapped }) {
        UseBoxLayout()
        UseComponentInfo({ name: 'Divider' })
        UseOuterStyle(style?.padding ?? ThemeStyle('Divider')?.padding, style?.axis)
        Component({ sizePolicy: SizePolicy.Stretched, color: Color.Gray }) {
            UseStyle(ThemeStyle('Divider'))
            UseStyle(style)
            UseInnerStyle(style?.lineWidth ?? 1, style?.axis)
        }
    }
}

@memo
function UseInnerStyle(lineWidth: number, axis?: DividerAxis) {
    if (axis === DividerAxis.Vertical) {
        UseStyle({
            width: lineWidth,
            padding: Indents.Zero, // to override outer padding
        })
    } else {
        UseStyle({
            height: lineWidth,
            padding: Indents.Zero, // to override outer padding
        })
    }
}

@memo
function UseOuterStyle(padding?: Indents, axis?: DividerAxis) {
    UseStyle({
        padding: padding ?? (axis === DividerAxis.Vertical ? indents(4, 8) : indents(4, 8)),
    })
}
