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

// ============================================================================
// Widget size constants
// ============================================================================

/** Base grid cell size in dp for widget dimension calculations. */
export const WIDGET_CELL_SIZE: number = 86

/** Gap between widget cells in a multi-cell layout. */
export const WIDGET_CELL_GAP: number = 8

/** Standard 2x2 widget width/height in dp. */
export const WIDGET_2x2_SIZE: number = 174

// ============================================================================
// Padding constants
// ============================================================================

/** Standard internal padding for widget cards (uniform, all sides). */
export const WIDGET_PADDING: number = 14

/** Smaller padding variant for compact widgets. */
export const WIDGET_PADDING_COMPACT: number = 8

// ============================================================================
// Corner radius constants
// ============================================================================

/** Standard corner radius for widget cards (dp). */
export const WIDGET_CORNERS: number = 30

/** Small corner radius for inner containers, buttons, icons (dp). */
export const WIDGET_CORNERS_SMALL: number = 12

/** Extra-small corner radius for chips, badges, progress bars (dp). */
export const WIDGET_CORNERS_XSMALL: number = 6

// ============================================================================
// Gap (spacing) constants
// ============================================================================

/**
 * Tight gap (4dp) — for tightly coupled elements within one logical group.
 *
 * Example: icon + text in a status row, two related labels.
 */
export const GAP_TIGHT: number = 4

/**
 * Normal gap (10dp) — default spacing between logical blocks.
 *
 * Example: between a title row and the content below, between list items.
 */
export const GAP_NORMAL: number = 10

/**
 * Loose gap (20dp) — major section separation before a footer or after large content.
 *
 * Example: gap between main content area and the footer action row.
 */
export const GAP_LOOSE: number = 20

/**
 * Widget content gap (14dp) — standard gap between direct children of widget root.
 */
export const GAP_WIDGET: number = 14

/**
 * Micro gap (2dp) — for extremely tight element pairs.
 *
 * Example: CircularProgress and its percentage label.
 */
export const GAP_MICRO: number = 2

// ============================================================================
// Typography size constants
// ============================================================================

/** Large hero value font size (temperature, countdown, percentage). */
export const FONT_HERO: number = 48

/** Medium-large display value font size. */
export const FONT_DISPLAY: number = 28

/** Large section title font size. */
export const FONT_TITLE_LARGE: number = 24

/** Body/heading font size. */
export const FONT_HEADING: number = 18

/** Default body text font size. */
export const FONT_BODY: number = 14

/** Small body / secondary text font size. */
export const FONT_SMALL: number = 12

/** Caption / label font size. */
export const FONT_CAPTION: number = 10

/** Tiny label font size (badges, chips). */
export const FONT_TINY: number = 8

// ============================================================================
// Icon size constants
// ============================================================================

/** Large hero icon (weather sun, etc.). */
export const ICON_HERO: number = 48

/** Medium display icon. */
export const ICON_MEDIUM: number = 24

/** Standard small icon for rows and labels. */
export const ICON_SMALL: number = 16

/** Tiny icon for status indicators. */
export const ICON_TINY: number = 12

// ============================================================================
// Gauge constants
// ============================================================================

/** Default circular gauge indicator size. */
export const GAUGE_SIZE: number = 64

/** Default circular gauge stroke width. */
export const GAUGE_STROKE: number = 6

// ============================================================================
// Progress bar constants
// ============================================================================

/** Default progress bar height. */
export const PROGRESS_BAR_HEIGHT: number = 4

/** Thick progress bar height. */
export const PROGRESS_BAR_HEIGHT_THICK: number = 6

/** Default progress bar corner radius. */
export const PROGRESS_BAR_CORNERS: number = 2
