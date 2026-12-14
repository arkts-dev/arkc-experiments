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

/**
 * Semantic haptic scene — what kind of interaction happened.
 *
 * Components declare their haptic intent via a scene enum value.
 * The HapticCenter translates it into hardware calls via the policy registry.
 *
 * This is the single source of truth for haptic semantics in the framework.
 * Adding a new scene here makes it available to all components immediately;
 * the interaction designer tunes the policy table without touching component code.
 *
 * Intensity tiers follow the 4-level layering from the haptic design doc:
 *   Light  — tap confirmation, toggle, scroll tick, slider detent
 *   Medium — submit success, drag reorder, edit mode, pull-to-refresh
 *   Heavy  — danger confirm, error alert, long-press, over-scroll boundary
 */
export enum HapticScene {
  // ── Light ─────────────────────────────────────────────────────────────
  /** Primary button click, default tap. */
  TAP_PRIMARY = 'tap_primary',
  /** Secondary / ghost / subtle button. */
  TAP_SECONDARY = 'tap_secondary',
  /** Checkbox, radio, toggle, tab switch. */
  SELECTION_CHANGED = 'selection_changed',
  /** Slider snapped to a tick mark. */
  SLIDER_DETENT = 'slider_detent',
  /** List scroll edge or snap point. */
  SCROLL_TICK = 'scroll_tick',
  /** Finished a swipe, drag, or pinch gesture. Compose: GestureEnd. */
  GESTURE_END = 'gesture_end',
  /** Selection/insertion handle moved in text field. Compose: TextHandleMove. */
  TEXT_HANDLE_MOVE = 'text_handle_move',
  /** Stepper or slider incremented past a threshold. SwiftUI: increase. */
  VALUE_INCREASE = 'value_increase',
  /** Stepper or slider decremented past a threshold. SwiftUI: decrease. */
  VALUE_DECREASE = 'value_decrease',

  // ── Medium ────────────────────────────────────────────────────────────
  /** Form submitted, action completed successfully. */
  SUBMIT_SUCCESS = 'submit_success',
  /** Drag-and-drop item snapped into target position. */
  DRAG_REORDER = 'drag_reorder',
  /** Entering inline editing / text selection mode. */
  ENTER_EDIT_MODE = 'enter_edit_mode',
  /** Pull-to-refresh threshold reached. */
  PULL_TO_REFRESH = 'pull_to_refresh',
  /** Right-click or long-press context menu appeared. Compose: ContextClick. */
  CONTEXT_CLICK = 'context_click',

  // ── Heavy ─────────────────────────────────────────────────────────────
  /** Delete, reset, or other irreversible destructive action. */
  DANGER_CONFIRM = 'danger_confirm',
  /** Operation / submission failed. */
  SUBMIT_FAILED = 'submit_failed',
  /** Scrolled past boundary (over-scroll / rubber-band). */
  GESTURE_BOUNDARY = 'gesture_boundary',
  /** Long-press recognized — immediate "ice-breaker" before context menu appears. */
  LONG_PRESS_RECOGNIZED = 'long_press_recognized',
  /** Modal error dialog appeared. */
  ERROR_ALERT = 'error_alert',
}

export enum HapticStrength {
    Light = "light",
    Medium = "medium",
    Heavy = "heavy",
}

/**
 * Describes a haptic intent emitted by a component.
 *
 * The `important` flag bypasses mute suppression for danger and error scenes.
 * Only set this for scenes where missing the haptic would cause user harm
 * (e.g., DANGER_CONFIRM, ERROR_ALERT).
 */
export interface HapticIntent {
  scene: HapticScene
  /** Derived from the scene's policy; explicit overrides are rare. */
  strength: HapticStrength
  /** When true, bypass mute-mode suppression. Danger/error only. */
  important: boolean
}

/**
 * Build a HapticIntent from a scene with sensible defaults.
 * The strength and important flag are derived from the policy table.
 */
// Precomputed intent table — avoids allocating a new HapticIntent for
// each call to intentFor(), which fires on every haptic trigger.
const INTENT_MAP: Map<HapticScene, HapticIntent> = new Map<HapticScene, HapticIntent>([
  [HapticScene.TAP_PRIMARY,        { scene: HapticScene.TAP_PRIMARY,        strength: HapticStrength.Light,  important: false }],
  [HapticScene.TAP_SECONDARY,      { scene: HapticScene.TAP_SECONDARY,      strength: HapticStrength.Light,  important: false }],
  [HapticScene.SELECTION_CHANGED,  { scene: HapticScene.SELECTION_CHANGED,  strength: HapticStrength.Light,  important: false }],
  [HapticScene.SLIDER_DETENT,      { scene: HapticScene.SLIDER_DETENT,      strength: HapticStrength.Light,  important: false }],
  [HapticScene.SCROLL_TICK,        { scene: HapticScene.SCROLL_TICK,        strength: HapticStrength.Light,  important: false }],
  [HapticScene.GESTURE_END,        { scene: HapticScene.GESTURE_END,        strength: HapticStrength.Light,  important: false }],
  [HapticScene.TEXT_HANDLE_MOVE,   { scene: HapticScene.TEXT_HANDLE_MOVE,   strength: HapticStrength.Light,  important: false }],
  [HapticScene.VALUE_INCREASE,     { scene: HapticScene.VALUE_INCREASE,     strength: HapticStrength.Light,  important: false }],
  [HapticScene.VALUE_DECREASE,     { scene: HapticScene.VALUE_DECREASE,     strength: HapticStrength.Light,  important: false }],
  [HapticScene.SUBMIT_SUCCESS,     { scene: HapticScene.SUBMIT_SUCCESS,     strength: HapticStrength.Medium, important: false }],
  [HapticScene.DRAG_REORDER,       { scene: HapticScene.DRAG_REORDER,       strength: HapticStrength.Medium, important: false }],
  [HapticScene.ENTER_EDIT_MODE,    { scene: HapticScene.ENTER_EDIT_MODE,    strength: HapticStrength.Medium, important: false }],
  [HapticScene.PULL_TO_REFRESH,    { scene: HapticScene.PULL_TO_REFRESH,    strength: HapticStrength.Medium, important: false }],
  [HapticScene.CONTEXT_CLICK,      { scene: HapticScene.CONTEXT_CLICK,      strength: HapticStrength.Medium, important: false }],
  [HapticScene.DANGER_CONFIRM,     { scene: HapticScene.DANGER_CONFIRM,     strength: HapticStrength.Heavy,  important: true  }],
  [HapticScene.SUBMIT_FAILED,      { scene: HapticScene.SUBMIT_FAILED,      strength: HapticStrength.Heavy,  important: false }],
  [HapticScene.GESTURE_BOUNDARY,   { scene: HapticScene.GESTURE_BOUNDARY,   strength: HapticStrength.Heavy,  important: false }],
  [HapticScene.LONG_PRESS_RECOGNIZED, { scene: HapticScene.LONG_PRESS_RECOGNIZED, strength: HapticStrength.Heavy, important: false }],
  [HapticScene.ERROR_ALERT,        { scene: HapticScene.ERROR_ALERT,        strength: HapticStrength.Heavy,  important: true  }],
])

/**
 * Return a precomputed HapticIntent for the given scene.
 * The intent is looked up from the static INTENT_MAP; unknown scenes
 * fall back to a light-tap default.
 */
export function intentFor(scene: HapticScene): HapticIntent {
  return INTENT_MAP.get(scene) ?? ({ scene, strength: HapticStrength.Light, important: false } as HapticIntent)
}
