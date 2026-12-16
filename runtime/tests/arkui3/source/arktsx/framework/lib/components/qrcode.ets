/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { memoize } from 'arkui.incremental.runtime'
import { Canvas, Paint, RoundedRectangle } from 'arktsx.graphics'
import { Color } from '../graphics/color'
import { CanvasCore } from './canvas'
import { UseComponentInfo } from './component'
import { QrCode, Ecc } from './qrcodegen'
import { Style } from './style'

/**
 * Create visual representation of the QR code for text.
 *
 * @param text - text encoded to the QR code
 * @param style - style of the component, size is mandatory
 * @param color - color to render the code with (for background color from style is used)
 * @param content - content UI function
 */
@memo
export function QRCode(
    text: string,
    style: Style,
    color: Color = Color.Black,
    @memo content?: () => void
): void {
    const code = memoize(() => QrCode.encodeText(text, Ecc.MEDIUM))
    QRCodeImpl('QRCode', code, style, color, content)
}

/**
 * Create visual representation of the QR code for binary data.
 *
 * @param data - binary data encoded to the QR code
 * @param style - style of the component, size is mandatory
 * @param color - color to render the code with (for background color from style is used)
 * @param content - content UI function
 */
@memo
export function QRCodeBinary(
    data: Array<byte>,
    style: Style,
    color: Color = Color.Black,
    @memo content?: () => void
): void {
    const code = memoize(() => QrCode.encodeBinary(Array.from(data), Ecc.MEDIUM))
    QRCodeImpl('QRCodeBinary', code, style, color, content)
}

@memo
function QRCodeImpl(
    name: string,
    code: QrCode,
    style: Style,
    color: Color = Color.Black,
    @memo content?: () => void
) {
    CanvasCore(style, (canvas: Canvas, rect: RoundedRectangle) => {
        drawQRCode(code, canvas, rect, color)
    }) {
        UseComponentInfo({ name: name })
        content?.()
    }
}

/**
 * Draw the QR code modules onto a canvas.
 * Contiguous dark modules on each row are batched into a single drawRect
 * call to reduce draw call overhead.
 */
function drawQRCode(qrcode: QrCode, canvas: Canvas, rect: RoundedRectangle, fgColor: Color) {
    const tileW = rect.width / qrcode.size.toFloat()
    const tileH = rect.height / qrcode.size.toFloat()

    let paint = Paint.make()
    paint.color = fgColor.value

    // Scan each row and batch contiguous dark modules into a single drawRect
    for (let row = 0; row < qrcode.size; row++) {
        let colStart: int = -1
        for (let column = 0; column < qrcode.size; column++) {
            if (qrcode.getModule(row, column)) {
                if (colStart < 0) {
                    colStart = column
                }
            } else {
                if (colStart >= 0) {
                    // Draw the run from colStart to column-1 inclusive.
                    // Right edge = floor(column * tileW + 1), which is the right edge of
                    // the last dark module at (column-1): floor((column-1+1)*tileW + 1).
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
            // Row ended with a dark run; draw to the right edge of the last module.
            canvas.drawRect(
                rect.left + Math.floor(colStart.toFloat() * tileW).toFloat(),
                rect.top + Math.floor(row.toFloat() * tileH).toFloat(),
                rect.left + Math.floor(qrcode.size.toFloat() * tileW + 1).toFloat(),
                rect.top + Math.floor(row.toFloat() * tileH + tileH + 1).toFloat(),
                paint)
        }
    }
    paint.close()
}
