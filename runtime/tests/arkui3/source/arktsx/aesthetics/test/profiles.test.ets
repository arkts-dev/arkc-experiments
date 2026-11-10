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
import {
    AestheticAxis,
    AestheticProfileId,
    AestheticThresholds,
    allAestheticProfiles,
    aestheticProfileToString,
    effectiveContrastBodyMin,
    effectiveDensityBand,
    getAestheticProfile,
    parseAestheticProfile
} from "arktsx.aesthetics"

export function main(): void {
    suite("Aesthetic profiles") {
        test("registry has the four regional profiles with distinct stances") {
            const profiles = allAestheticProfiles()
            Assert.equal(profiles.length, 4)
            for (let i = 0; i < profiles.length; i++) {
                Assert.isTrue(profiles[i].persona.length > 0)
                Assert.isTrue(profiles[i].rubricDelta.length > 0)
            }
            const labels = profiles.map((p) => p.label)
            Assert.isTrue(labels[0] !== labels[1])
        }
        test("profile round-trips through its string name") {
            Assert.equal(aestheticProfileToString(AestheticProfileId.US), "us")
            Assert.equal(aestheticProfileToString(AestheticProfileId.EU), "eu")
            Assert.equal(aestheticProfileToString(AestheticProfileId.CN), "cn")
            Assert.equal(aestheticProfileToString(AestheticProfileId.JP), "jp")
            Assert.equal(parseAestheticProfile("us"), AestheticProfileId.US)
            Assert.equal(parseAestheticProfile("jp"), AestheticProfileId.JP)
        }
        test("unknown profile name throws") {
            let threw = false
            try {
                parseAestheticProfile("au")
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw)
        }
        test("density bands and contrast floors shift per profile") {
            const us = effectiveDensityBand(getAestheticProfile(AestheticProfileId.US))
            const cn = effectiveDensityBand(getAestheticProfile(AestheticProfileId.CN))
            const jp = effectiveDensityBand(getAestheticProfile(AestheticProfileId.JP))
            // CN tolerates more ink than JP, by both band edges.
            Assert.isTrue(cn[1] > jp[1])
            Assert.isTrue(cn[0] > jp[0])
            // US widens whitespace (lowers the empty floor from the default).
            Assert.equal(us[0], 0.12)
            Assert.equal(us[0] < AestheticThresholds.DENSITY_LOW, true)
            // EU pins the strict WCAG floor explicitly.
            Assert.equal(effectiveContrastBodyMin(getAestheticProfile(AestheticProfileId.EU)), 4.5)
        }
        test("axis weights default to 1.0 when the profile does not lean") {
            const us = getAestheticProfile(AestheticProfileId.US)
            Assert.equal(us.weightFor(AestheticAxis.CHURN), 1.0)
            Assert.isTrue(us.weightFor(AestheticAxis.HIERARCHY) > 1.0)
        }
    }
}
