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

import { SampleAccuracy, SensorInfo, SensorSample, SensorService, SensorType } from "./sensors"
import { DeviceResult } from "./types"

/**
 * A three-axis motion sample with named axes. Which axes mean what follows
 * the device's frame (X right, Y up along the screen, Z out of the screen in
 * portrait) — the same convention Android and OHOS report.
 */
export class MotionSample {
  readonly x: double
  readonly y: double
  readonly z: double
  /** Nanoseconds on a monotonic platform clock; use deltas only. */
  readonly timestamp: long
  readonly accuracy: SampleAccuracy

  constructor(x: double, y: double, z: double, timestamp: long, accuracy: SampleAccuracy) {
    this.x = x
    this.y = y
    this.z = z
    this.timestamp = timestamp
    this.accuracy = accuracy
  }
}

/** Callback shape for the typed trio below. */
export type MotionCallback = (sample: MotionSample) => void

/**
 * Base for the typed sensor pins: a thin, stateless view over a shared
 * SensorService that names the axes and pins the unit in the type. All state
 * (subscriptions, dispatch) stays in the service — the pins exist so
 * application code never juggles `values[2]` and unit comments.
 */
export class MotionSensorPin {
  readonly service: SensorService
  readonly type: SensorType

  constructor(service: SensorService, type: SensorType) {
    this.service = service
    this.type = type
  }

  /** The discovered sensor behind this pin, or undefined when absent. */
  get available(): SensorInfo | undefined {
    return this.service.find(this.type)
  }

  /** Start the stream (rateHz >= 1, a hint). State, not exception. */
  start(rateHz: int): DeviceResult {
    return this.service.start(this.type, rateHz)
  }

  /** Stop the stream. */
  stop(): void {
    this.service.stop(this.type)
  }

  /** True while the stream is active. */
  get active(): boolean {
    return this.service.isTypeActive(this.type)
  }

  /**
   * Event-driven consumption: `callback` runs on every sample. Starts the
   * stream at rateHz when inactive; check `lastResult`/`active` for the
   * failure state. Returns an unsubscribe function.
   */
  onSample(rateHz: int, callback: MotionCallback): () => void {
    return this.service.onSample(this.type, rateHz, (sample: SensorSample): void => {
      callback(new MotionSample(
        sample.values.length > 0 ? sample.values[0] : 0.0,
        sample.values.length > 1 ? sample.values[1] : 0.0,
        sample.values.length > 2 ? sample.values[2] : 0.0,
        sample.timestamp,
        sample.accuracy,
      ))
    })
  }

  /** One-shot: the next sample (managed-side promise). */
  waitForSample(): Promise<MotionSample> {
    return this.service.waitForSample(this.type).then((sample: SensorSample): MotionSample => {
      return new MotionSample(
        sample.values.length > 0 ? sample.values[0] : 0.0,
        sample.values.length > 1 ? sample.values[1] : 0.0,
        sample.values.length > 2 ? sample.values[2] : 0.0,
        sample.timestamp,
        sample.accuracy,
      )
    })
  }

  /** Most recent sample, or undefined before the first one. */
  get last(): MotionSample | undefined {
    const sample = this.service.lastSample(this.type)
    if (sample === undefined) return undefined
    return new MotionSample(
      sample.values.length > 0 ? sample.values[0] : 0.0,
      sample.values.length > 1 ? sample.values[1] : 0.0,
      sample.values.length > 2 ? sample.values[2] : 0.0,
      sample.timestamp,
      sample.accuracy,
    )
  }
}

/** Angular velocity around each axis, in rad/s. */
export class Gyroscope extends MotionSensorPin {
  static over(service: SensorService): Gyroscope {
    return new Gyroscope(service)
  }

  private constructor(service: SensorService) {
    super(service, SensorType.GYROSCOPE)
  }
}

/** Device acceleration in m/s² — gravity included (see Gravity for it split out). */
export class Accelerometer extends MotionSensorPin {
  static over(service: SensorService): Accelerometer {
    return new Accelerometer(service)
  }

  private constructor(service: SensorService) {
    super(service, SensorType.ACCELEROMETER)
  }
}

/** Ambient magnetic field per axis, in µT. */
export class Magnetometer extends MotionSensorPin {
  static over(service: SensorService): Magnetometer {
    return new Magnetometer(service)
  }

  private constructor(service: SensorService) {
    super(service, SensorType.MAGNETIC_FIELD)
  }
}
