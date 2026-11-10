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
    CaseLayerVectors,
    convergenceMatrix,
    getAestheticProfile,
    meanAbsDiff,
    spearmanRankCorrelation
} from "arktsx.aesthetics"

function axes(alignment: double, spacing: double, density: double, color: double): Map<string, double> {
    const m = new Map<string, double>()
    m.set("alignment", alignment)
    m.set("spacing", spacing)
    m.set("density", density)
    m.set("color", color)
    return m
}

export function main(): void {
    suite("Layer convergence") {
        test("spearman: perfect agreement = 1, inversion = -1, -1 entries skipped") {
            Assert.isTrue(Math.abs(spearmanRankCorrelation([1, 2, 3, 4], [1, 2, 3, 4]) - 1.0) < 1e-9)
            Assert.isTrue(Math.abs(spearmanRankCorrelation([1, 2, 3, 4], [4, 3, 2, 1]) + 1.0) < 1e-9)
            Assert.isTrue(spearmanRankCorrelation([1, 2, -1, 3], [1, 2, 99, 3]) > 0.9)
            Assert.equal(spearmanRankCorrelation([-1, -1], [-1, -1]), -1.0)
        }
        test("meanAbsDiff over comparable pairs") {
            Assert.isTrue(Math.abs(meanAbsDiff([1, 2, 3], [1, 2, 3]) - 0.0) < 1e-9)
            Assert.isTrue(Math.abs(meanAbsDiff([0, 1, 1], [1, 2, 2]) - 1.0) < 1e-9)
        }
        test("l0 and l1 converge: both rank clean above cluttered") {
            const clean = new CaseLayerVectors(
                "clean",
                axes(0.9, 0.9, 0.9, 0.8),
                axes(0.8, 0.8, 0.8, 0.7),
                0.8,
                new Map<string, double>()
            )
            const cluttered = new CaseLayerVectors(
                "cluttered",
                axes(0.4, 0.3, 0.4, 0.3),
                axes(0.3, 0.2, 0.3, 0.2),
                0.2,
                new Map<string, double>()
            )
            const matrix = convergenceMatrix([clean, cluttered], getAestheticProfile(AestheticProfileId.US))
            // 3 axis-bearing pairs + 3 l2-scalar pairs.
            Assert.equal(matrix.length, 6)
            const l0l1 = matrix[0]
            Assert.equal(l0l1.layerA, "l0")
            Assert.equal(l0l1.layerB, "l1")
            Assert.isTrue(l0l1.compositeSpearman > 0.9)
            Assert.isTrue(l0l1.axisAgreement.length >= 4)
        }
    }
}
