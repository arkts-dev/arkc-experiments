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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ApplicationContext,
    ApplicationControl,
    Column,
    Text,
    SVGImage,
    ImageFit,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

const simpleRectSvg = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><rect x="10" y="10" width="80" height="80" fill="red"/></svg>'

const circleSvg = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><circle cx="50" cy="50" r="40" fill="blue"/></svg>'

@memo
function SVGImageTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 4,
    }) {
        Text("SVG Image Test", { fontSize: 20 })
        Text("Rect SVG:", { fontSize: 14 })
        SVGImage(simpleRectSvg, {
            width: 100,
            height: 100,
            imageFit: ImageFit.Contain,
        })
        Text("Circle SVG:", { fontSize: 14 })
        SVGImage(circleSvg, {
            width: 100,
            height: 100,
            imageFit: ImageFit.Contain,
        })
    }
}

export function testSVGImage(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
            captureSemantics: true,
        },
    ]
    runHeadlessTest(SVGImageTestApp, steps, {
        testName: "svg-image",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 400,
        captureSemantics: true,
    })
}
