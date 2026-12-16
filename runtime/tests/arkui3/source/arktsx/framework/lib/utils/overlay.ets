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

import { RuntimeProfiler } from "arkui.incremental.runtime"
import { FontLoader, } from "../graphics/fonts"
import {
    Canvas,
    RoundedRectangle,
    Paint,
    ParagraphBuilder,
    ParagraphStyle,
    TextStyle as SkTextStyle,
    Platform,
} from "arktsx.graphics"

export function drawUtilityOverlay(message: string, canvas: Canvas): void {
    let width = 260
    let textStyle = SkTextStyle.make()
    textStyle.setColor(0xff000000.toInt())
    textStyle.fontSize = 12
    textStyle.fontFamilies
    textStyle.setFontFamilies(Platform.defaultFontFamilies)
    let paragraph = ParagraphBuilder.make(
        ParagraphStyle.make(),
        FontLoader.fontCollection
    )
    .pushStyle(textStyle)
    .addText(message)
    .popStyle()
    .build()
    paragraph.layout((width - 40).toFloat())

    let cornerOffset = 20
    let height = paragraph.height + 40
    let corners = 10
    let rect = RoundedRectangle.makeXYWH(
        cornerOffset.toFloat(), cornerOffset.toFloat(), width.toFloat(), height, [corners.toFloat(), corners.toFloat(), corners.toFloat(), corners.toFloat()]
    )
    let brush = Paint.make()
    brush.color = 0xaaffffff.toInt()
    canvas.drawRRect(rect, brush)

    paragraph.paint(canvas, (cornerOffset + 20).toFloat(), (cornerOffset + 20).toFloat())
}

export function maybeDrawStats(canvas: Canvas): void {
    const profiler = RuntimeProfiler.instance
    if (profiler === undefined) return
    let msg = profiler.getReport()
    profiler.reset()
    drawUtilityOverlay(msg, canvas)
}

export function maybeDrawMemoryStats(frameCount: number, totalFrames: number, canvas: Canvas): void {
    // TODO: implement memory usage
    // const profiler = MemoryStats.stats
    // if (profiler === undefined) return

    // let msg = profiler.getReport(frameCount, totalFrames)

    // drawUtilityOverlay(msg, canvas)
}
