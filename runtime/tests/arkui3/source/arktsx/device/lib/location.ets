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

import { Location as NativeLocation } from "./generated"
import { ensureNativeContext } from "./nativeContext"
import { Dispatcher, PipeWaiter } from "arktsx.io"
import {
  Availability,
  DeviceResult,
  LocationSource,
  LocationUseScene,
  PermissionState,
  toDeviceResult,
} from "./types"

/** Receives every fix while updates are active (see LocationService.onFix). */
export type FixCallback = (fix: GeoFix) => void

/**
 * An immutable position fix, WGS84. Fields the platform could not provide
 * are NaN (altitude/accuracy/speed/direction are optional in most fixes).
 */
export class GeoFix {
  readonly latitude: double
  readonly longitude: double
  readonly altitude: double
  readonly accuracy: double
  readonly speed: double
  readonly direction: double
  /** Milliseconds since the Unix epoch. */
  readonly timeForFix: long
  readonly source: LocationSource

  constructor(
    latitude: double,
    longitude: double,
    altitude: double,
    accuracy: double,
    speed: double,
    direction: double,
    timeForFix: long,
    source: LocationSource,
  ) {
    this.latitude = latitude
    this.longitude = longitude
    this.altitude = altitude
    this.accuracy = accuracy
    this.speed = speed
    this.direction = direction
    this.timeForFix = timeForFix
    this.source = source
  }
}

/**
 * Semantic facade over the native Location peer.
 *
 * Design rules (Agentic Toolbox Roadmap, @arktsx/device):
 *  - permission-denied, disabled-switch and missing-hardware are *states*
 *    surfaced through `permissionState` / `serviceState` / DeviceResult
 *    returns — never exceptions;
 *  - a denied permission means the app renders a fallback, not a crash:
 *    `currentFix()` returns undefined instead of rejecting;
 *  - the update stream is rate-controlled from day one (`intervalSec`).
 *
 * ```typescript
 * const loc = LocationService.create()
 * if (loc.permissionState === PermissionState.DENIED) return renderFallback()
 * const fix = await loc.currentFix(1)
 * ```
 */
export class LocationService {
  private peer: NativeLocation

  // Event subscriptions and one-shot waiters — the waiting machinery lives
  // entirely on the managed side (audio/camera event pattern). Native only
  // signals "a fix arrived"; every promise handed to callers is created here.
  private fixCallbacks: FixCallback[] = []
  private fixWaiters: Array<((delivered: boolean) => void)> = []
  private drainArmed: boolean = false
  // Lazily-created dispatcher for the currentFix() deadline. A Dispatcher is
  // the sanctioned timer (stdlib setTimeout is forbidden here); it is created
  // on first use and lives for the service's short lifetime — the facade has
  // no teardown hook, matching the io tests that leave Dispatcher threads to
  // process exit.
  private deadlineDispatcher: Dispatcher | undefined = undefined

  private constructor(peer: NativeLocation) {
    this.peer = peer
  }

  static create(): LocationService {
    ensureNativeContext()
    return new LocationService(NativeLocation.create())
  }

  private getDeadlineDispatcher(): Dispatcher {
    if (this.deadlineDispatcher === undefined) {
      this.deadlineDispatcher = new Dispatcher(PipeWaiter.create()!, undefined, undefined)
    }
    return this.deadlineDispatcher!
  }

  // ---- Availability & permission state ----

  /** App-level location permission. Desktop simulation reports GRANTED. */
  get permissionState(): PermissionState {
    // Native reports 2 = ACCESS_FINE_LOCATION, 1 = ACCESS_COARSE_LOCATION,
    // 0 = none, -1 = unknown (no context yet).
    const v = this.peer.checkPermission()
    if (v === 2 || v === 1) return PermissionState.GRANTED
    if (v === 0) return PermissionState.DENIED
    return PermissionState.UNKNOWN
  }

  /** System-wide location switch. */
  get serviceState(): Availability {
    const v = this.peer.isLocationEnabled()
    if (v === 1) return Availability.PRESENT
    if (v === 0) return Availability.ABSENT
    return Availability.UNKNOWN
  }

  /** True while continuous updates are active. */
  get isUpdating(): boolean {
    return this.peer.isUpdating() === 1
  }

  /** Result of the last operation; OK until something fails. */
  get lastResult(): DeviceResult {
    return toDeviceResult(this.peer.getLastErrorCode())
  }

  /** Diagnostics for `lastResult` (includes the raw platform code). */
  get lastErrorText(): string {
    return this.peer.getLastErrorText()
  }

  // ---- Continuous updates ----

  /**
   * Start continuous updates.
   *
   * @param intervalSec report interval in seconds (>= 1).
   * @param scene power/accuracy tradeoff hint.
   * @returns DeviceResult — PERMISSION_DENIED / DISABLED / UNSUPPORTED are
   *   modeled states; check `lastErrorText` for the platform detail.
   */
  startUpdates(intervalSec: int = 1, scene: LocationUseScene = LocationUseScene.DAILY_LIFE): DeviceResult {
    const rc = toDeviceResult(this.peer.startLocationUpdates(intervalSec, scene.valueOf()))
    if (rc === DeviceResult.OK && this.fixCallbacks.length > 0) this.ensureFixDrain()
    return rc
  }

  /** Stop continuous updates. Pending waitForFix() awaiters reject. */
  stopUpdates(): DeviceResult {
    return toDeviceResult(this.peer.stopLocationUpdates())
  }

  /**
   * Event-driven API: `callback` runs on every fix while updates are active.
   * This is the primary way to consume location — no waiting, no blocking
   * call; the callback fires from the managed event loop when a fix lands.
   * Returns an unsubscribe function.
   */
  onFix(callback: FixCallback): () => void {
    this.fixCallbacks.push(callback)
    if (this.isUpdating) this.ensureFixDrain()
    return () => {
      const rest: FixCallback[] = []
      for (let i = 0; i < this.fixCallbacks.length; i++) {
        if (this.fixCallbacks[i] !== callback) rest.push(this.fixCallbacks[i])
      }
      this.fixCallbacks = rest
    }
  }

  /**
   * Managed-side waiting promise: resolved from the fix event stream, never
   * created or resolved by native code. Rejects when the stream is not
   * active or stops before the next fix arrives.
   */
  waitForFix(): Promise<undefined> {
    return new Promise<undefined>((resolve: (value: undefined) => void, reject: (error: Error) => void) => {
      if (!this.isUpdating) {
        reject(new Error("location updates are not active"))
        return
      }
      this.fixWaiters.push((delivered: boolean) => {
        if (delivered) resolve(undefined)
        else reject(new Error("location updates stopped while waiting"))
      })
      this.ensureFixDrain()
    })
  }

  /** Drop a pending waitForFix() (e.g. when abandoning a screen). */
  unblockWait(): void {
    this.peer.unblockWaitForLocation()
  }

  // One native event ("a fix arrived") → one managed dispatch: broadcast to
  // onFix callbacks, wake one-shot waiters, then re-arm while anyone still
  // listens. The native side never blocks and holds no per-caller state.
  private ensureFixDrain(): void {
    if (this.drainArmed) return
    if (!this.isUpdating) return
    if (this.fixCallbacks.length === 0 && this.fixWaiters.length === 0) return
    this.drainArmed = true
    // @SuppressWarnings("unchecked-cast")
    const event = this.peer.waitForLocation() as Promise<undefined>
    event.then(() => {
      this.drainArmed = false
      if (!this.isUpdating) {
        // The stream ended while armed: wake waiters with "no delivery" so
        // their promises reject managed-side. Native never rejects.
        const waiters = this.fixWaiters
        this.fixWaiters = []
        for (let i = 0; i < waiters.length; i++) waiters[i](false)
        return
      }
      const fix = this.lastFix
      for (let i = 0; i < this.fixCallbacks.length; i++) this.fixCallbacks[i](fix)
      const waiters = this.fixWaiters
      this.fixWaiters = []
      for (let i = 0; i < waiters.length; i++) waiters[i](true)
      this.ensureFixDrain()
    })
  }

  /**
   * One-shot position: start a short-lived stream, resolve on the first fix
   * via the managed event stream, stop the stream. Returns undefined when
   * the state blocks locating (permission denied, switch off, unsupported)
   * or when no fix arrives before `timeoutMs` — a cold GNSS start indoors
   * can take minutes, and a one-shot must not hold the location hardware
   * that long. The caller renders a fallback rather than catching an
   * exception.
   */
  async currentFix(
    intervalSec: int = 1,
    scene: LocationUseScene = LocationUseScene.DAILY_LIFE,
    timeoutMs: long = 20000,
  ): Promise<GeoFix | undefined> {
    const start = this.startUpdates(intervalSec, scene)
    if (start !== DeviceResult.OK) return undefined
    let timedOut = false
    // Both waiters resolve to booleans, so the race below never rejects —
    // waitForFix()'s "stream stopped" rejection (a stopUpdates() from
    // elsewhere) and the deadline are both folded into the outcome instead
    // of surfacing as exceptions, per this facade's fallback contract.
    const fixWait = this.waitForFix().then(
      (): boolean => false,
      (error: Error): boolean => false,
    )
    const deadline = this.getDeadlineDispatcher().delay(timeoutMs.toInt()).then(
      (): boolean => true,
    )
    timedOut = await Promise.race([fixWait, deadline])
    this.stopUpdates()
    if (timedOut) return undefined
    return this.lastFix
  }

  // ---- Last fix ----

  /** Snapshot of the most recent fix (zeros before the first fix arrives). */
  get lastFix(): GeoFix {
    let source: LocationSource = LocationSource.UNKNOWN
    switch (this.peer.getSourceType()) {
      case 1: source = LocationSource.GNSS; break
      case 2: source = LocationSource.NETWORK; break
      case 3: source = LocationSource.INDOOR; break
      case 4: source = LocationSource.RTK; break
      default: source = LocationSource.UNKNOWN; break
    }
    return new GeoFix(
      this.peer.getLatitude(),
      this.peer.getLongitude(),
      this.peer.getAltitude(),
      this.peer.getAccuracy(),
      this.peer.getSpeed(),
      this.peer.getDirection(),
      this.peer.getTimeForFix(),
      source,
    )
  }
}
