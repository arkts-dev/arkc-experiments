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

import { HapticsDevice } from "./generated"
import { getForeignContext } from "arktsx.utils"

// Lazy one-shot: pass platform handles (JavaVM*, Activity) from ForeignContext
// to the native haptics module. Called once on first Haptics.create().
class NativeContextGuard {
  static initialized: boolean = false
}

function ensureNativeContext(): void {
  if (NativeContextGuard.initialized) return
  NativeContextGuard.initialized = true
  const ctx = getForeignContext()
  if (ctx) {
    HapticsDevice.setForeignContext(ctx.environment, ctx.appContext)
  }
}

// ── Semantic haptic vocabulary ────────────────────────────────────────────

/**
 * Impact strength for physical interactions (button press, toggle, collision).
 *
 * Platform mapping (in native C++ backend):
 *   OHOS:    HapticFeedback presets (EFFECT_SOFT, EFFECT_CLOCK_TIMER, EFFECT_HARD)
 *   Android: VibrationEffect.createPredefined(EFFECT_CLICK/TICK/HEAVY_CLICK)
 *            or Composition.addPrimitive(PRIMITIVE_CLICK/TICK)
 *   iOS:     UIImpactFeedbackGenerator(style)
 *   Fallback: short vibration with duration proportional to style
 */
export enum ImpactStyle {
  /** Subtle tap — button press, keypress. ~15ms. */
  Light,
  /** Standard confirmation — toggle, switch. ~25ms. */
  Medium,
  /** Strong feedback — long press, drag start. ~40ms. */
  Heavy,
  /** Softer than Light. iOS 13+ only. Falls back to Light. */
  Soft,
  /** Sharper than Heavy. iOS 13+ only. Falls back to Heavy. */
  Rigid
}

/**
 * Semantic state-change notification.
 *
 * Platform mapping (in native C++ backend):
 *   OHOS:    EFFECT_NOTICE_SUCCESS / EFFECT_NOTICE_WARNING / EFFECT_NOTICE_FAILURE
 *   Android: VibrationEffect.createWaveform(notificationPattern)
 *   iOS:     UINotificationFeedbackGenerator(type)
 *   Fallback: distinct waveform per type
 */
export enum NotificationType {
  Success,
  Warning,
  Error
}

// ── Helpers ───────────────────────────────────────────────────────────────

/** Duration table for impact styles — indexed by ImpactStyle.valueOf(). */
const IMPACT_DURATIONS: int[] = [15, 25, 40, 12, 50]

/** Max pattern elements allowed (prevents unbounded native heap allocation). */
const MAX_PATTERN_LENGTH: int = 128

/** Convert an int[] to ValueArray<int> for the IDL-generated API. */
function toIntArray(values: int[]): ValueArray<int> {
  let arr = new ValueArray<int>(values.length)
  for (let i = 0; i < values.length; i++) {
    arr[i] = values[i]
  }
  return arr
}

// ── Public Haptics facade ─────────────────────────────────────────────────

/**
 * Cross-platform device haptics / vibration control.
 *
 * Wraps the IDL-generated HapticsDevice with an idiomatic ArkTS API:
 * proper number arrays instead of ValueArray<int>, semantic haptics
 * vocabulary, and null-safety.
 *
 * Two API vocabularies:
 *   1. Raw vibration — vibrate(durationMs), vibratePattern(pattern), stop()
 *   2. Semantic haptics — impact(style), selection(), notification(type)
 *
 * The ArkTS interface is identical across all platforms. Platform divergence
 * is handled in the native C++ backend (HapticsDevice.cc) via #ifdef blocks.
 *
 * Usage:
 *   let h = Haptics.create()
 *   if (h.isSupported())
 *     h.impact(ImpactStyle.Medium)       // UI feedback
 *     h.vibrate(200)                     // raw 200ms pulse
 *   h.stop()
 *
 * For framework integration, use ambientHapticCenter() from @arktsx/ui
 * to trigger scene-based haptic feedback with policy and throttling.
 */
export class Haptics {
  private device: HapticsDevice

  private constructor(device: HapticsDevice) {
    this.device = device
  }

  /** Create with the default platform vibrator (index -1). */
  static create(): Haptics {
    ensureNativeContext()
    return new Haptics(HapticsDevice.create())
  }

  /** Create for a specific vibrator by index (0 = first non-default). */
  static createForDevice(index: int): Haptics {
    let device = HapticsDevice.create()
    device.selectDevice(index)
    return new Haptics(device)
  }

  // ── Capabilities ────────────────────────────────────────────────────────

  /** Whether vibration hardware is present and usable. Always check before vibrating. */
  isSupported(): boolean {
    return this.device.isSupported()
  }

  /** Whether amplitude/intensity can be controlled (setAmplitude is meaningful). */
  hasAmplitudeControl(): boolean {
    return this.device.hasAmplitudeControl()
  }

  /** Number of vibrators on this device. */
  static deviceCount(): int {
    return HapticsDevice.getDeviceCount()
  }

  /** Platform-specific identifier for vibrator at `index`. */
  static deviceId(index: int): string {
    return HapticsDevice.getDeviceId(index)
  }

  // ── Raw vibration API ───────────────────────────────────────────────────

  /**
   * One-shot vibration for `durationMs` milliseconds.
   * Calling again replaces any running vibration.
   */
  vibrate(durationMs: int): void {
    if (durationMs <= 0) return
    this.device.vibrate(durationMs)
  }

  /**
   * Custom pattern: alternating [on, off, on, off, ...] durations in ms.
   *
   * @param pattern  Array of on/off durations. Odd indices are silent gaps.
   * @param repeat   -1 = play once (default), 0 = loop from pattern start,
   *                 N = restart from pattern[N] on loop.
   *
   * Example: [30, 80, 30] = buzz 30ms, pause 80ms, buzz 30ms.
   */
  vibratePattern(pattern: int[], repeat: int = -1): void {
    const len = pattern.length
    if (len === 0 || len > MAX_PATTERN_LENGTH) return
    this.device.vibratePattern(toIntArray(pattern), repeat)
  }

  /**
   * Set vibration amplitude for subsequent vibrate() calls.
   * @param amplitude 0.0 (off) to 1.0 (full). No-op if !hasAmplitudeControl().
   */
  setAmplitude(amplitude: float): void {
    if (!this.device.hasAmplitudeControl()) return
    // Clamping is done in the native backend
    this.device.setAmplitude(amplitude)
  }

  /** Cancel any running vibration immediately. Safe to call at any time. */
  stop(): void {
    this.device.stop()
  }

  // ── Semantic haptics ────────────────────────────────────────────────────

  /**
   * Impact feedback for physical interactions — clicks, toggles, collisions.
   *
   * Use in event handlers:
   *   haptics.impact(ImpactStyle.Light)   // subtle button press
   *   haptics.impact(ImpactStyle.Medium)  // toggle on/off
   *   haptics.impact(ImpactStyle.Heavy)   // long press, drag start
   */
  impact(style: ImpactStyle): void {
    // Native backends map these to platform presets:
    // OHOS → EFFECT_SOFT/EFFECT_CLOCK_TIMER/EFFECT_HARD
    // Android → EFFECT_CLICK/EFFECT_TICK/EFFECT_HEAVY_CLICK
    // iOS → UIImpactFeedbackGenerator(style)
    this.device.vibrate(IMPACT_DURATIONS[style.valueOf()])
  }

  /**
   * Selection change feedback — picker wheel scroll, tab switch, stepper step.
   * A barely-perceptible tick (~12ms).
   */
  selection(): void {
    this.device.vibrate(12)
  }

  /**
   * Semantic state notification.
   *
   *   haptics.notification(NotificationType.Success)  // completion
   *   haptics.notification(NotificationType.Warning)  // caution
   *   haptics.notification(NotificationType.Error)    // failure
   */
  notification(type: NotificationType): void {
    switch (type) {
      case NotificationType.Success:
        // ta-da: two pulses, upbeat
        this.vibratePattern([30, 80, 30]); break
      case NotificationType.Warning:
        // two even pulses: attention
        this.vibratePattern([40, 60, 40]); break
      case NotificationType.Error:
        // three rapid pulses: alarm
        this.vibratePattern([40, 40, 40, 40, 80]); break
    }
  }
}
