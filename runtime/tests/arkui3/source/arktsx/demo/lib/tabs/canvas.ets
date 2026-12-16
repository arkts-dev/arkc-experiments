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
import { CanvasCore, Button, layout, Color, indents, Column,
         roundedCornersPct, shadow, Measurable, Placeable, LayoutFns, Component,
         ZStack, Alignment, SizePolicy, tr } from "arktsx.ui"
import { Canvas, Paint, RoundedRectangle } from "arktsx.graphics"
import { Title } from "../utils/headers"

@memo
export function TabCanvas(): void {
    // The canvas paints the background scene; the button panel floats centered
    // over it — a z-axis overlay, so ZStack is the natural container.
    Column({ contentGap: 10, padding: indents(10) }) {
        Title("canvas")
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
    }) {
        CanvasCore({
            backgroundColor: Color.Gray,
        }, (canvas: Canvas, rect: RoundedRectangle) => {
            let myPaint: Paint = Paint.make();
            myPaint.setColor(Color.Lime.value)
            canvas.drawCircle(rect.left + 100, rect.top + 100, 30, myPaint)
        })
        Component({
            color: Color.White,
            padding: indents(20),
            corners: roundedCornersPct(20),
            shadow: shadow()
        }){
            // Simple example of column implementation
            Button({ text: tr("button1") }) {}
            Button({ text: tr("button2") }) {}
            Button({ text: tr("button3") }) {}
            layout({
                measure: (width: float, height: float, measurable: Measurable) => {
                    const gapX: float = 50
                    const gapY: float = 10
                    height = 0
                    let widthComponent = 0
                    for (let i = 0; i < measurable.children.length; i++) {
                        height += measurable.children[i].height + gapY
                        widthComponent = (widthComponent.toFloat() + measurable.children[i].width).toInt()
                    }
                    widthComponent = (widthComponent.toFloat() + gapX * (measurable.children.length + 1).toFloat()).toInt()
                    const amountIndents = 40
                    height += amountIndents - gapY
                    measurable.setSize(Math.min(widthComponent, width).toFloat(), height)
                },
                place: (width: float, height: float, placeable: ReadonlyArray<Placeable>) => {
                    const gapX: float = 70
                    const gapY: float = 10
                    let nextX: float = 0
                    let nextY: float = 0
                    let widthComponent: float = 0
                    for (let i = 0; i < placeable.length; i++) {
                        const it = placeable[i]
                        widthComponent += it.width
                    }
                    widthComponent += gapX * (placeable.length - 1).toFloat()
                    nextX = (width - widthComponent) / 2
                    for (let i = 0; i < placeable.length; i++) {
                        const it = placeable[i]
                        it.place(nextX, nextY)
                        nextX += gapX + it.width
                        nextY += gapY + it.height
                    }
                }
            } as LayoutFns)
        }
    }
    }
}
