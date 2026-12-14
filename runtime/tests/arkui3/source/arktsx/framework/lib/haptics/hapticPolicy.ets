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

import { HapticScene } from "./hapticScene"

export enum HapticUsage {
    Touch = "touch",
    PhysicalFeedback = "physicalFeedback",
}

/**
 * Policy for one HapticScene — maps a semantic scene to concrete vibration
 * parameters, throttle interval, and mute/power-save behavior.
 *
 * The registry is a data table, not imperative code. Interaction designers
 * tune values here without touching component internals.
 */
export interface HapticPolicy {
  /** The scene this policy applies to. */
  scene: HapticScene

  /**
   * OHOS HapticFeedback preset effect ID (e.g. 'haptic.effect.soft').
   * When the native backend supports presets, this is preferred over raw duration.
   * On non-OHOS platforms, falls back to a duration-based approximation.
   */
  effectId: string

  /** Preset intensity 1–100 (OHOS) or amplitude 0.0–1.0 (other platforms). */
  intensity: int

  /**
   * OHOS VibrateAttribute.usage:
   *   'touch'            — short UI pulses (tap, scroll, slider)
   *   'physicalFeedback' — notification-class (success, warning, error, alarm)
   */
  usage: HapticUsage

  /** Minimum interval between triggers for this scene (ms). Prevents "machine-gun" haptics. */
  minIntervalMs: int

  /** When true, this haptic still fires when the device is in silent/vibrate mode. */
  allowWhenMuted: boolean

  /** When true, this haptic still fires in power-saving mode. */
  allowInPowerSave: boolean

  /** Intensity value when overall strength is 'light'. */
  intensityLight: int

  /** Intensity value when overall strength is 'medium'. */
  intensityMedium: int

  /** Intensity value when overall strength is 'heavy'. */
  intensityHeavy: int
}

/**
 * Registry mapping HapticScene → HapticPolicy.
 *
 * The default policy table is populated for all scenes defined in HapticScene.
 * Applications can override policies with custom values via register() / merge().
 */
export class HapticPolicyRegistry {
  private policies: Map<HapticScene, HapticPolicy> = new Map<HapticScene, HapticPolicy>(DEFAULT_POLICIES)

  /** Look up the policy for a scene. Returns the default if not overridden. */
  get(scene: HapticScene): HapticPolicy {
    return this.policies.get(scene) ?? DEFAULT_POLICY_FALLBACK
  }

  /** Override a single scene's policy. */
  register(policy: HapticPolicy): void {
    this.policies.set(policy.scene, policy)
  }

  /**
   * Merge partial overrides for multiple scenes at once.
   * Each entry in the array provides a scene and the policy fields to override.
   */
  merge(overrides: HapticPolicy[]): void {
    for (let i = 0; i < overrides.length; i++) {
      this.register(overrides[i])
    }
  }
}

// ── Default policy table ─────────────────────────────────────────────────

const DEFAULT_POLICY_FALLBACK: HapticPolicy = {
  scene: HapticScene.TAP_PRIMARY,
  effectId: 'haptic.effect.soft',
  intensity: 50,
  usage: HapticUsage.Touch,
  minIntervalMs: 80,
  allowWhenMuted: true,
  allowInPowerSave: true,
  intensityLight: 30,
  intensityMedium: 50,
  intensityHeavy: 70,
}

const DEFAULT_POLICIES: [HapticScene, HapticPolicy][] = [
  // ── Light scenes ─────────────────────────────────────────────────────
  [HapticScene.TAP_PRIMARY, {
    scene: HapticScene.TAP_PRIMARY,
    effectId: 'haptic.effect.soft',
    intensity: 50, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 30, intensityMedium: 50, intensityHeavy: 70,
  }],
  [HapticScene.TAP_SECONDARY, {
    scene: HapticScene.TAP_SECONDARY,
    effectId: 'haptic.effect.soft',
    intensity: 30, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 20, intensityMedium: 30, intensityHeavy: 50,
  }],
  [HapticScene.SELECTION_CHANGED, {
    scene: HapticScene.SELECTION_CHANGED,
    effectId: 'haptic.effect.clock_timer',
    intensity: 35, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 20, intensityMedium: 35, intensityHeavy: 55,
  }],
  [HapticScene.SLIDER_DETENT, {
    scene: HapticScene.SLIDER_DETENT,
    effectId: 'haptic.effect.clock_timer',
    intensity: 40, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 25, intensityMedium: 40, intensityHeavy: 60,
  }],
  [HapticScene.SCROLL_TICK, {
    scene: HapticScene.SCROLL_TICK,
    effectId: 'haptic.effect.clock_timer',
    intensity: 25, usage: HapticUsage.Touch,
    minIntervalMs: 120, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 15, intensityMedium: 25, intensityHeavy: 40,
  }],
  [HapticScene.GESTURE_END, {
    scene: HapticScene.GESTURE_END,
    effectId: 'haptic.effect.soft',
    intensity: 30, usage: HapticUsage.Touch,
    minIntervalMs: 200, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 20, intensityMedium: 30, intensityHeavy: 50,
  }],
  [HapticScene.TEXT_HANDLE_MOVE, {
    scene: HapticScene.TEXT_HANDLE_MOVE,
    effectId: 'haptic.effect.clock_timer',
    intensity: 20, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 12, intensityMedium: 20, intensityHeavy: 35,
  }],
  [HapticScene.VALUE_INCREASE, {
    scene: HapticScene.VALUE_INCREASE,
    effectId: 'haptic.effect.clock_timer',
    intensity: 25, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 15, intensityMedium: 25, intensityHeavy: 40,
  }],
  [HapticScene.VALUE_DECREASE, {
    scene: HapticScene.VALUE_DECREASE,
    effectId: 'haptic.effect.clock_timer',
    intensity: 25, usage: HapticUsage.Touch,
    minIntervalMs: 80, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 15, intensityMedium: 25, intensityHeavy: 40,
  }],

  // ── Medium scenes ────────────────────────────────────────────────────
  [HapticScene.SUBMIT_SUCCESS, {
    scene: HapticScene.SUBMIT_SUCCESS,
    effectId: 'haptic.effect.notice_success',
    intensity: 60, usage: HapticUsage.PhysicalFeedback,
    minIntervalMs: 400, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 40, intensityMedium: 60, intensityHeavy: 80,
  }],
  [HapticScene.DRAG_REORDER, {
    scene: HapticScene.DRAG_REORDER,
    effectId: 'haptic.effect.clock_timer',
    intensity: 40, usage: HapticUsage.Touch,
    minIntervalMs: 120, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 20, intensityMedium: 40, intensityHeavy: 60,
  }],
  [HapticScene.ENTER_EDIT_MODE, {
    scene: HapticScene.ENTER_EDIT_MODE,
    effectId: 'haptic.effect.soft',
    intensity: 45, usage: HapticUsage.Touch,
    minIntervalMs: 200, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 30, intensityMedium: 45, intensityHeavy: 65,
  }],
  [HapticScene.PULL_TO_REFRESH, {
    scene: HapticScene.PULL_TO_REFRESH,
    effectId: 'haptic.effect.notice_success',
    intensity: 55, usage: HapticUsage.PhysicalFeedback,
    minIntervalMs: 500, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 35, intensityMedium: 55, intensityHeavy: 75,
  }],
  [HapticScene.CONTEXT_CLICK, {
    scene: HapticScene.CONTEXT_CLICK,
    effectId: 'haptic.effect.soft',
    intensity: 45, usage: HapticUsage.Touch,
    minIntervalMs: 300, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 30, intensityMedium: 45, intensityHeavy: 65,
  }],

  // ── Heavy scenes ─────────────────────────────────────────────────────
  [HapticScene.DANGER_CONFIRM, {
    scene: HapticScene.DANGER_CONFIRM,
    effectId: 'haptic.effect.notice_warning',
    intensity: 80, usage: HapticUsage.PhysicalFeedback,
    minIntervalMs: 800, allowWhenMuted: false, allowInPowerSave: true,
    intensityLight: 60, intensityMedium: 80, intensityHeavy: 100,
  }],
  [HapticScene.SUBMIT_FAILED, {
    scene: HapticScene.SUBMIT_FAILED,
    effectId: 'haptic.effect.notice_failure',
    intensity: 75, usage: HapticUsage.PhysicalFeedback,
    minIntervalMs: 600, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 55, intensityMedium: 75, intensityHeavy: 95,
  }],
  [HapticScene.GESTURE_BOUNDARY, {
    scene: HapticScene.GESTURE_BOUNDARY,
    effectId: 'haptic.effect.hard',
    intensity: 65, usage: HapticUsage.Touch,
    minIntervalMs: 300, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 40, intensityMedium: 65, intensityHeavy: 85,
  }],
  [HapticScene.LONG_PRESS_RECOGNIZED, {
    scene: HapticScene.LONG_PRESS_RECOGNIZED,
    effectId: 'haptic.effect.hard',
    intensity: 70, usage: HapticUsage.Touch,
    minIntervalMs: 500, allowWhenMuted: true, allowInPowerSave: true,
    intensityLight: 50, intensityMedium: 70, intensityHeavy: 90,
  }],
  [HapticScene.ERROR_ALERT, {
    scene: HapticScene.ERROR_ALERT,
    effectId: 'haptic.effect.notice_failure',
    intensity: 85, usage: HapticUsage.PhysicalFeedback,
    minIntervalMs: 800, allowWhenMuted: false, allowInPowerSave: true,
    intensityLight: 65, intensityMedium: 85, intensityHeavy: 100,
  }],
]
