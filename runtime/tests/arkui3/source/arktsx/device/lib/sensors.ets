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

import { Sensor as NativeSensor } from "./generated"
import { ensureNativeContext } from "./nativeContext"
import { Accelerometer, Gyroscope, Magnetometer } from "./motion"
import { Availability, DeviceResult, toDeviceResult } from "./types"

/**
 * Sensor kinds, OUR numbering (never a platform's). Codes are contiguous
 * and stable so backends map them onto platform enums privately — an iOS
 * CoreMotion backend lands later without an API break. See Sensor.cc for
 * the native twin of this table.
 */
export enum SensorType {
  /** m/s², including gravity. */
  ACCELEROMETER = 1,
  /** rad/s. */
  GYROSCOPE = 2,
  /** µT. */
  MAGNETIC_FIELD = 3,
  /** degrees: azimuth, pitch, roll. */
  ORIENTATION = 4,
  /** lux. */
  AMBIENT_LIGHT = 5,
  /** cm. */
  PROXIMITY = 6,
  /** hPa. */
  PRESSURE = 7,
  /** m/s², gravity only. */
  GRAVITY = 8,
  /** m/s², gravity removed. */
  LINEAR_ACCELERATION = 9,
  /** unitless x/y/z + optional w. */
  ROTATION_VECTOR = 10,
  /** like ROTATION_VECTOR without the magnetic north reference. */
  GAME_ROTATION_VECTOR = 11,
  /** steps since last reboot (single value). */
  PEDOMETER = 12,
  /** Discovered but not mapped to a subscribable kind. */
  OTHER = 255,
}

/** Accuracy of a sample as reported by the platform (-1 = not reported). */
export enum SampleAccuracy {
  UNKNOWN = -1,
  UNRELIABLE = 0,
  LOW = 1,
  MEDIUM = 2,
  HIGH = 3,
}

/** Raw native type code → SensorType (unmapped kinds are OTHER). */
export function toSensorType(code: int): SensorType {
  switch (code) {
    case 1: return SensorType.ACCELEROMETER
    case 2: return SensorType.GYROSCOPE
    case 3: return SensorType.MAGNETIC_FIELD
    case 4: return SensorType.ORIENTATION
    case 5: return SensorType.AMBIENT_LIGHT
    case 6: return SensorType.PROXIMITY
    case 7: return SensorType.PRESSURE
    case 8: return SensorType.GRAVITY
    case 9: return SensorType.LINEAR_ACCELERATION
    case 10: return SensorType.ROTATION_VECTOR
    case 11: return SensorType.GAME_ROTATION_VECTOR
    case 12: return SensorType.PEDOMETER
    default: return SensorType.OTHER
  }
}

/** Raw accuracy code → SampleAccuracy. */
export function toSampleAccuracy(code: int): SampleAccuracy {
  switch (code) {
    case 0: return SampleAccuracy.UNRELIABLE
    case 1: return SampleAccuracy.LOW
    case 2: return SampleAccuracy.MEDIUM
    case 3: return SampleAccuracy.HIGH
    default: return SampleAccuracy.UNKNOWN
  }
}

/** A discovered sensor (from `SensorService.listSensors`). */
export class SensorInfo {
  /** Platform sensor name, e.g. "lsm6dso-accel". */
  readonly name: string
  readonly vendor: string
  readonly type: SensorType
  /** Raw platform type code (Android TYPE_* / OHOS Sensor_Type), informational. */
  readonly platformType: int
  /** Smallest reportable change, in the type's unit. */
  readonly resolution: double
  /** Slowest supported sampling rate in Hz; 0 when unknown. */
  readonly minRateHz: double
  /** Fastest supported sampling rate in Hz; 0 when unknown (one-mode sensors). */
  readonly maxRateHz: double

  constructor(
    name: string,
    vendor: string,
    type: SensorType,
    platformType: int,
    resolution: double,
    minRateHz: double,
    maxRateHz: double,
  ) {
    this.name = name
    this.vendor = vendor
    this.type = type
    this.platformType = platformType
    this.resolution = resolution
    this.minRateHz = minRateHz
    this.maxRateHz = maxRateHz
  }
}

/** One delivered sample. Units follow the type — see SensorType. */
export class SensorSample {
  readonly type: SensorType
  /** Axis values (3 for motion sensors, 1 for scalars). */
  readonly values: double[]
  /**
   * Sample time in nanoseconds on a monotonic platform clock (since boot).
   * Use deltas only — never wall-clock arithmetic (unlike GeoFix's epoch ms).
   * An iOS CoreMotion backend converts its seconds with × 1e9.
   */
  readonly timestamp: long
  readonly accuracy: SampleAccuracy

  constructor(type: SensorType, values: double[], timestamp: long, accuracy: SampleAccuracy) {
    this.type = type
    this.values = values
    this.timestamp = timestamp
    this.accuracy = accuracy
  }
}

/** Receives every sample while the type's subscription is active. */
export type SampleCallback = (sample: SensorSample) => void

/** Valid type ids are 1..12; index 0 and 255 are not array slots. */
const SENSOR_TYPE_COUNT: int = 13

/**
 * Generic sensor facade over the native Sensor peer: discovery, per-type
 * subscriptions with rate control, event-driven consumption.
 *
 * Same design rules as LocationService (Agentic Toolbox Roadmap): missing
 * hardware and denied permissions are *states* surfaced through
 * `isAvailable()` / DeviceResult returns — never exceptions. The waiting
 * machinery lives entirely on the managed side: native signals "some active
 * type has an undelivered sample" and this facade dispatches per type via
 * version counters.
 *
 * ```typescript
 * const sensors = SensorService.create()
 * const list = sensors.listSensors()
 * const stop = sensors.onSample(SensorType.GYROSCOPE, 50, (s: SensorSample) => {
 *   render(s.values[0], s.values[1], s.values[2])
 * })
 * ```
 *
 * v1 rule: one subscription per type; the first rate wins. Changing the rate
 * means stop + re-subscribe.
 */
export class SensorService {
  private peer: NativeSensor

  // Per-type listener bookkeeping (index = SensorType value). The waiting
  // promises are created managed-side only (audio/camera event pattern).
  private callbacksByType: SampleCallback[][] = []
  private waitersByType: Array<Array<(delivered: boolean) => void>> = []
  private deliveredByType: int[] = []
  private drainArmed: boolean = false

  private constructor(peer: NativeSensor) {
    this.peer = peer
    for (let t: int = 0; t < SENSOR_TYPE_COUNT; t++) {
      this.callbacksByType.push([])
      this.waitersByType.push([])
      this.deliveredByType.push(0)
    }
  }

  static create(): SensorService {
    ensureNativeContext()
    return new SensorService(NativeSensor.create())
  }

  // ---- Discovery ----

  /**
   * All sensors on the device. On iOS (later) this will be synthesized from
   * per-type availability probes — CoreMotion has no enumeration API.
   */
  listSensors(): SensorInfo[] {
    const result: SensorInfo[] = []
    const count: int = this.peer.getSensorCount()
    for (let i: int = 0; i < count; i++) {
      result.push(new SensorInfo(
        this.peer.getSensorName(i),
        this.peer.getSensorVendor(i),
        toSensorType(this.peer.getSensorType(i)),
        this.peer.getSensorPlatformType(i),
        this.peer.getSensorResolution(i),
        this.peer.getSensorMinRateHz(i),
        this.peer.getSensorMaxRateHz(i),
      ))
    }
    return result
  }

  /** The first discovered sensor of this type, or undefined. */
  find(type: SensorType): SensorInfo | undefined {
    const all = this.listSensors()
    for (let i: int = 0; i < all.length; i++) {
      if (all[i].type === type) return all[i]
    }
    return undefined
  }

  /** Per-type availability probe (iOS's discovery primitive). */
  isAvailable(type: SensorType): Availability {
    const id = type.valueOf()
    if (id === SensorType.OTHER.valueOf()) return Availability.ABSENT
    const v = this.peer.isSensorAvailable(id)
    if (v === 1) return Availability.PRESENT
    if (v === 0) return Availability.ABSENT
    return Availability.UNKNOWN
  }

  // ---- Subscriptions ----

  /** True while a subscription is active for this type. */
  isTypeActive(type: SensorType): boolean {
    const id = type.valueOf()
    if (id <= 0 || id >= SENSOR_TYPE_COUNT) return false
    return this.peer.isSensorActive(id) === 1
  }

  /** Result of the last operation; OK until something fails. */
  get lastResult(): DeviceResult {
    return toDeviceResult(this.peer.getLastErrorCode())
  }

  /** Diagnostics for `lastResult` (includes the raw platform code). */
  get lastErrorText(): string {
    return this.peer.getLastErrorText()
  }

  /**
   * Start a subscription. rateHz is a hint (>= 1); platforms clamp to their
   * supported range. Returns a DeviceResult — UNSUPPORTED means no such
   * sensor, PERMISSION_DENIED that the app lacks the declaration (OHOS
   * motion sensors need install-time module.json5 entries).
   */
  start(type: SensorType, rateHz: int): DeviceResult {
    const rc = toDeviceResult(this.peer.startSensor(type.valueOf(), rateHz))
    if (rc === DeviceResult.OK && this.hasListeners(type.valueOf())) this.ensureSampleDrain()
    return rc
  }

  /** Stop one subscription. Pending waitForSample() awaiters reject. */
  stop(type: SensorType): DeviceResult {
    return toDeviceResult(this.peer.stopSensor(type.valueOf()))
  }

  /** Stop every active subscription. */
  stopAll(): void {
    for (let t: int = 1; t < SENSOR_TYPE_COUNT; t++) {
      if (this.peer.isSensorActive(t) === 1) this.peer.stopSensor(t)
    }
  }

  /**
   * Event-driven API: `callback` runs on every sample of this type. Starts
   * the stream at rateHz when it is not active yet (first rate wins);
   * callers wanting the failure state explicitly should check
   * `lastResult`/`isTypeActive` after subscribing. Returns an unsubscribe
   * function.
   */
  onSample(type: SensorType, rateHz: int, callback: SampleCallback): () => void {
    const id = type.valueOf()
    if (id <= 0 || id >= SENSOR_TYPE_COUNT) return () => {}
    this.callbacksByType[id].push(callback)
    if (this.peer.isSensorActive(id) !== 1) {
      const rc = toDeviceResult(this.peer.startSensor(id, rateHz))
      if (rc !== DeviceResult.OK) this.removeCallback(id, callback)
    }
    this.ensureSampleDrain()
    return () => {
      this.removeCallback(id, callback)
      // Symmetric auto-stop: onSample() auto-starts the native HAL on first
      // subscribe, so a bare unsubscribe must stop it when the last listener
      // leaves — otherwise the OS keeps sampling at full rate with no consumer
      // (direct battery drain). waitForSample() waiters still count as
      // listeners via hasListeners().
      if (!this.hasListeners(id) && this.peer.isSensorActive(id) === 1) {
        this.peer.stopSensor(id)
      }
    }
  }

  /**
   * Managed-side waiting promise: resolved from the sample event stream,
   * never created or resolved by native code. Rejects when the stream is not
   * active or stops before the next sample arrives.
   */
  waitForSample(type: SensorType): Promise<SensorSample> {
    return new Promise<SensorSample>((resolve: (value: SensorSample) => void, reject: (error: Error) => void) => {
      const id = type.valueOf()
      if (id <= 0 || id >= SENSOR_TYPE_COUNT || !this.isTypeActive(type)) {
        reject(new Error("sensor stream is not active"))
        return
      }
      this.waitersByType[id].push((delivered: boolean) => {
        if (delivered) resolve(this.snapshotSample(id))
        else reject(new Error("sensor stream stopped while waiting"))
      })
      this.ensureSampleDrain()
    })
  }

  /** Drop a pending waitForSample() (e.g. when abandoning a screen). */
  unblockWait(): void {
    this.peer.unblockWaitForSensorEvent()
  }

  /**
   * Most recent sample of this type, or undefined before the first one
   * arrives (a state, not an exception).
   */
  lastSample(type: SensorType): SensorSample | undefined {
    const id = type.valueOf()
    if (id <= 0 || id >= SENSOR_TYPE_COUNT) return undefined
    if (this.peer.getSensorVersion(id) === 0) return undefined
    return this.snapshotSample(id)
  }

  // ---- Typed pins (units documented per class) ----

  /** Typed pin: angular velocity in rad/s. */
  gyroscope(): Gyroscope {
    return Gyroscope.over(this)
  }

  /** Typed pin: acceleration in m/s² (gravity included). */
  accelerometer(): Accelerometer {
    return Accelerometer.over(this)
  }

  /** Typed pin: magnetic field in µT. */
  magnetometer(): Magnetometer {
    return Magnetometer.over(this)
  }

  // ---- Dispatch ----

  private removeCallback(id: int, callback: SampleCallback): void {
    const rest: SampleCallback[] = []
    const list = this.callbacksByType[id]
    for (let i: int = 0; i < list.length; i++) {
      if (list[i] !== callback) rest.push(list[i])
    }
    this.callbacksByType[id] = rest
  }

  private hasListeners(id: int): boolean {
    return this.callbacksByType[id].length > 0 || this.waitersByType[id].length > 0
  }

  private snapshotSample(id: int): SensorSample {
    const count: int = this.peer.getSensorValueCount(id)
    const values: double[] = []
    for (let i: int = 0; i < count; i++) values.push(this.peer.getSensorValue(id, i))
    return new SensorSample(
      toSensorType(id),
      values,
      this.peer.getSensorTimestamp(id),
      toSampleAccuracy(this.peer.getSensorAccuracy(id)),
    )
  }

  // One native event ("some active type has a sample") → one managed
  // dispatch: for each type with listeners, compare the native version
  // counter, snapshot + broadcast + wake when it moved, then re-arm while
  // anyone listens. Native never rejects; a stopped stream is detected by
  // the per-type activity check below.
  private ensureSampleDrain(): void {
    if (this.drainArmed) return
    let anyActive = false
    for (let t: int = 1; t < SENSOR_TYPE_COUNT; t++) {
      if (this.peer.isSensorActive(t) === 1 && this.hasListeners(t)) {
        anyActive = true
        break
      }
    }
    if (!anyActive) return
    this.drainArmed = true
    // @SuppressWarnings("unchecked-cast")
    const event = this.peer.waitForSensorEvent() as Promise<undefined>
    event.then(() => {
      this.drainArmed = false
      for (let t: int = 1; t < SENSOR_TYPE_COUNT; t++) {
        if (!this.hasListeners(t)) continue
        const waiters = this.waitersByType[t]
        if (this.peer.isSensorActive(t) !== 1) {
          // The stream for this type stopped while someone listened.
          this.waitersByType[t] = []
          for (let i: int = 0; i < waiters.length; i++) waiters[i](false)
          continue
        }
        const version: int = this.peer.getSensorVersion(t)
        if (version === this.deliveredByType[t]) continue
        this.deliveredByType[t] = version
        const sample = this.snapshotSample(t)
        const callbacks = this.callbacksByType[t]
        for (let i: int = 0; i < callbacks.length; i++) callbacks[i](sample)
        this.waitersByType[t] = []
        for (let i: int = 0; i < waiters.length; i++) waiters[i](true)
      }
      this.ensureSampleDrain()
    })
  }
}
