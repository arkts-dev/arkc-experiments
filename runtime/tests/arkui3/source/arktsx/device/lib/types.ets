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
 * Platform enum for runtime detection.
 */
export enum Platform {
  OHOS = "ohos",
  ANDROID = "android",
  LINUX = "linux",
  MACOS = "macos",
  WINDOWS = "windows",
  UNKNOWN = "unknown",
}

/**
 * Device capability flags for runtime feature detection.
 * Each flag indicates whether a specific hardware or platform
 * service is available on the current device.
 */
export enum DeviceCapability {
  /** Biometric authentication (fingerprint, face). */
  BIOMETRIC = "biometric",
  /** Voice telephony (dial, answer calls). */
  TELEPHONY = "telephony",
  /** SMS send/receive. */
  SMS = "sms",
  /** Contact management. */
  CONTACTS = "contacts",
  /** WiFi scanning and configuration. */
  WIFI = "wifi",
  /** Bluetooth (classic and BLE). */
  BLUETOOTH = "bluetooth",
  /** NFC read/write. */
  NFC = "nfc",
  /** GPS / location services. */
  LOCATION = "location",
  /** Vibration / haptic feedback. */
  HAPTIC = "haptic",
  /** Game controller input. */
  GAME_CONTROLLER = "game_controller",
  /** Game Center / Play Games services. */
  GAME_SERVICES = "game_services",
  /** In-app purchase / billing. */
  IN_APP_PURCHASE = "in_app_purchase",
  /** Cloud drive (Huawei Drive / Google Drive). */
  CLOUD_DRIVE = "cloud_drive",
}

/**
 * Unified result codes for device operations (Agentic Toolbox Roadmap:
 * absence, disabled switches and denied permissions are states, not
 * exceptions). Mirrors DeviceResult in src/cpp/device-interop.h —
 * keep the two tables in sync.
 */
export enum DeviceResult {
  /** Operation succeeded. */
  OK = 0,
  /** Capability has no implementation on this platform. */
  UNSUPPORTED = 1,
  /** Hardware/service exists but is switched off. */
  DISABLED = 2,
  /** App lacks the runtime permission. */
  PERMISSION_DENIED = 3,
  /** Caller passed an out-of-range parameter. */
  INVALID_PARAM = 4,
  /** Operation requires an active session (start first). */
  NOT_ACTIVE = 5,
  /** Platform service failed / is unavailable. */
  SERVICE_UNAVAILABLE = 6,
  /** Platform-specific failure; see lastErrorText for the raw code. */
  PLATFORM = 7,
}

/** Convert a raw native result code into a DeviceResult. */
export function toDeviceResult(code: int): DeviceResult {
  switch (code) {
    case 0: return DeviceResult.OK
    case 1: return DeviceResult.UNSUPPORTED
    case 2: return DeviceResult.DISABLED
    case 3: return DeviceResult.PERMISSION_DENIED
    case 4: return DeviceResult.INVALID_PARAM
    case 5: return DeviceResult.NOT_ACTIVE
    case 6: return DeviceResult.SERVICE_UNAVAILABLE
    default: return DeviceResult.PLATFORM
  }
}

/**
 * Permission/availability tri-state. "Unknown" is a real answer on
 * platforms without an unprivileged probe (e.g. NFC on OHOS), so callers
 * must not treat it as granted.
 */
export enum Availability {
  UNKNOWN = -1,
  ABSENT = 0,
  PRESENT = 1,
}

/**
 * Location permission state for the app (1/0/-1 in the native layer).
 */
export enum PermissionState {
  GRANTED = 1,
  DENIED = 0,
  UNKNOWN = -1,
}

/**
 * Power/accuracy tradeoff hint for continuous locating (OHOS use scenes;
 * mapped to provider parameters on Android; a fixed cadence in simulation).
 */
export enum LocationUseScene {
  /** Default power profile, ~1 minute cadence. */
  DAILY_LIFE = 0,
  /** High accuracy, ~1 second cadence. */
  NAVIGATION = 1,
  /** High accuracy for workout tracking. */
  SPORT = 2,
  /** Power-efficient, no low-latency requirement. */
  TRANSPORT = 3,
}

/** Source of a location fix. */
export enum LocationSource {
  UNKNOWN = 0,
  GNSS = 1,
  NETWORK = 2,
  INDOOR = 3,
  RTK = 4,
}

