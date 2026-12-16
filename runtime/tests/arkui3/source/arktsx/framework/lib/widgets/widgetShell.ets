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
import { Column, OrientedFlowStyle } from "../layout"
import { SizePolicy } from "../layout/policy"
import { Color } from "../graphics/color"
import { RadialGradient } from "../graphics/gradients"
import { ThemeStyle } from "../theme/theme"
import {
    UseStyle,
    UseComponentInfo,
} from "../components/component"
import { GAP_WIDGET } from './widgetConstants'

// ============================================================================
// WidgetSize — widget dimension grid
// ============================================================================

/**
 * Predefined widget sizes matching phone Home Screen grid conventions.
 */
export enum WidgetSize {
    /** 1×1 cells — 86×86 dp (compact icon / single metric) */
    _1x1,
    /** 2×1 cells — 174×86 dp (narrow strip) */
    _2x1,
    /** 2×2 cells — 174×174 dp (standard square widget) */
    _2x2,
    /** 4×2 cells — 354×174 dp (wide strip) */
    _4x2,
    /** 4×4 cells — 354×354 dp (large dashboard) */
    _4x4,
}

// ============================================================================
// WidgetStyle — widget shell configuration
// ============================================================================

/**
 * Style configuration for {@link WidgetShell}.
 */
export interface WidgetStyle {
    /** Widget grid size. Defaults to _2x2 (174×174 dp). */
    // @SuppressWarnings("optional-interface-property")
    size?: WidgetSize
    /** Solid background color. Ignored if `gradient` is set. */
    // @SuppressWarnings("optional-interface-property")
    backgroundColor?: Color
    /** Radial gradient background. Takes precedence over `backgroundColor`. */
    // @SuppressWarnings("optional-interface-property")
    gradient?: RadialGradient
    /** Corner radius in dp. Defaults to 30. */
    // @SuppressWarnings("optional-interface-property")
    corners?: number
    /** Internal padding in dp (uniform on all sides). Defaults to 14. */
    // @SuppressWarnings("optional-interface-property")
    padding?: number
    /** Gap between child rows in dp. Defaults to 14. */
    // @SuppressWarnings("optional-interface-property")
    contentGap?: number
}

// ============================================================================
// WidgetContentStyle
// ============================================================================

/** Style for {@link WidgetContent}. */
export interface WidgetContentStyle {
    /** Gap between child elements in dp. Defaults to 14. */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
}

// ============================================================================
// WidgetShell — root widget shell
// ============================================================================

/**
 * Root container for a phone Home Screen widget.
 *
 * Usage:
 * ```
 * WidgetShell({ gradient: weatherGradient }) {
 *     Row2 { Text("31"); IconByPathSVG(48, SvgIcons.Sun, {}) }
 *     FooterRow { PhoneButton() }
 * }
 * ```
 */
@memo
export function WidgetShell(
    style: WidgetStyle | undefined,
    @memo
    content: () => void
): void {
    const sizeKey: string = widgetSizeToStyleKey(style?.size)
    const hasGradient: boolean = style?.gradient !== undefined

    Column(ThemeStyle('WidgetShell') as OrientedFlowStyle, () => {
        UseComponentInfo({ name: "WidgetShell" })
        UseStyle(ThemeStyle('WidgetShell', sizeKey))
        UseStyle({
            gradient: style?.gradient,
            color: hasGradient ? undefined : (style?.backgroundColor ?? Color.Transparent),
        })
        content()
    })
}

// ============================================================================
// WidgetContent — inner container with gap
// ============================================================================

/**
 * Inner content container for widget body content.
 *
 * A transparent {@link Column} with `contentGap` applied, without
 * the `contentGapStretched` behavior of the root shell.
 */
@memo
export function WidgetContent(
    style: WidgetContentStyle | undefined,
    @memo
    content: () => void
): void {
    const gap: number = style?.gap ?? GAP_WIDGET
    Column({
        contentGap: gap,
        contentGapStretched: false,
        heightPolicy: SizePolicy.Stretched,
        color: Color.Transparent,
    }, content)
}

// ============================================================================
// Internal helpers
// ============================================================================

/**
 * Maps a {@link WidgetSize} enum value to the corresponding inner-style key
 * in {@link widgetShellStyle}.
 */
function widgetSizeToStyleKey(size?: WidgetSize): string {
    switch (size ?? WidgetSize._2x2) {
        case WidgetSize._1x1: return "_1x1"
        case WidgetSize._2x1: return "_2x1"
        case WidgetSize._2x2: return "_2x2"
        case WidgetSize._4x2: return "_4x2"
        default: return "_4x4"
    }
}
