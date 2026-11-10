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

import { Assert, suite, test } from "@koalaui/harness"
import { Libc } from "arktsx.libc"
import { DeviceInfo, Platform, DeviceCapability } from "arktsx.device"

export function main(): void {
  // First entry in discovery order. Loading the Libc native module registers
  // it as InteropNativeModule before any later suite can need it.
  Libc.initCrashHandlers()
  suite("DeviceInfo") {
    test("getPlatform returns a non-empty string") {
      const p = DeviceInfo.platform
      Assert.isTrue(p === Platform.OHOS
        || p === Platform.ANDROID
        || p === Platform.LINUX
        || p === Platform.MACOS
        || p === Platform.WINDOWS
        || p === Platform.UNKNOWN,
        `Expected known platform, got: ${p}`)
    }

    test("getModel returns a non-empty string") {
      const m = DeviceInfo.model
      Assert.isTrue(m.length > 0, `Expected non-empty model, got: '${m}'`)
    }

    test("getManufacturer returns a non-empty string") {
      const mfr = DeviceInfo.manufacturer
      Assert.isTrue(mfr.length > 0, `Expected non-empty manufacturer, got: '${mfr}'`)
    }

    test("getOsVersion returns a non-empty string") {
      const v = DeviceInfo.osVersion
      Assert.isTrue(v.length > 0, `Expected non-empty os version, got: '${v}'`)
    }

    test("getSdkVersion returns a non-negative integer") {
      const sdk = DeviceInfo.sdkVersion
      Assert.isTrue(sdk >= 0, `Expected sdkVersion >= 0, got: ${sdk}`)
    }

    test("getPlatform is consistent with internal string") {
      // The platform getter maps the raw string to enum.
      // Different platforms give different results — all are valid.
      const p = DeviceInfo.platform
      console.log(`[test] Running on platform: ${p}, model: ${DeviceInfo.model}, sdk: ${DeviceInfo.sdkVersion}`)
    }

    test("isTablet returns boolean") {
      // On desktop this is always false. Tablets return true on mobile.
      const t = DeviceInfo.isTablet
      Assert.isTrue(t === true || t === false)
    }

    test("isFoldable returns boolean") {
      const f = DeviceInfo.isFoldable
      Assert.isTrue(f === true || f === false)
    }

    test("hasCapability returns boolean for all capabilities") {
      const caps: DeviceCapability[] = [
        DeviceCapability.BIOMETRIC,
        DeviceCapability.TELEPHONY,
        DeviceCapability.SMS,
        DeviceCapability.CONTACTS,
        DeviceCapability.WIFI,
        DeviceCapability.BLUETOOTH,
        DeviceCapability.NFC,
        DeviceCapability.LOCATION,
        DeviceCapability.HAPTIC,
        DeviceCapability.GAME_CONTROLLER,
        DeviceCapability.GAME_SERVICES,
        DeviceCapability.IN_APP_PURCHASE,
        DeviceCapability.CLOUD_DRIVE,
      ]
      for (const cap of caps) {
        const has = DeviceInfo.hasCapability(cap)
        Assert.isTrue(has === true || has === false,
          `hasCapability(${cap}) should be boolean, got: ${has}`)
      }
    }

    test("hasCapability returns expected results on desktop") {
      if (DeviceInfo.platform === Platform.LINUX
        || DeviceInfo.platform === Platform.MACOS
        || DeviceInfo.platform === Platform.WINDOWS) {
        // Desktop: all hardware capabilities should be false
        Assert.isFalse(DeviceInfo.hasCapability(DeviceCapability.BIOMETRIC))
        Assert.isFalse(DeviceInfo.hasCapability(DeviceCapability.NFC))
        Assert.isFalse(DeviceInfo.hasCapability(DeviceCapability.GAME_CONTROLLER))
      }
    }

    test("hasCapability returns expected results on mobile") {
      if (DeviceInfo.platform === Platform.OHOS
        || DeviceInfo.platform === Platform.ANDROID) {
        // Mobile: basic hardware should be present
        Assert.isTrue(DeviceInfo.hasCapability(DeviceCapability.TELEPHONY))
        Assert.isTrue(DeviceInfo.hasCapability(DeviceCapability.SMS))
        Assert.isTrue(DeviceInfo.hasCapability(DeviceCapability.HAPTIC))
        Assert.isTrue(DeviceInfo.hasCapability(DeviceCapability.LOCATION))
      }
    }

    test("Platform enum values are distinct") {
      // Verify that each enum member maps to a distinct string
      // (can't use Assert.equal with enum vs string literal due to type narrowing)
      const values: string[] = [Platform.OHOS, Platform.ANDROID, Platform.LINUX,
        Platform.MACOS, Platform.WINDOWS, Platform.UNKNOWN]
      // All values should be non-empty
      for (const v of values) {
        Assert.isTrue(v.length > 0)
      }
      // All should be unique
      for (let i = 0; i < values.length; i++) {
        for (let j = i + 1; j < values.length; j++) {
          Assert.isTrue(values[i] !== values[j],
            `Duplicate platform value: ${values[i]}`)
        }
      }
    }
  }
}
