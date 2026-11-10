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

import { DeviceInfo as NativeDeviceInfo } from "./generated"
import { Platform, DeviceCapability, DeviceResult, toDeviceResult } from "./types"

/**
 * Provides platform-agnostic device identification and capability queries.
 *
 * Wraps the native DeviceInfo bridge (Path 1: NDK direct calls).
 * All methods are static and safe to call from any thread.
 *
 * ```typescript
 * import { DeviceInfo } from "arktsx.device"
 *
 * console.log(DeviceInfo.model)         // "P60 Pro"
 * console.log(DeviceInfo.platform)      // Platform.OHOS
 * console.log(DeviceInfo.sdkVersion)    // 26
 * ```
 */
export class DeviceInfo {
  /** Device marketing name. Falls back to "Unknown" on desktop. */
  static get model(): string {
    return NativeDeviceInfo.getModel()
  }

  /** Manufacturer name (e.g. "HUAWEI", "Google"). */
  static get manufacturer(): string {
    return NativeDeviceInfo.getManufacturer()
  }

  /** OS version string (e.g. "5.0.0", "15"). */
  static get osVersion(): string {
    return NativeDeviceInfo.getOsVersion()
  }

  /** Numeric SDK/API level. 0 on desktop. */
  static get sdkVersion(): int {
    return NativeDeviceInfo.getSdkVersion()
  }

  /** Runtime platform as a Platform enum. */
  static get platform(): Platform {
    const raw = NativeDeviceInfo.getPlatform()
    switch (raw) {
      case "ohos": return Platform.OHOS
      case "android": return Platform.ANDROID
      case "linux": return Platform.LINUX
      case "macos": return Platform.MACOS
      case "windows": return Platform.WINDOWS
      default: return Platform.UNKNOWN
    }
  }

  /** Heuristic tablet detection. True if screen >= 7" or build characteristic matches. */
  static get isTablet(): boolean {
    return NativeDeviceInfo.isTablet()
  }

  /** True on foldable devices. Requires platform display APIs. */
  static get isFoldable(): boolean {
    return NativeDeviceInfo.isFoldable()
  }

  /**
   * Keep a window's screen on, or restore the system timeout.
   *
   * `windowId` is the ArkUI window id — 0 is the main window on OHOS. This is
   * the app-level way to hold the screen (a kiosk, a payment QR, a device under
   * automation) instead of overriding the system timeout from a shell: it is a
   * property of the window, so it cannot be reset by a reboot and needs no hdc.
   *
   * OHOS routes to OH_WindowManager_SetWindowKeepScreenOn, Android to
   * FLAG_KEEP_SCREEN_ON; desktop returns DeviceResult.UNSUPPORTED.
   */
  static keepScreenOn(windowId: int, enabled: boolean): DeviceResult {
    return toDeviceResult(NativeDeviceInfo.keepScreenOn(windowId, enabled))
  }

  /**
   * Check if a given device capability is available at runtime.
   * Desktop always returns false for hardware capabilities.
   */
  static hasCapability(cap: DeviceCapability): boolean {
    const raw = NativeDeviceInfo.getPlatform()
    let p: Platform = Platform.UNKNOWN
    switch (raw) {
      case "ohos": p = Platform.OHOS; break
      case "android": p = Platform.ANDROID; break
      case "linux": p = Platform.LINUX; break
      case "macos": p = Platform.MACOS; break
      case "windows": p = Platform.WINDOWS; break
    }
    if (p === Platform.UNKNOWN) return false

    // Desktop: no device services
    if (p === Platform.LINUX || p === Platform.MACOS || p === Platform.WINDOWS)
      return false

    // Mobile platforms: all hardware capabilities are present by default.
    // Fine-grained checks will be added as individual managers are implemented.
    switch (cap) {
      case DeviceCapability.TELEPHONY:
      case DeviceCapability.SMS:
      case DeviceCapability.HAPTIC:
      case DeviceCapability.LOCATION:
      case DeviceCapability.NFC:
        return true
      case DeviceCapability.BIOMETRIC:
      case DeviceCapability.CONTACTS:
      case DeviceCapability.WIFI:
      case DeviceCapability.BLUETOOTH:
      case DeviceCapability.GAME_CONTROLLER:
      case DeviceCapability.GAME_SERVICES:
      case DeviceCapability.IN_APP_PURCHASE:
      case DeviceCapability.CLOUD_DRIVE:
        // Not yet exposed as a managed facade — conservative: return false
        return false
      default:
        return false
    }
  }
}
