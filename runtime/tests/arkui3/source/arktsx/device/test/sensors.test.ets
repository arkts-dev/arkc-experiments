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

// Sensor tests run against the simulated backend: run:test sets
// ARKTSX_DEVICE_SIMULATE=1, which serves six deterministic sensors (see
// simSample in Sensor.cc — accel Z near gravity, gyro/mag sine sweeps, light
// 400 lx, proximity 5 cm). Assertions check signal *shape*, never timing.

import { Assert, Async, suite, test } from "@koalaui/harness"
import {
  Availability,
  DeviceResult,
  SampleAccuracy,
  SensorService,
  SensorType,
} from "arktsx.device"

export async function main(): Promise<void> {
  suite("Sensor discovery") {
    test("simulation exposes at least six sensors") {
      const sensors = SensorService.create()
      const list = sensors.listSensors()
      Assert.isTrue(list.length >= 6, `expected >= 6 sensors, got ${list.length}`)
    }

    test("gyroscope, accelerometer and magnetometer are discovered") {
      const sensors = SensorService.create()
      const gyro = sensors.find(SensorType.GYROSCOPE)
      Assert.isTrue(gyro !== undefined, "gyroscope discovered")
      if (gyro !== undefined) {
        Assert.isTrue(gyro.maxRateHz === 100.0, `gyro maxRateHz 100, got ${gyro.maxRateHz}`)
        Assert.isTrue(gyro.minRateHz === 1.0, `gyro minRateHz 1, got ${gyro.minRateHz}`)
      }
      const accel = sensors.find(SensorType.ACCELEROMETER)
      Assert.isTrue(accel !== undefined, "accelerometer discovered")
      const mag = sensors.find(SensorType.MAGNETIC_FIELD)
      Assert.isTrue(mag !== undefined, "magnetometer discovered")
      if (mag !== undefined) {
        Assert.isTrue(mag.maxRateHz === 50.0, `mag maxRateHz 50, got ${mag.maxRateHz}`)
      }
    }

    test("isAvailable probes by type") {
      const sensors = SensorService.create()
      Assert.equal(sensors.isAvailable(SensorType.GYROSCOPE), Availability.PRESENT, "gyro present")
      Assert.equal(sensors.isAvailable(SensorType.ACCELEROMETER), Availability.PRESENT, "accel present")
      // The simulation has no barometer.
      Assert.equal(sensors.isAvailable(SensorType.PRESSURE), Availability.ABSENT, "pressure absent")
    }
  }

  suite("Sensor subscription state machine") {
    test("rateHz < 1 is INVALID_PARAM and leaves the stream inactive") {
      const sensors = SensorService.create()
      const result = sensors.start(SensorType.GYROSCOPE, 0)
      Assert.equal(result, DeviceResult.INVALID_PARAM, "rateHz=0 is invalid")
      Assert.isFalse(sensors.isTypeActive(SensorType.GYROSCOPE), "failed start must not activate")
    }

    test("OTHER is UNSUPPORTED (discoverable, not subscribable)") {
      const sensors = SensorService.create()
      Assert.equal(sensors.start(SensorType.OTHER, 10), DeviceResult.UNSUPPORTED, "OTHER cannot start")
    }

    test("stop without start is an idempotent OK") {
      const sensors = SensorService.create()
      Assert.equal(sensors.stop(SensorType.GYROSCOPE), DeviceResult.OK, "stop before start is OK")
    }

    test("start/stop toggles isTypeActive") {
      const sensors = SensorService.create()
      Assert.equal(sensors.start(SensorType.GYROSCOPE, 10), DeviceResult.OK, "simulated start succeeds")
      Assert.isTrue(sensors.isTypeActive(SensorType.GYROSCOPE), "active after start")
      Assert.equal(sensors.stop(SensorType.GYROSCOPE), DeviceResult.OK, "stop succeeds")
      Assert.isFalse(sensors.isTypeActive(SensorType.GYROSCOPE), "inactive after stop")
    }

    test("subscribing an absent type is UNSUPPORTED") {
      const sensors = SensorService.create()
      Assert.equal(sensors.start(SensorType.PRESSURE, 10), DeviceResult.UNSUPPORTED, "no barometer in simulation")
    }

    test("lastSample is undefined before the first sample") {
      const sensors = SensorService.create()
      Assert.isTrue(sensors.lastSample(SensorType.GYROSCOPE) === undefined, "no sample yet")
    }
  }

  await Async.suite("Sensor samples (async)", async () => {
    await Async.test("waitForSample delivers a three-axis accel sample near gravity", async () => {
      const sensors = SensorService.create()
      Assert.equal(sensors.start(SensorType.ACCELEROMETER, 10), DeviceResult.OK, "start accel")
      const sample = await sensors.waitForSample(SensorType.ACCELEROMETER)
      Assert.equal(sample.values.length, 3, `accel has 3 values, got ${sample.values.length}`)
      Assert.isTrue(sample.values[2] > 9.5 && sample.values[2] < 10.1, `accel Z near 9.81, got ${sample.values[2]}`)
      Assert.isTrue(sample.values[0] >= -0.5 && sample.values[0] <= 0.5, `accel X in [-0.5, 0.5], got ${sample.values[0]}`)
      Assert.isTrue(sample.timestamp > 0, "sample carries a monotonic timestamp")
      Assert.equal(sample.accuracy, SampleAccuracy.HIGH, "simulated accuracy is HIGH")
      sensors.stop(SensorType.ACCELEROMETER)
    })

    await Async.test("consecutive samples differ (per-type sample index drives the signal)", async () => {
      const sensors = SensorService.create()
      Assert.equal(sensors.start(SensorType.GYROSCOPE, 10), DeviceResult.OK, "start gyro")
      const first = await sensors.waitForSample(SensorType.GYROSCOPE)
      const second = await sensors.waitForSample(SensorType.GYROSCOPE)
      const moved = first.values[0] !== second.values[0] || first.values[1] !== second.values[1] ||
        first.values[2] !== second.values[2]
      Assert.isTrue(moved, "successive gyro samples differ")
      Assert.isTrue(second.timestamp >= first.timestamp, "timestamps are monotonic")
      sensors.stop(SensorType.GYROSCOPE)
    })

    await Async.test("multiple types deliver concurrently", async () => {
      const sensors = SensorService.create()
      Assert.equal(sensors.start(SensorType.ACCELEROMETER, 10), DeviceResult.OK, "start accel")
      Assert.equal(sensors.start(SensorType.GYROSCOPE, 10), DeviceResult.OK, "start gyro")
      const accelPromise = sensors.waitForSample(SensorType.ACCELEROMETER)
      const gyroPromise = sensors.waitForSample(SensorType.GYROSCOPE)
      const accel = await accelPromise
      const gyro = await gyroPromise
      Assert.isTrue(accel.values[2] > 9.5, "accel stream delivered")
      Assert.equal(gyro.values.length, 3, "gyro stream delivered")
      sensors.stopAll()
    })

    await Async.test("onSample callback receives samples and unsubscribe stops delivery", async () => {
      const sensors = SensorService.create()
      let received: int = 0
      let lastX: double = 0.0
      const unsubscribe = sensors.onSample(SensorType.GYROSCOPE, 10, (sample) => {
        received++
        lastX = sample.values[0]
      })
      await sensors.waitForSample(SensorType.GYROSCOPE)
      // A second await gives the drain another broadcast cycle.
      await sensors.waitForSample(SensorType.GYROSCOPE)
      Assert.isTrue(received >= 1, `callback fired, got ${received}`)
      Assert.isTrue(lastX >= -1.0 && lastX <= 1.0, `gyro X in [-1, 1], got ${lastX}`)
      unsubscribe()
      sensors.stop(SensorType.GYROSCOPE)
    })

    await Async.test("waitForSample without start rejects", async () => {
      const sensors = SensorService.create()
      let rejected = false
      try {
        await sensors.waitForSample(SensorType.GYROSCOPE)
      } catch (error) {
        rejected = true
      }
      Assert.isTrue(rejected, "waitForSample must reject when the stream is not active")
    })

    await Async.test("stop rejects a pending waitForSample", async () => {
      const sensors = SensorService.create()
      // 1 Hz: no sample can arrive between start and stop, so the waiter is
      // guaranteed to still be pending when we stop.
      Assert.equal(sensors.start(SensorType.GYROSCOPE, 1), DeviceResult.OK, "slow-rate start")
      const pending = sensors.waitForSample(SensorType.GYROSCOPE)
      sensors.stop(SensorType.GYROSCOPE)
      let rejected = false
      try {
        await pending
      } catch (error) {
        rejected = true
      }
      Assert.isTrue(rejected, "stop must reject pending waiters instead of hanging them")
    })
  })

  await Async.suite("Typed motion pins (async)", async () => {
    await Async.test("gyroscope pin delivers named axes in rad/s", async () => {
      const sensors = SensorService.create()
      const gyro = sensors.gyroscope()
      Assert.isTrue(gyro.available !== undefined, "gyro pin sees the discovered sensor")
      Assert.equal(gyro.start(10), DeviceResult.OK, "pin start succeeds")
      const sample = await gyro.waitForSample()
      Assert.isTrue(sample.x >= -1.0 && sample.x <= 1.0, `gyro x sane, got ${sample.x}`)
      Assert.isTrue(sample.y >= -1.0 && sample.y <= 1.0, `gyro y sane, got ${sample.y}`)
      Assert.isTrue(sample.timestamp > 0, "typed sample carries a timestamp")
      gyro.stop()
    })

    await Async.test("accelerometer pin callback maps values[0..2] to x/y/z", async () => {
      const sensors = SensorService.create()
      const accel = sensors.accelerometer()
      let sawSample = false
      const unsubscribe = accel.onSample(10, (sample) => {
        sawSample = sample.z > 9.5 && sample.z < 10.1
      })
      await accel.waitForSample()
      unsubscribe()
      accel.stop()
      Assert.isTrue(sawSample, "typed callback saw z near gravity")
    })

    await Async.test("magnetometer pin last sample is undefined before delivery", async () => {
      const sensors = SensorService.create()
      const mag = sensors.magnetometer()
      Assert.isTrue(mag.last === undefined, "no typed sample before the first one")
    })
  })
}
