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

import { Haptics } from "arktsx.haptics"
import { HapticStrength, HapticScene, intentFor } from "./hapticScene"
import { HapticPolicyRegistry, HapticPolicy } from "./hapticPolicy"
import { HapticThrottler } from "./hapticThrottler"

/**
 * Centralized haptic feedback orchestrator.
 *
 * Components declare HapticScene intents; the HapticCenter applies
 * policy → throttle → capability → vibrate (or visual fallback).
 *
 * This is the single entry point for all haptic feedback in the framework.
 * Components should never call Haptics methods directly — always go through
 * the HapticCenter to ensure policy, throttling, and capability checks apply.
 *
 * Lifecycle:
 *   1. App creates HapticCenter from a Haptics instance
 *   2. Provides it via withHaptics() / ambientHapticCenter()
 *   3. Components call ambientHapticCenter()?.trigger(scene)
 *
 * Configuration:
 *   center.setEnabled(false)       — user toggle off
 *   center.setPowerSaveMode(true)  — suppress heavy haptics
 *   center.policies().merge({...}) — customize scene policies
 */
export class HapticCenter {
  private haptics: Haptics
  private registry: HapticPolicyRegistry
  private throttler: HapticThrottler
  private _enabled: boolean = true
  private _powerSave: boolean = false
  private _muted: boolean = false

  private _supported: boolean

  constructor(haptics: Haptics) {
    this.haptics = haptics
    this.registry = new HapticPolicyRegistry()
    this.throttler = new HapticThrottler()
    this._supported = this.haptics.isSupported()
  }

  // ── Configuration ────────────────────────────────────────────────────

  /** Enable or disable all haptic feedback (user toggle). */
  set enabled(enabled: boolean) {
    this._enabled = enabled
  }

  /** Whether haptics are globally enabled. */
  get enabled(): boolean { return this._enabled }

  /**
   * Set power-save mode. When active:
   *   - Heavy haptics (not allowInPowerSave) are suppressed
   *   - Medium haptics are reduced to light intensity
   *   - Light tap confirmations pass through (negligible energy cost)
   */
  set powerSave(on: boolean) {
    this._powerSave = on
  }

  /** Whether power-save mode is active. */
  get powerSave(): boolean { return this._powerSave }

  /**
   * Set muted/silent mode. When active:
   *   - Haptics with allowWhenMuted = false are suppressed
   *   - Important haptics (danger, error) still pass through
   */
  set muted(muted: boolean) {
    this._muted = muted
  }

  /** Whether the device is muted. */
  get muted(): boolean { return this._muted }

  /** Access the policy registry for customization. */
  policies(): HapticPolicyRegistry { return this.registry }

  /** Access the underlying Haptics instance (escape hatch for raw API). */
  raw(): Haptics { return this.haptics }

  // ── Trigger ──────────────────────────────────────────────────────────

  /**
   * Trigger haptic feedback for a given scene.
   *
   * This is the primary API for framework components:
   *   ambientHapticCenter()?.trigger(HapticScene.TAP_PRIMARY)
   *
   * Processing pipeline:
   *   1. Global enabled check → bail if disabled
   *   2. Power-save adjustment → reduce intensity or suppress
   *   3. Mute check → suppress non-important, non-allowWhenMuted
   *   4. Capability check → bail if !haptics.isSupported()
   *   5. Policy lookup → resolve effect, intensity, usage
   *   6. Throttle check → bail if within minInterval
   *   7. Vibrate → delegate to Haptics
   */
  trigger(scene: HapticScene): void {
    // 1. Global toggle
    if (!this._enabled) return

    // 2. Capability — no hardware, no haptics
    if (!this._supported) {
      // TBD: route to visual fallback
      return
    }

    // 3. Resolve intent + policy
    const intent = intentFor(scene)
    const policy = this.registry.get(scene)

    // 4. Power-save: suppress non-allowInPowerSave, reduce medium→light
    if (this._powerSave) {
      if (!policy.allowInPowerSave && intent.strength === HapticStrength.Heavy) return
    }

    // 5. Mute: suppress non-important, non-allowWhenMuted
    if (this._muted) {
      if (!intent.important && !policy.allowWhenMuted) return
    }

    // 6. Throttle
    const now = Date.now().toLong()
    if (!this.throttler.canTrigger(scene, now, policy.minIntervalMs)) return
    this.throttler.recordTrigger(scene, now)

    // 7. Resolve intensity for this strength tier
    const intensity = this.resolveIntensity(policy, intent.strength)

    // 8. Vibrate — use preset effect when backend supports it,
    //    fall back to duration-based impact.
    // TBD: route to platform preset via HapticsDevice native backend.
    // For now, map strength to impact style + set amplitude.
    this.haptics.setAmplitude((intensity / 100.0).toFloat())

    switch (intent.strength) {
      case HapticStrength.Light:
        this.haptics.vibrate(30); break
      case HapticStrength.Medium:
        this.haptics.vibrate(35); break
      case HapticStrength.Heavy:
        this.haptics.vibrate(50); break
    }
  }

  /** Resolve the numeric intensity (0–100) for a policy + strength tier. */
  private resolveIntensity(policy: HapticPolicy, strength: HapticStrength): int {
    if (this._powerSave && strength === HapticStrength.Medium) {
      // Downgrade medium → light intensity in power-save
      return policy.intensityLight
    }
    switch (strength) {
      case HapticStrength.Light:   return policy.intensityLight
      case HapticStrength.Medium:  return policy.intensityMedium
      default:        return policy.intensityHeavy
    }
  }

  // ── Lifecycle ────────────────────────────────────────────────────────

  /** Cancel any running vibration. */
  stop(): void { this.haptics.stop() }

  /** Reset throttle state (e.g., on app resume). */
  resetThrottles(): void { this.throttler.reset() }
}
