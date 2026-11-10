/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { PathFillMode } from "arktsx.graphics"

function inverse(mode: PathFillMode): PathFillMode {
    switch (mode) {
        case PathFillMode.WINDING:
            return PathFillMode.INVERSE_WINDING
        case PathFillMode.INVERSE_WINDING:
            return PathFillMode.WINDING
        case PathFillMode.EVEN_ODD:
            return PathFillMode.INVERSE_EVEN_ODD
        case PathFillMode.INVERSE_EVEN_ODD:
            return PathFillMode.EVEN_ODD
        default:
            throw new Error("Unknown PathFillMode")
    }
}

function isInverse(mode: PathFillMode): boolean {
    return mode === PathFillMode.INVERSE_WINDING
        || mode === PathFillMode.INVERSE_EVEN_ODD
}

export function main(): void {
    suite("PathFillMode") {
        test(".inverse() returns inversed values") {
            Assert.equal(inverse(PathFillMode.WINDING).valueOf(), PathFillMode.INVERSE_WINDING.valueOf())
            Assert.equal(inverse(PathFillMode.INVERSE_WINDING).valueOf(), PathFillMode.WINDING.valueOf())
            Assert.equal(inverse(PathFillMode.EVEN_ODD).valueOf(), PathFillMode.INVERSE_EVEN_ODD.valueOf())
            Assert.equal(inverse(PathFillMode.INVERSE_EVEN_ODD).valueOf(), PathFillMode.EVEN_ODD.valueOf())
        }

        test(".isInverse returns the proper value") {
            Assert.isFalse(isInverse(PathFillMode.WINDING))
            Assert.isTrue(isInverse(PathFillMode.INVERSE_WINDING))
            Assert.isFalse(isInverse(PathFillMode.EVEN_ODD))
            Assert.isTrue(isInverse(PathFillMode.INVERSE_EVEN_ODD))
        }

        test(".value returns the proper value") {
            Assert.equal(PathFillMode.WINDING.valueOf(), 0)
            Assert.equal(PathFillMode.EVEN_ODD.valueOf(), 1)
            Assert.equal(PathFillMode.INVERSE_WINDING.valueOf(), 2)
            Assert.equal(PathFillMode.INVERSE_EVEN_ODD.valueOf(), 3)
        }
    }
}
