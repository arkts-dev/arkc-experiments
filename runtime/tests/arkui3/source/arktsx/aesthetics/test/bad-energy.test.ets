/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
import {
    badEnergyMap,
    badEnergyToJSON,
    blankRaster,
    cleanCardBoxes,
    cleanCardRaster,
    clutteredCardRaster,
    misregisteredCardRaster,
    mushVersusCrispRaster,
    singleCardBoxes,
} from "arktsx.aesthetics"

export function main(): void {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    suite("Bad-energy localization") {
        test("blank frame has no bad energy") {
            const map = badEnergyMap(blankRaster(128))
            Assert.equal(map.regions.length, 0)
            Assert.equal(map.busynessP95, 0.0)
        }
        test("zones track the slide body — every zone overlaps a card") {
            const map = badEnergyMap(cleanCardRaster(), cleanCardBoxes())
            Assert.isTrue(map.regions.length >= 1)
            const cards: double[][] = [
                [16.0, 40.0, 56.0, 120.0],
                [86.0, 40.0, 56.0, 120.0],
                [156.0, 40.0, 56.0, 120.0],
                [16.0, 200.0, 196.0, 100.0],
            ]
            for (let i: int = 0; i < map.regions.length; i++) {
                const r = map.regions[i]
                let onBody = false
                for (let c: int = 0; c < cards.length; c++) {
                    if (r.minX < cards[c][0] + cards[c][2] && r.maxX > cards[c][0] &&
                        r.minY < cards[c][1] + cards[c][3] && r.maxY > cards[c][1]) {
                        onBody = true
                        break
                    }
                }
                Assert.isTrue(onBody)
            }
        }
        test("adrift content zones, cites the component, and leaks") {
            // One card rendered ~7 cells from its claimed box: it is the
            // slide's visual load (zone), its edges are unexplained by the
            // tree (leak signature), and the zone cites the component.
            const map = badEnergyMap(misregisteredCardRaster(), singleCardBoxes())
            Assert.isTrue(map.regions.length >= 1)
            // The rendered rect (96, 140, 80x130).
            let covered = false
            for (let i: int = 0; i < map.regions.length; i++) {
                const r = map.regions[i]
                if (r.minX < 176.0 && r.maxX > 96.0 && r.minY < 270.0 && r.maxY > 140.0) {
                    covered = true
                    break
                }
            }
            Assert.isTrue(covered)
            let leakTotal: double = 0.0
            for (let i: int = 0; i < map.regions.length; i++) {
                leakTotal += map.regions[i].leakEnergy
            }
            Assert.isTrue(leakTotal > 0.0)
            Assert.isTrue(map.regions[0].componentIds.length > 0)
        }
        test("verdicts: mush reads unstructured, crisp card does not") {
            const map = badEnergyMap(mushVersusCrispRaster())
            let mushUnstructured = false
            let crispClean = true
            for (let i: int = 0; i < map.regions.length; i++) {
                const r = map.regions[i]
                if (r.maxX <= 120.0) {
                    // left half — the mush block
                    if (r.verdict == "unstructured") mushUnstructured = true
                } else if (r.minX >= 120.0) {
                    // right half — the crisp card
                    if (r.verdict == "unstructured") crispClean = false
                }
            }
            Assert.isTrue(mushUnstructured)
            Assert.isTrue(crispClean)
        }
        test("JSON serialization round-trips the essentials") {
            const map = badEnergyMap(clutteredCardRaster(), cleanCardBoxes())
            const json = badEnergyToJSON(map)
            Assert.isTrue(json.indexOf("\"regionCount\"") > 0)
            Assert.isTrue(json.indexOf("\"regions\"") > 0)
            Assert.isTrue(json.indexOf("\"busynessP95\"") > 0)
            Assert.isTrue(json.indexOf("\"usedTree\":true") > 0 || json.indexOf("\"usedTree\": true") > 0)
        }
    }
}
