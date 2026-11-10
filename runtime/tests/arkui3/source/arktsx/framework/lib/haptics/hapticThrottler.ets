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

/**
 * Per-scene rate limiter.
 *
 * Prevents "machine-gun" vibration on rapid-fire operations like
 * drag-reorder, continuous scrolling, or rapid slider detent changes.
 * Each scene has a configured minimum interval in its HapticPolicy.
 *
 * Usage:
 *   if (throttler.canTrigger(scene, now)) {
 *     throttler.recordTrigger(scene, now)
 *     // ... fire haptic
 *   }
 */
export class HapticThrottler {
  private lastTrigger: Map<HapticScene, long> = new Map<HapticScene, long>()

  /**
   * Check whether enough time has elapsed since the last trigger
   * of the given scene.
   *
   * @param scene       The haptic scene being triggered.
   * @param now         Current timestamp (ms from Date.now()).
   * @param minInterval  Minimum interval in ms for this scene.
   * @returns true if the scene can be triggered now.
   */
  canTrigger(scene: HapticScene, now: long, minInterval: int): boolean {
    const last = this.lastTrigger.get(scene)
    if (last === undefined) return true
    return (now - last) >= minInterval
  }

  /** Record that a scene was triggered at `now`. */
  recordTrigger(scene: HapticScene, now: long): void {
    this.lastTrigger.set(scene, now)
  }

  /** Reset throttle state for a scene (e.g., on app resume). */
  reset(scene?: HapticScene): void {
    if (scene !== undefined) {
      this.lastTrigger.delete(scene)
    } else {
      this.lastTrigger.clear()
    }
  }
}
