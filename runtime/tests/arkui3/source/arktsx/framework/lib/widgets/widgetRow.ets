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
import { Row } from "../layout/flow"
import { Container } from "../layout/box"
import { SizePolicy } from "../layout/policy"
import { HorizontalAlignment } from "../layout/alignment"
import { Color } from "../graphics/color"

// ============================================================================
// Constants
// ============================================================================

const DEFAULT_ROW_GAP: number = 14

// ============================================================================
// WidgetRowStyle
// ============================================================================

/** Common style configuration for widget row primitives. */
export interface WidgetRowStyle {
    /** Gap between child elements in dp. Defaults to 14. */
    // @SuppressWarnings("optional-interface-property")
    gap?: number
}

// ============================================================================
// Row1 — left-aligned content
// ============================================================================

/**
 * A full-width row with left-aligned content.
 * Children flow left-to-right with a fixed gap. No space-between stretching.
 */
@memo
export function Row1(
    style: WidgetRowStyle | undefined,
    @memo
    content: () => void
): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGapStretched: false,
        contentGap: style?.gap ?? DEFAULT_ROW_GAP,
        color: Color.Transparent,
    }, content)
}

// ============================================================================
// Row2 — space-between (left + right)
// ============================================================================

/**
 * A full-width row with two elements pushed to opposite edges.
 * Uses `contentGapStretched: true` for space-between layout.
 */
@memo
export function Row2(
    style: WidgetRowStyle | undefined,
    @memo
    content: () => void
): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGapStretched: true,
        contentGap: style?.gap ?? DEFAULT_ROW_GAP,
        color: Color.Transparent,
    }, content)
}

// ============================================================================
// Row3 — three equally-distributed elements
// ============================================================================

/**
 * A full-width row with three elements distributed evenly.
 * Uses `contentGapStretched: true` with center alignment.
 */
@memo
export function Row3(
    style: WidgetRowStyle | undefined,
    @memo
    content: () => void
): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        contentGapStretched: true,
        contentGap: style?.gap ?? DEFAULT_ROW_GAP,
        color: Color.Transparent,
    }, content)
}

// ============================================================================
// TitleRow — centered title
// ============================================================================

/**
 * A full-width row with center-aligned content.
 * Use for widget titles, section headers, or any centered text.
 */
@memo
export function TitleRow(
    style: WidgetRowStyle | undefined,
    @memo
    content: () => void
): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        contentGap: style?.gap ?? DEFAULT_ROW_GAP,
        color: Color.Transparent,
    }, content)
}

// ============================================================================
// FooterRow — bottom-aligned footer
// ============================================================================

/**
 * A footer row that sticks to the bottom of a {@link WidgetShell}.
 * Relies on the root shell's `contentGapStretched: true`.
 */
@memo
export function FooterRow(
    style: WidgetRowStyle | undefined,
    @memo
    content: () => void
): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        contentGap: style?.gap ?? DEFAULT_ROW_GAP,
        color: Color.Transparent,
    }, content)
}

// ============================================================================
// SplitRow — two equal halves
// ============================================================================

/**
 * A row divided into two equal-width halves.
 * Each half uses `flowWeight: 1` + `SizePolicy.Stretched` for 50/50 split.
 */
@memo
export function SplitRow(
    style: WidgetRowStyle | undefined,
    @memo
    left: () => void,
    @memo
    right: () => void
): void {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: style?.gap ?? DEFAULT_ROW_GAP,
        color: Color.Transparent,
    }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            flowWeight: 1,
            color: Color.Transparent,
        }, left)
        Container({
            widthPolicy: SizePolicy.Stretched,
            flowWeight: 1,
            color: Color.Transparent,
        }, right)
    }
}

// ============================================================================
// SplitRowSimple — SplitRow with default style
// ============================================================================

/**
 * Convenience alias for {@link SplitRow} with default gap.
 *
 * Equivalent to `SplitRow(undefined, left, right)`.
 *
 * Usage:
 * ```
 * SplitRowSimple { Text("AAPL"); Text("$198") } right: { Text("GOOGL"); Text("$142") }
 * ```
 */
@memo
export function SplitRowSimple(
    @memo
    left: () => void,
    @memo
    right: () => void
): void {
    SplitRow(undefined, left, right)
}
