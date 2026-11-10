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

// NFC tests run against the simulated backend (run:test sets
// ARKTSX_DEVICE_SIMULATE=1): a deterministic virtual NDEF tag is served
// the moment reader mode starts, so waitForTag resolves immediately.

import { Assert, Async, suite, test } from "@koalaui/harness"
import { Availability, DeviceResult, NfcReader } from "arktsx.device"

export async function main(): Promise<void> {
  suite("Nfc state") {
    test("supportState is PRESENT in simulation") {
      const nfc = NfcReader.create()
      Assert.equal(nfc.supportState, Availability.PRESENT, "simulation reports NFC hardware")
    }

    test("enabledState is PRESENT in simulation") {
      const nfc = NfcReader.create()
      Assert.equal(nfc.enabledState, Availability.PRESENT, "simulation reports the radio on")
    }

    test("a fresh reader is not reading") {
      const nfc = NfcReader.create()
      Assert.isFalse(nfc.isReading, "no reading before start")
    }

    test("stopReading without start is an idempotent OK") {
      const nfc = NfcReader.create()
      Assert.equal(nfc.stopReading(), DeviceResult.OK, "stop before start is OK")
    }

    test("start/stop cycle toggles isReading") {
      const nfc = NfcReader.create()
      Assert.equal(nfc.startReading(), DeviceResult.OK, "simulated reader mode starts")
      Assert.isTrue(nfc.isReading, "reading after start")
      Assert.equal(nfc.stopReading(), DeviceResult.OK, "stop succeeds")
      Assert.isFalse(nfc.isReading, "not reading after stop")
    }

  }

  await Async.suite("Nfc reader (async)", async () => {
    await Async.test("waitForTag without start rejects", async () => {
      const nfc = NfcReader.create()
      let rejected = false
      try {
        await nfc.waitForTag()
      } catch (error) {
        rejected = true
      }
      Assert.isTrue(rejected, "waitForTag must reject when reader mode is not active")
    })

    await Async.test("virtual tag is discovered with NDEF payload", async () => {
      const nfc = NfcReader.create()
      Assert.equal(nfc.startReading(), DeviceResult.OK, "start reader mode")
      await nfc.waitForTag()
      const tag = nfc.lastTag
      Assert.equal(tag.id, "04A11234567890", "deterministic virtual tag UID")
      Assert.isTrue(tag.hasNdef, "virtual tag carries NDEF")
      Assert.equal(tag.ndefText, "https://arktsx.dev/nfc-sim", "NDEF URI payload")
      Assert.isTrue(tag.technologies.length >= 2, `expected NfcA + Ndef, got ${tag.technologies.length} technologies`)
      Assert.equal(tag.technologies[0], "NfcA", "first technology is NfcA")
      Assert.equal(tag.technologies[1], "Ndef", "second technology is Ndef")
      Assert.equal(nfc.stopReading(), DeviceResult.OK, "stop reader mode")
    })
  })
}
