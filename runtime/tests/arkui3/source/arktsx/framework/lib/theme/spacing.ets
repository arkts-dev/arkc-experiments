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

/**
 * Spacing utility — convenience functions for consistent spacing.
 *
 * Use these instead of arbitrary magic numbers in application code.
 * All values are multiples of the base 4dp unit, matching the theme's Spacing tokens:
 *   xs = 2dp (0.5), sm = 4dp (1), md = 8dp (2), lg = 10dp (2.5), xl = 12dp (3), xxl = 18dp (4.5)
 *
 * Example:
 *   spacing(2)       // 2 * 4dp = 8dp (standard gutter)
 *   padding(2)       // indents(8) — uniform 8dp padding
 *   paddingHV(2, 1)  // indents(8, 4) — horizontal 8dp, vertical 4dp
 */

import { Indents, indents } from "../layout/indents"

/**
 * Base spacing unit in dp. All spacing values are multiples of this.
 *   spacing(1) = 4dp, spacing(2) = 8dp, spacing(0.5) = 2dp.
 */
export const SPACING_UNIT: number = 4

/**
 * Returns n multiples of the base spacing unit (4dp).
 */
export function spacing(count: number): number {
    return count * SPACING_UNIT
}

/**
 * Uniform padding of `count` spacing units on all sides.
 *   padding(2) => indents(8, 8, 8, 8)
 */
export function paddingAll(count: number): Indents {
    const v = spacing(count)
    return indents(v, v, v, v)
}

/**
 * Horizontal + vertical padding.
 *   paddingHV(2, 1) => indents(8, 4, 8, 4)
 */
export function paddingHV(horizontal: number, vertical: number): Indents {
    return indents(spacing(horizontal), spacing(vertical))
}

/**
 * Per-side padding in spacing units: (start, top, end, bottom).
 *   paddingLTRB(2, 1, 2, 1) => indents(8, 4, 8, 4)
 */
export function paddingLTRB(start: number, top: number, end: number, bottom: number): Indents {
    return indents(spacing(start), spacing(top), spacing(end), spacing(bottom))
}
