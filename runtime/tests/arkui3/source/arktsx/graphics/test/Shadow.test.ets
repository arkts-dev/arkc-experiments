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
import {
    Path,
    Rect,
    ShadowUtils,
    Surface,
    Point3,
    PathDirection,
} from "arktsx.graphics"
import { peekPixels_ } from "./test-utils"

function rgbaColor(r: int, g: int, b: int, a: int = 0xFF): int {
    return (((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)).toInt()
}

export function main(): void {
    suite("Shadow") {
        test("can draw") {
            const surface = Surface.makeRasterN32Premul(100, 100)
            const canvas = surface.canvas
            canvas.clear(rgbaColor(0xFF, 0xFF, 0xFF))

            const path = Path.make()
            path.addRect(new Rect(10, 20, 30, 40), PathDirection.CLOCKWISE, 0)

            ShadowUtils.drawShadow(
                canvas,
                path,
                new Point3(0, 0, 7),
                new Point3(0, -300, 600),
                800,
                rgbaColor(0, 0, 0, 15),
                rgbaColor(0, 0, 0, 150),
                false,
                false
            )

            const image = surface.makeImageSnapshot()
            const pixels = image.peekPixels_()
            Assert.isDefined(pixels)

            const shadowColor = pixels!.getColor(16, 40)
            Assert.equal(shadowColor, rgbaColor(0x97, 0x97, 0x97))
        }

        test("tonal colors are stable") {
            const ambient = rgbaColor(0x12, 0x34, 0x56, 0x78)
            const spot = rgbaColor(0x9A, 0xBC, 0xDE, 0xF0)

            const ambient1 = ShadowUtils.computeTonalAmbientColor(ambient, spot)
            const ambient2 = ShadowUtils.computeTonalAmbientColor(ambient, spot)
            Assert.equal(ambient1, ambient2)

            const spot1 = ShadowUtils.computeTonalSpotColor(ambient, spot)
            const spot2 = ShadowUtils.computeTonalSpotColor(ambient, spot)
            Assert.equal(spot1, spot2)
        }
    }
}
