/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import { ColorSpace } from "arktsx.graphics"

export function main(): void {
    suite("ColorSpace") {
        test("makeSRGB") {
            const cs = ColorSpace.makeSRGB()
            Assert.isDefined(cs)
        }

        test("makeSRGBLinear") {
            const cs = ColorSpace.makeSRGBLinear()
            Assert.isDefined(cs)
        }

        test("makeDisplayP3") {
            const cs = ColorSpace.makeDisplayP3()
            Assert.isDefined(cs)
        }

        test("isSRGB") {
            const srgb = ColorSpace.makeSRGB()
            Assert.isTrue(srgb.isSRGB())
        }

        test("SRGB and SRGBLinear are different") {
            const srgb = ColorSpace.makeSRGB()
            const linear = ColorSpace.makeSRGBLinear()
            Assert.isFalse(linear.isSRGB())
        }
    }
}
