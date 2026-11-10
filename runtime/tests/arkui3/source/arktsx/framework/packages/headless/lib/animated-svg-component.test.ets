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
    AnimatedSVG,
    ApplicationContext,
    Column,
    indents,
    Text,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

const ANIMATED_SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200">' +
    '<rect width="200" height="200" fill="hsl(200,50%,40%)"/>' +
    '<style>@keyframes spin{from{transform:rotate(0deg)}to{transform:rotate(360deg)}}</style>' +
    '<g style="animation:spin 2s linear infinite; transform-origin:100px 100px;">' +
    '<rect x="90" y="20" width="20" height="160" fill="hsl(40,80%,60%)"/></g>' +
    '</svg>'

@memo
function App(context: ApplicationContext) {
    Column({ widthSpec: "100%", heightSpec: "100%", padding: indents(8) }) {
        Text("component test", { fontSize: 14 })
        AnimatedSVG(ANIMATED_SVG, { width: 200, height: 200 })
    }
}

export function testAnimatedSvgComponent(): void {
    const steps: HeadlessTestStep[] = [{ name: "render" }]
    runHeadlessTest(App, steps, {
        testName: "animated-svg-component",
        frameWidth: 240,
        frameHeight: 260,
    })
}
