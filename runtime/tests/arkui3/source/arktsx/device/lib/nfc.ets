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

import { Nfc as NativeNfc } from "./generated"
import { ensureNativeContext } from "./nativeContext"
import { Availability, DeviceResult, toDeviceResult } from "./types"

/** Receives every discovered tag while reader mode is active (NfcReader.onTagDiscovered). */
export type TagCallback = (tag: NfcTag) => void

/**
 * A tag observed by the reader, immutable snapshot of the discovery event.
 */
export class NfcTag {
  /** Technologies as reported by the platform, e.g. ["NfcA", "Ndef"]. */
  readonly technologies: string[]
  /** Hex-encoded UID, e.g. "04A11234567890". */
  readonly id: string
  /** True when the tag carries a readable NDEF payload. */
  readonly hasNdef: boolean
  /** Plain text of the first NDEF text/URI record, "" when none. */
  readonly ndefText: string

  constructor(technologies: string[], id: string, hasNdef: boolean, ndefText: string) {
    this.technologies = technologies
    this.id = id
    this.hasNdef = hasNdef
    this.ndefText = ndefText
  }
}

/**
 * NFC reader-role facade over the native Nfc peer.
 *
 * Availability is a tri-state: on OHOS there is no NFC NDK, so both
 * `supportState` and `enabledState` report UNKNOWN and `startReading()`
 * returns UNSUPPORTED — modeled states, not exceptions. The desktop
 * simulation (ARKTSX_DEVICE_SIMULATE=1) serves a deterministic virtual
 * NDEF tag for headless tests.
 *
 * ```typescript
 * const nfc = NfcReader.create()
 * if (nfc.startReading() !== DeviceResult.OK) return renderFallback()
 * await nfc.waitForTag()
 * const tag = nfc.lastTag
 * ```
 */
export class NfcReader {
  private peer: NativeNfc

  // Event subscriptions and one-shot waiters — managed-side only (same
  // event pattern as LocationService). Native signals tag discovery; every
  // promise handed to callers is created here.
  private tagCallbacks: TagCallback[] = []
  private tagWaiters: Array<((delivered: boolean) => void)> = []
  private drainArmed: boolean = false

  private constructor(peer: NativeNfc) {
    this.peer = peer
  }

  static create(): NfcReader {
    ensureNativeContext()
    return new NfcReader(NativeNfc.create())
  }

  // ---- Availability ----

  /** NFC hardware presence; UNKNOWN on platforms without a probe. */
  get supportState(): Availability {
    const v = this.peer.isSupported()
    if (v === 1) return Availability.PRESENT
    if (v === 0) return Availability.ABSENT
    return Availability.UNKNOWN
  }

  /** NFC radio state; UNKNOWN on platforms without a probe. */
  get enabledState(): Availability {
    const v = this.peer.isEnabled()
    if (v === 1) return Availability.PRESENT
    if (v === 0) return Availability.ABSENT
    return Availability.UNKNOWN
  }

  get isReading(): boolean {
    return this.peer.isReading() === 1
  }

  get lastResult(): DeviceResult {
    return toDeviceResult(this.peer.getLastErrorCode())
  }

  get lastErrorText(): string {
    return this.peer.getLastErrorText()
  }

  // ---- Reader mode ----

  /**
   * Start listening for tags. Returns DeviceResult: UNSUPPORTED (no NDK /
   * no hardware), DISABLED (radio off), SERVICE_UNAVAILABLE (no Activity
   * context on Android), PLATFORM (reader mode failed to engage).
   */
  startReading(): DeviceResult {
    const rc = toDeviceResult(this.peer.startTagReading())
    if (rc === DeviceResult.OK && this.tagCallbacks.length > 0) this.ensureTagDrain()
    return rc
  }

  /** Stop listening. Pending waitForTag() awaiters reject. */
  stopReading(): DeviceResult {
    return toDeviceResult(this.peer.stopTagReading())
  }

  /**
   * Event-driven API: `callback` runs on every tag discovery while reader
   * mode is active — the primary way to consume NFC. Returns an
   * unsubscribe function.
   */
  onTagDiscovered(callback: TagCallback): () => void {
    this.tagCallbacks.push(callback)
    if (this.isReading) this.ensureTagDrain()
    return () => {
      const rest: TagCallback[] = []
      for (let i = 0; i < this.tagCallbacks.length; i++) {
        if (this.tagCallbacks[i] !== callback) rest.push(this.tagCallbacks[i])
      }
      this.tagCallbacks = rest
    }
  }

  /**
   * Managed-side waiting promise: resolved from the tag event stream, never
   * created or resolved by native code. Rejects when reader mode is not
   * active or stops before a tag arrives. Read `lastTag` after it resolves.
   */
  waitForTag(): Promise<undefined> {
    return new Promise<undefined>((resolve: (value: undefined) => void, reject: (error: Error) => void) => {
      if (!this.isReading) {
        reject(new Error("NFC reader mode is not active"))
        return
      }
      this.tagWaiters.push((delivered: boolean) => {
        if (delivered) resolve(undefined)
        else reject(new Error("NFC reader mode stopped while waiting"))
      })
      this.ensureTagDrain()
    })
  }

  // One native event ("a tag arrived") → one managed dispatch: broadcast to
  // callbacks, wake one-shot waiters, re-arm while anyone still listens.
  private ensureTagDrain(): void {
    if (this.drainArmed) return
    if (!this.isReading) return
    if (this.tagCallbacks.length === 0 && this.tagWaiters.length === 0) return
    this.drainArmed = true
    // @SuppressWarnings("unchecked-cast")
    const event = this.peer.waitForTag() as Promise<undefined>
    event.then(() => {
      this.drainArmed = false
      if (!this.isReading) {
        const waiters = this.tagWaiters
        this.tagWaiters = []
        for (let i = 0; i < waiters.length; i++) waiters[i](false)
        return
      }
      const tag = this.lastTag
      for (let i = 0; i < this.tagCallbacks.length; i++) this.tagCallbacks[i](tag)
      const waiters = this.tagWaiters
      this.tagWaiters = []
      for (let i = 0; i < waiters.length; i++) waiters[i](true)
      this.ensureTagDrain()
    })
  }

  /** Drop a pending waitForTag(). */
  unblockWait(): void {
    this.peer.unblockWaitForTag()
  }

  /** Snapshot of the most recent tag (empty fields before the first one). */
  get lastTag(): NfcTag {
    const technologies = this.peer.getTagTechnologies()
    const parts: string[] = technologies.length > 0 ? technologies.split(",") : []
    return new NfcTag(parts, this.peer.getTagId(), this.peer.hasNdef() === 1, this.peer.getNdefText())
  }
}
