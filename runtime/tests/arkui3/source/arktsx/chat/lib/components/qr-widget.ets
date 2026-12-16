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
 * WITHOUT WARRANTIES OR CONDITIONS of ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { memoize } from 'arkui.incremental.runtime'
import { Canvas, Paint, RoundedRectangle } from 'arktsx.graphics'
import { QrCode, Ecc } from 'arktsx.qr'
import {
    RoundedCorners,
    Color,
    Size,
    CanvasCore,
    indents,
} from 'arktsx.ui'
import {
    CustomComponentDescriptor,
    CustomChildrenMode,
    CustomComponentRegistry,
    ComponentCommonOptions,
    currentSurfaceState,
    DynamicType,
} from 'arktsx.a2ui'

const QR_MAX_INPUT_LENGTH: int = 2000

function drawQrCode(qrcode: QrCode, canvas: Canvas, rect: RoundedRectangle, paint: Paint): void {
    const tileW = rect.width / qrcode.size.toFloat()
    const tileH = rect.height / qrcode.size.toFloat()

    for (let row = 0; row < qrcode.size; row++) {
        let colStart: int = -1
        for (let column = 0; column < qrcode.size; column++) {
            if (qrcode.getModule(row, column)) {
                if (colStart < 0) {
                    colStart = column
                }
            } else {
                if (colStart >= 0) {
                    canvas.drawRect(
                        rect.left + Math.floor(colStart.toFloat() * tileW).toFloat(),
                        rect.top + Math.floor(row.toFloat() * tileH).toFloat(),
                        rect.left + Math.floor(column.toFloat() * tileW + 1).toFloat(),
                        rect.top + Math.floor(row.toFloat() * tileH + tileH + 1).toFloat(),
                        paint)
                    colStart = -1
                }
            }
        }
        if (colStart >= 0) {
            canvas.drawRect(
                rect.left + Math.floor(colStart.toFloat() * tileW).toFloat(),
                rect.top + Math.floor(row.toFloat() * tileH).toFloat(),
                rect.left + Math.floor(qrcode.size.toFloat() * tileW + 1).toFloat(),
                rect.top + Math.floor(row.toFloat() * tileH + tileH + 1).toFloat(),
                paint)
        }
    }
}

function parseColor(name: string, defaultColor: Color): Color {
    switch (name.toLowerCase()) {
        case "black": return Color.Black
        case "white": return Color.White
        case "red": return Color.Red
        case "green": return Color.Green
        case "blue": return Color.Blue
        case "transparent": return Color.Transparent
        default: return defaultColor
    }
}

@memo
function QrWidgetRender(props: ComponentCommonOptions, @memo content?: () => void): void {
    const rawJson = props.rawJson
    const text = rawJson?.tryGetString("text") ?? ""
    const w = Math.max(50.0, rawJson?.tryGetElement("width")?.asDouble() ?? 200.0)
    const h = Math.max(50.0, rawJson?.tryGetElement("height")?.asDouble() ?? 200.0)
    const bgColorName = rawJson?.tryGetString("backgroundColor") ?? "white"
    const fgColorName = rawJson?.tryGetString("color") ?? "black"
    const surfaceState = currentSurfaceState()

    const basePath = `/qr/${props.id}`
    const resolvedText = (surfaceState.resolveDynamicValueNonMemo(`${basePath}/text`, DynamicType.StringType) as string | undefined) ?? text

    const bgColor = parseColor(bgColorName, Color.White)
    const fgColor = parseColor(fgColorName, Color.Black)

    const qrData = resolvedText.length > 0 ? resolvedText.substring(0, QR_MAX_INPUT_LENGTH) : " "
    const code: QrCode = memoize((): QrCode => QrCode.encodeText(qrData, Ecc.MEDIUM))

    const paint = memoize((): Paint => {
        const p = Paint.make()
        p.color = fgColor.value
        return p
    })

    CanvasCore(
        { size: new Size(w.toInt(), h.toInt()), backgroundColor: bgColor, corners: RoundedCorners.dp(8), padding: indents(8) },
        (canvas: Canvas, rect: RoundedRectangle): void => {
            drawQrCode(code, canvas, rect, paint)
        }
    )
}

export function registerQrWidget(registry: CustomComponentRegistry): void {
    registry.register(
        new CustomComponentDescriptor(
            "QrWidget",
            CustomChildrenMode.None,
            QrWidgetRender
        )
    )
}
