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
    AestheticProfileId,
    FEATURE_VECTOR_VERSION,
    JudgementReport,
    featureCosineSimilarity,
    featureDistance,
    featureMask,
    featureVector,
    featureVectorNames,
    distanceToProfileTarget,
    profileTargetVector
} from "arktsx.aesthetics"

/** A report with exactly the given axes assessed; everything else missing. */
function reportWith(axes: Map<string, double>): JudgementReport {
    const full = new Map<string, double>()
    const names = featureVectorNames()
    for (let i = 0; i < names.length; i++) {
        full.set(names[i], -1.0)
    }
    for (const key of axes.keys()) {
        full.set(key, axes.get(key)!)
    }
    const layers = new Map<string, string>()
    return new JudgementReport(
        "synthetic", "US — bold hierarchy", full, [], [], "", 0, -1.0, -1.0, -1.0, [], -1.0, layers)
}

export function main(): void {
    suite("Feature vector") {
        test("layout is versioned and pinned: 13 axes then coverage, meanSaturation, neuralPrior") {
            Assert.equal(FEATURE_VECTOR_VERSION, 1)
            const names = featureVectorNames()
            Assert.equal(names.length, 16)
            Assert.equal(names[0], "alignment")
            Assert.equal(names[11], "fit")
            Assert.equal(names[12], "symmetry")
            Assert.equal(names[13], "coverage")
            Assert.equal(names[14], "meanSaturation")
            Assert.equal(names[15], "neuralPrior")
        }
        test("vector places assessed features at pinned indices; missing stay -1 with mask 0") {
            const axes = new Map<string, double>()
            axes.set("alignment", 1.0)
            axes.set("hierarchy", 0.5)
            const report = reportWith(axes)
            const vector = featureVector(report)
            Assert.equal(vector.length, 16)
            Assert.equal(vector[0], 1.0)
            Assert.equal(vector[9], 0.5)
            Assert.equal(vector[1], -1.0)
            Assert.equal(vector[15], -1.0)
            const mask = featureMask(report)
            Assert.equal(mask[0], 1.0)
            Assert.equal(mask[9], 1.0)
            Assert.equal(mask[1], 0.0)
        }
        test("distance: identical 0, disjoint -1, partial overlap ignores missing") {
            const a = new Map<string, double>()
            a.set("alignment", 1.0)
            a.set("spacing", 0.5)
            const b = new Map<string, double>()
            b.set("alignment", 0.5)
            b.set("spacing", 0.5)
            // |1.0-0.5| and |0.5-0.5| over 2 shared features -> 0.25
            Assert.equal(featureDistance(reportWith(a), reportWith(b)), 0.25)
            Assert.equal(featureDistance(reportWith(a), reportWith(a)), 0.0)
            const disjoint = new Map<string, double>()
            disjoint.set("fit", 1.0)
            Assert.equal(featureDistance(reportWith(a), reportWith(disjoint)), -1.0)
            // Overlap of one feature only: distance over that feature alone.
            const partial = new Map<string, double>()
            partial.set("alignment", 0.0)
            Assert.equal(featureDistance(reportWith(a), reportWith(partial)), 1.0)
        }
        test("cosine similarity is 1 for identical reports, -1 for disjoint") {
            const a = new Map<string, double>()
            a.set("alignment", 0.8)
            a.set("spacing", 0.4)
            const same = featureCosineSimilarity(reportWith(a), reportWith(a))
            Assert.isTrue(same > 0.9999)
            const disjoint = new Map<string, double>()
            disjoint.set("fit", 1.0)
            Assert.equal(featureCosineSimilarity(reportWith(a), reportWith(disjoint)), -1.0)
        }
        test("every profile has a 13-dim target in range, returned as a copy") {
            const ids = [AestheticProfileId.US, AestheticProfileId.EU, AestheticProfileId.CN, AestheticProfileId.JP]
            for (let i = 0; i < ids.length; i++) {
                const target = profileTargetVector(ids[i])
                Assert.equal(target.length, 13)
                for (let j = 0; j < target.length; j++) {
                    Assert.isTrue(target[j] >= 0.0 && target[j] <= 1.0)
                }
                // Defensive copy: mutating the returned array must not stick.
                target[0] = -1.0
                Assert.isTrue(profileTargetVector(ids[i])[0] >= 0.0)
            }
        }
        test("regional composites and distances read the cultural lens pattern") {
            // Hierarchy strong, balance weak: US (hierarchy weight 1.5) reads
            // this screen better than JP (balance weight 1.4, hierarchy 1.0).
            const axes = new Map<string, double>()
            axes.set("hierarchy", 1.0)
            axes.set("balance", 0.0)
            const report = reportWith(axes)
            const composites = report.regionalComposites()
            Assert.equal(composites.length, 4)
            Assert.equal(composites[0], 0.6)   // (1.0*1.5 + 0.0*1.0) / 2.5
            Assert.equal(composites[3], 1.0 / 2.4)
            Assert.isTrue(composites[0] > composites[3])
            const distances = report.regionalDistances()
            Assert.equal(distances.length, 4)
            for (let i = 0; i < distances.length; i++) {
                Assert.isTrue(distances[i] >= 0.0)
            }
            // Empty reports stay honestly unassessed.
            const empty = reportWith(new Map<string, double>())
            Assert.equal(empty.regionalComposites()[0], -1.0)
            Assert.equal(empty.regionalDistances()[0], -1.0)
        }
        test("distance to target grows as the report moves away from the profile") {
            const nearUs = new Map<string, double>()
            nearUs.set("alignment", 0.80)
            nearUs.set("hierarchy", 0.80)
            const farUs = new Map<string, double>()
            farUs.set("alignment", 0.10)
            farUs.set("hierarchy", 0.10)
            const near = distanceToProfileTarget(reportWith(nearUs), AestheticProfileId.US)
            const far = distanceToProfileTarget(reportWith(farUs), AestheticProfileId.US)
            Assert.isTrue(near < 0.05)
            Assert.isTrue(far > 0.6)
        }
    }
}
