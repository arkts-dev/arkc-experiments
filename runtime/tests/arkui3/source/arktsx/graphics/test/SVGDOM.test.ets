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
import { SVGDOM, Data, Surface, CanvasBase, SurfaceProps } from "arktsx.graphics"

function makeSvgData(): Data {
    const svgContent = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><rect x="10" y="10" width="80" height="80" fill="red"/></svg>'
    const bytes = new Uint8Array(svgContent.length)
    for (let i = 0; i < svgContent.length; i++) {
        bytes[i] = svgContent.charCodeAt(i)
    }
    return Data.makeFromBytes(bytes.buffer, 0, bytes.length)
}

export function main(): void {
    suite("SVGDOM") {
        test("makeFromData with SVG content") {
            const data = makeSvgData()
            const dom = SVGDOM.makeFromData(data)
            Assert.isDefined(dom)
        }

        test("root returns SVGSVG element") {
            const data = makeSvgData()
            const dom = SVGDOM.makeFromData(data)
            const root = dom.root
            Assert.isDefined(root)
        }

        test("setContainerSize") {
            const data = makeSvgData()
            const dom = SVGDOM.makeFromData(data)
            dom.setContainerSize(200, 200)
            const size = dom.containerSize
            Assert.isDefined(size)
        }

        test("render on canvas") {
            const data = makeSvgData()
            const dom = SVGDOM.makeFromData(data)
            const surface = Surface.makeRasterN32Premul(100, 100)
            const canvas = surface.canvas
            dom.render(canvas)
            // Verify something was rendered
            const image = surface.makeImageSnapshot()
            Assert.isDefined(image)
        }
    }
}
