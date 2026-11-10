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
import { rememberDisposable } from 'arkui.incremental.runtime'
import { Canvas, RoundedRectangle } from 'arktsx.graphics'
import {
    AnimatedSvgPainter,
    ApplicationContext,
    CanvasCore,
    Column,
    CustomDraw,
    indents,
    Row,
    Text,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

// A rotating bar (spin: 0→360° over 2s, origin at the center) plus a pulsing
// circle. The painter samples `elapsed` explicitly, so each of the three frames
// below is a deterministic snapshot of the animation — a frame-by-frame render.
const ANIMATED_SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200">' +
    '<rect width="200" height="200" fill="hsl(200,50%,40%)"/>' +
    '<style>@keyframes spin{from{transform:rotate(0deg)}to{transform:rotate(360deg)}}' +
    '@keyframes pulse{0%,100%{opacity:1}50%{opacity:0.2}}</style>' +
    '<g style="animation:spin 2s linear infinite; transform-origin:100px 100px;">' +
    '<rect x="90" y="20" width="20" height="160" fill="hsl(40,80%,60%)"/></g>' +
    '<circle cx="100" cy="100" r="30" fill="hsl(300,60%,70%)" style="animation:pulse 2s ease-in-out infinite"/>' +
    '</svg>'

/** One deterministic animation frame: the shared painter drawn at a fixed elapsed time. */
@memo
function SvgFrame(painter: AnimatedSvgPainter, elapsed: float): void {
    const onDraw: CustomDraw = (canvas: Canvas, rect: RoundedRectangle): void => {
        painter.draw(canvas, rect, elapsed)
    }
    CanvasCore({ width: 150, height: 150, clippable: true }, onDraw)
}

@memo
function AnimatedSvgTestApp(context: ApplicationContext) {
    const painter = rememberDisposable<AnimatedSvgPainter>(
        () => new AnimatedSvgPainter(ANIMATED_SVG),
        (p: AnimatedSvgPainter | undefined) => { p?.close() }
    )
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 8,
        padding: indents(8),
    }) {
        Text("Animated SVG — frame by frame", { fontSize: 18 })
        Row({ contentGap: 8 }) {
            SvgFrame(painter, 0f)    // bar at 0°, circle fully opaque
            SvgFrame(painter, 500f)  // bar at 90°, circle fading
            SvgFrame(painter, 1000f) // bar at 180°, circle at min opacity
        }
    }
}

export function testAnimatedSvg(): void {
    const steps: HeadlessTestStep[] = [
        { name: "frames", captureSemantics: true },
    ]
    runHeadlessTest(AnimatedSvgTestApp, steps, {
        testName: "animated-svg",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 500,
        frameHeight: 220,
        captureSemantics: true,
    })
}
