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

// Location tests run against the simulated backend: run:test sets
// ARKTSX_DEVICE_SIMULATE=1, which serves a deterministic great-circle
// track (Moscow -> St. Petersburg at 60 km/h). First fix lands at the
// track origin; every assertion below is timing-independent.

import { Assert, Async, suite, test } from "@koalaui/harness"
import {
  Availability,
  DeviceResult,
  LocationService,
  LocationSource,
  LocationUseScene,
  PermissionState,
} from "arktsx.device"

export async function main(): Promise<void> {
  suite("Location state") {
    test("permissionState is GRANTED in simulation") {
      const loc = LocationService.create()
      Assert.equal(loc.permissionState, PermissionState.GRANTED, "simulation grants location permission")
    }

    test("serviceState is PRESENT in simulation") {
      const loc = LocationService.create()
      Assert.equal(loc.serviceState, Availability.PRESENT, "simulation reports the switch on")
    }

    test("a fresh service is not updating") {
      const loc = LocationService.create()
      Assert.isFalse(loc.isUpdating, "no updates before start")
    }

    test("startUpdates rejects interval < 1s as INVALID_PARAM") {
      const loc = LocationService.create()
      const result = loc.startUpdates(0, LocationUseScene.DAILY_LIFE)
      Assert.equal(result, DeviceResult.INVALID_PARAM, "intervalSec=0 is invalid")
      Assert.isFalse(loc.isUpdating, "failed start must not leave the stream active")
    }

    test("stopUpdates without start is an idempotent OK") {
      const loc = LocationService.create()
      Assert.equal(loc.stopUpdates(), DeviceResult.OK, "stop before start is OK")
    }

    test("start/stop cycle toggles isUpdating") {
      const loc = LocationService.create()
      Assert.equal(loc.startUpdates(1, LocationUseScene.NAVIGATION), DeviceResult.OK, "simulated start succeeds")
      Assert.isTrue(loc.isUpdating, "updating after start")
      Assert.equal(loc.stopUpdates(), DeviceResult.OK, "stop succeeds")
      Assert.isFalse(loc.isUpdating, "not updating after stop")
    }
  }

  await Async.suite("Location fixes (async)", async () => {
    await Async.test("currentFix delivers the first fix at the track origin", async () => {
      const loc = LocationService.create()
      const fix = await loc.currentFix(1, LocationUseScene.NAVIGATION)
      Assert.isTrue(fix !== undefined, "currentFix resolves in simulation")
      if (fix !== undefined) {
        // First fix of the Moscow -> St. Petersburg track.
        Assert.isTrue(fix.latitude > 55.0 && fix.latitude < 56.0, `latitude near Moscow, got ${fix.latitude}`)
        Assert.isTrue(fix.longitude > 37.0 && fix.longitude < 38.0, `longitude near Moscow, got ${fix.longitude}`)
        Assert.isTrue(fix.speed > 16.0 && fix.speed < 17.5, `speed ~16.67 m/s, got ${fix.speed}`)
        Assert.equal(fix.accuracy, 8.0, "simulated accuracy is 8 m")
        Assert.isTrue(fix.timeForFix > 0, "fix carries a timestamp")
        Assert.equal(fix.source, LocationSource.UNKNOWN, "synthetic source is UNKNOWN")
      }
      Assert.isFalse(loc.isUpdating, "currentFix stops the stream")
    })

    await Async.test("consecutive fixes progress along the track", async () => {
      const loc = LocationService.create()
      Assert.equal(loc.startUpdates(1, LocationUseScene.SPORT), DeviceResult.OK, "start for stream test")
      await loc.waitForFix()
      const first = loc.lastFix
      await loc.waitForFix()
      const second = loc.lastFix
      loc.stopUpdates()
      // Track heads north-west: latitude increases, longitude decreases.
      Assert.isTrue(second.latitude > first.latitude, `latitude should increase (${first.latitude} -> ${second.latitude})`)
      Assert.isTrue(second.longitude < first.longitude, `longitude should decrease (${first.longitude} -> ${second.longitude})`)
    })

    await Async.test("waitForFix without start rejects", async () => {
      const loc = LocationService.create()
      let rejected = false
      try {
        await loc.waitForFix()
      } catch (error) {
        rejected = true
      }
      Assert.isTrue(rejected, "waitForFix must reject when the stream is not active")
    })

    await Async.test("stopUpdates rejects a pending waitForFix", async () => {
      const loc = LocationService.create()
      // 60s interval: no fix can arrive between start and stop, so the
      // waiter below is guaranteed to still be pending when we stop.
      Assert.equal(loc.startUpdates(60, LocationUseScene.DAILY_LIFE), DeviceResult.OK, "long interval start")
      const pending = loc.waitForFix()
      loc.stopUpdates()
      let rejected = false
      try {
        await pending
      } catch (error) {
        rejected = true
      }
      Assert.isTrue(rejected, "stopUpdates must reject pending waiters instead of hanging them")
    })
  })
}
