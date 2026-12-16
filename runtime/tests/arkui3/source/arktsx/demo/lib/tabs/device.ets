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

// Device services showcase: hardware identification, one-shot location and
// NFC tag reading (where the platform provides it). Permission-denied and
// disabled states render as text — the whole point of @arktsx/device's
// state modeling — never as a crash.

import { memo } from 'arkui.incremental.runtime.annotations'
import { Title } from "../utils/headers"
import {
    Alignment,
    Button,
    Column,
    Color,
    Container,
    indents,
    Row,
    ScrollableColumn,
    SizePolicy,
    Text,
} from "arktsx.ui"
import { FontStyle, PointerEvent } from "arktsx.graphics"
import {
    remember,
    rememberDisposable,
    rememberMutableState,
    MutableState,
    Repeat,
} from "arkui.incremental.runtime"
import {
    Availability,
    DeviceInfo,
    DeviceResult,
    GeoFix,
    LocationService,
    MotionSample,
    NfcReader,
    NfcTag,
    PermissionState,
    SensorInfo,
    SensorService,
    SensorType,
} from "arktsx.device"

@memo
export function TabDevice(): void {
    // Stateful native-backed services live in remember() — created once per
    // component lifetime, never on a memo re-evaluation.
    const location = remember(() => LocationService.create())
    const nfc = remember(() => NfcReader.create())

    // Snapshot of static device info (never changes, so remember is right).
    const info = remember(() => {
        return `${DeviceInfo.manufacturer} ${DeviceInfo.model}\n` +
            `platform: ${DeviceInfo.platform.valueOf()} ${DeviceInfo.osVersion} (sdk ${DeviceInfo.sdkVersion})\n` +
            `tablet: ${DeviceInfo.isTablet}, foldable: ${DeviceInfo.isFoldable}`
    })

    const locationStatus = rememberMutableState<string>("idle")
    const locationFix = rememberMutableState<string>("no fix yet")
    const nfcStatus = rememberMutableState<string>("idle")
    const nfcTag = rememberMutableState<string>("no tag")

    const sensors = remember(() => SensorService.create())
    // Discovery snapshot at mount, rendered as a table (name / type / max
    // rate). It never changes, so a plain remember beats a MutableState.
    // Streams are NOT auto-started — battery is a user decision.
    const sensorInfos = remember(() => sensors.listSensors())
    const sensorStatus = rememberMutableState<string>("idle")
    const gyroSample = rememberMutableState<string>("no gyro sample")
    // The gyro unsubscribe lives in a remember'd holder: a plain local would
    // be reset on every memo re-evaluation, leaking the subscription.
    const gyroSlot = remember(() => new UnsubscribeSlot())

    // Event-driven consumption: the services invoke these callbacks from the
    // managed event loop when a fix/tag/sample arrives — no waiting, no
    // blocking call (the audio/camera event pattern). rememberDisposable owns
    // the tab's whole hardware lifetime: unmounting the tab (Swipe keeps only
    // the active one mounted) drops the subscriptions AND stops the GPS
    // stream, the NFC reader and the gyro — otherwise they keep running until
    // a nondeterministic GC finalizes the native peers.
    rememberDisposable(
        (): Array<() => void> => {
            const stops: Array<() => void> = []
            stops.push(location.onFix((fix: GeoFix) => {
                locationFix.value =
                    `${fix.latitude}, ${fix.longitude}\n` +
                    `±${fix.accuracy} m  ${fix.speed} m/s  src ${fix.source.valueOf()}`
                locationStatus.value = "ok"
            }))
            stops.push(nfc.onTagDiscovered((tag: NfcTag) => {
                nfcTag.value = `${tag.id}\n${tag.technologies.join(", ")}\n${tag.ndefText}`
                nfcStatus.value = "tag discovered"
            }))
            return stops
        },
        (stops: Array<() => void> | undefined): void => {
            if (stops !== undefined) {
                for (let i: int = 0; i < stops.length; i++) stops[i]()
            }
            gyroSlot.call()
            sensors.stop(SensorType.GYROSCOPE)
            nfc.stopReading()
            location.stopUpdates()
        },
    )

    ScrollableColumn({
        contentAlignment: Alignment.CenterTop,
        contentGap: 18,
        padding: indents(20),
        heightPolicy: SizePolicy.Stretched,
    }) {
        Title("device")

        Text(info)

        // ---- Location ----
        // Buttons come before the status lines: in a short (freeform) window
        // the content is clipped, and a clipped button is unreachable — the
        // actions must stay in the first screenful, the results can scroll.
        LocationSection(locationStatus, locationFix, () => {
            if (location.permissionState === PermissionState.DENIED) {
                locationStatus.value = "permission denied — grant location to the app"
                return
            }
            // One-shot: currentFix() starts a short stream, resolves on the
            // first fix and stops itself — a continuous stream for a single
            // position would pin GPS at 1 Hz until an explicit stop.
            locationStatus.value = "locating…"
            location.currentFix(1).then((fix: GeoFix | undefined): void => {
                if (fix === undefined) {
                    locationStatus.value =
                        `unavailable: ${describeResult(location.lastResult, location.lastErrorText)}`
                    return
                }
                locationStatus.value = "ok — stream stopped after first fix"
            })
        }, () => {
            location.stopUpdates()
            locationStatus.value = "stream stopped"
        })

        // ---- NFC ----
        NfcSection(nfcStatus, nfcTag, () => {
            const started = nfc.startReading()
            if (started !== DeviceResult.OK) {
                nfcStatus.value = `cannot start: ${describeNfcStart(nfc, started)}`
                return
            }
            nfcStatus.value = "waiting for a tag…"
        }, () => {
            nfc.stopReading()
            nfcStatus.value = "reader stopped"
        })

        // ---- Sensors ----
        SensorSection(sensorInfos, sensorStatus, gyroSample, () => {
            // Re-watching unsubscribes first so callbacks never accumulate.
            gyroSlot.call()
            // 12 Hz: easy to read live, light on battery.
            const gyro = sensors.gyroscope()
            const started = gyro.start(12)
            if (started !== DeviceResult.OK) {
                sensorStatus.value =
                    `unavailable: ${describeResult(sensors.lastResult, sensors.lastErrorText)}`
                return
            }
            sensorStatus.value = "watching gyro (rad/s) — tilt the device"
            gyroSlot.set(gyro.onSample(12, (sample: MotionSample) => {
                gyroSample.value =
                    `x ${sample.x.toFixed(3)}  y ${sample.y.toFixed(3)}  z ${sample.z.toFixed(3)}`
            }))
        }, () => {
            gyroSlot.call()
            sensors.stop(SensorType.GYROSCOPE)
            sensorStatus.value = "gyro stopped"
        })
    }
}

@memo
function LocationSection(
    status: MutableState<string>,
    fix: MutableState<string>,
    onGetLocation: (event: PointerEvent) => void,
    onStopUpdates: (event: PointerEvent) => void,
): void {
    Column({ contentGap: 4, color: Color.Transparent }) {
        Text("location", { fontStyle: FontStyle.BOLD })
        Row({ contentGap: 8 }) {
            Button({ onClick: onGetLocation }, () => { Text("Get location") })
            Button({ onClick: onStopUpdates }, () => { Text("Stop updates") })
        }
        // MutableState params stay reactive: read .value in the memo body,
        // not via a captured local — see Coding Standards.
        Text(status.value)
        Text(fix.value)
    }
}

@memo
function NfcSection(
    status: MutableState<string>,
    tag: MutableState<string>,
    onReadTag: (event: PointerEvent) => void,
    onStopReader: (event: PointerEvent) => void,
): void {
    Column({ contentGap: 4, color: Color.Transparent }) {
        Text("nfc", { fontStyle: FontStyle.BOLD })
        Row({ contentGap: 8 }) {
            Button({ onClick: onReadTag }, () => { Text("Read tag") })
            Button({ onClick: onStopReader }, () => { Text("Stop reader") })
        }
        Text(status.value)
        Text(tag.value)
    }
}

@memo
function SensorSection(
    infos: SensorInfo[],
    status: MutableState<string>,
    sample: MutableState<string>,
    onWatchGyro: (event: PointerEvent) => void,
    onStopGyro: (event: PointerEvent) => void,
): void {
    Column({ contentGap: 4, color: Color.Transparent }) {
        Text("sensors", { fontStyle: FontStyle.BOLD })
        Row({ contentGap: 8 }) {
            Button({ onClick: onWatchGyro }, () => { Text("Watch gyro") })
            Button({ onClick: onStopGyro }, () => { Text("Stop") })
        }
        // Actions stay above the (long) discovery table — same clipping rule
        // as the sections above.
        Text(status.value)
        Text(sample.value)
        Text(`${infos.length} discovered`, { fontStyle: FontStyle.BOLD, fontSize: 12 })
        // Column widths are shared by the header and every row so they line
        // up: name takes the remaining width, type and rate are fixed.
        Row({ contentGap: 12 }) {
            Container({ widthPolicy: SizePolicy.Stretched }) {
                Text("sensor", { fontStyle: FontStyle.BOLD, fontSize: 12 })
            }
            Container({ width: 96 }) {
                Text("type", { fontStyle: FontStyle.BOLD, fontSize: 12 })
            }
            Container({ width: 56 }) {
                Text("max Hz", { fontStyle: FontStyle.BOLD, fontSize: 12 })
            }
        }
        Repeat(infos.length, (i: int) => {
            const s = infos[i]
            Row({ contentGap: 12 }) {
                Container({ widthPolicy: SizePolicy.Stretched }) {
                    Text(s.name, { fontSize: 12 })
                }
                Container({ width: 96 }) {
                    Text(sensorTypeLabel(s.type), { fontSize: 12 })
                }
                Container({ width: 56 }) {
                    Text(describeRate(s.maxRateHz), { fontSize: 12 })
                }
            }
        })
    }
}

/** Holds one unsubscribe closure across memo re-evaluations. */
class UnsubscribeSlot {
    private stop: (() => void) | undefined = undefined

    set(stop: () => void): void {
        this.stop = stop
    }

    call(): void {
        // this-field narrowing doesn't flow into the branch — copy to a local.
        const stop = this.stop
        if (stop !== undefined) {
            stop()
            this.stop = undefined
        }
    }
}

/** Short label for the discovery table's type column. */
function sensorTypeLabel(type: SensorType): string {
    if (type === SensorType.ACCELEROMETER) return "accel"
    if (type === SensorType.GYROSCOPE) return "gyro"
    if (type === SensorType.MAGNETIC_FIELD) return "mag"
    if (type === SensorType.ORIENTATION) return "orient"
    if (type === SensorType.AMBIENT_LIGHT) return "light"
    if (type === SensorType.PROXIMITY) return "prox"
    if (type === SensorType.PRESSURE) return "press"
    if (type === SensorType.GRAVITY) return "grav"
    if (type === SensorType.LINEAR_ACCELERATION) return "lin"
    if (type === SensorType.ROTATION_VECTOR) return "rotvec"
    if (type === SensorType.GAME_ROTATION_VECTOR) return "gamerv"
    if (type === SensorType.PEDOMETER) return "steps"
    return "other"
}

function describeRate(maxRateHz: double): string {
    // 0 means the platform did not report a rate limit.
    if (maxRateHz <= 0.0) return "n/a"
    return maxRateHz.toFixed(0)
}

function describeResult(result: DeviceResult, errorText: string): string {
    if (errorText.length > 0) return `${result.valueOf()} (${errorText})`
    return `${result.valueOf()}`
}

function describeNfcStart(nfc: NfcReader, result: DeviceResult): string {
    if (result === DeviceResult.UNSUPPORTED && nfc.supportState === Availability.UNKNOWN)
        return "unsupported: no NFC backend on this platform"
    return describeResult(result, nfc.lastErrorText)
}
