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
import { remember, rememberMutableState } from 'arkui.incremental.runtime'
import { Canvas, Font, Paint, RoundedRectangle } from 'arktsx.graphics'
import {
    CanvasCore,
    Column,
    Color,
    indents,
    DragAnimationState,
    DragHelper,
    UseDragSupport2D,
    UseOverDrag,
    UseWheelSupport2D,
} from 'arktsx.ui'
import { Title } from "../utils/headers"

@memo
export function TabDragHelper(): void {
    const color = rememberMutableState(true)
    const paint = remember(() => Paint.make())
    const font = remember(() => Font.makeDefault())
    const dragX = remember<DragHelper>(() => new DragHelper(0, 0)) // allowed offset in [0..Infinity)
    const dragY = remember<DragHelper>(() => new DragHelper(0, -1000, 1000)) // allowed offset in [-1000..1000]
    UseOverDrag(dragY) // allow simple over drag for vertical helper
    Column({ contentGap: 10, padding: indents(10) }) {
        Title("dragHelper")
    CanvasCore({
        clippable: true,
        color: Color.Blue,
        onClick: () => { color.value = !color.value },
    }, (canvas: Canvas, rect: RoundedRectangle) => {
        paint.color = Color.Beige.value
        canvas.drawRRect(rect, paint)
        paint.color = color.value ? Color.Red.value : Color.Navy.value
        const dx = dragX.offset
        const dy = dragY.offset
        for (let i = Math.floor(dx / 100), x = rect.left - dx + i * 100; x < rect.right; i++, x += 100) {
            for (let j = Math.floor(dy / 100), y = rect.top - dy + j * 100; y < rect.bottom; j++, y += 100) {
                canvas.drawRect(Double.toFloat(x + 100), Double.toFloat(y), Double.toFloat(x + 101), Double.toFloat(y + 101), paint)
                canvas.drawRect(Double.toFloat(x), Double.toFloat(y + 100), Double.toFloat(x + 101), Double.toFloat(y + 101), paint)
                canvas.drawString(i + ":" + j, Double.toFloat(x + 10), Double.toFloat(y + 10 + font.size), font, paint)
            }
        }
    }) {
        UseDragSupport2D(dragX, dragY)
        UseWheelSupport2D(dragX, dragY)
        remember(() => {
            dragY.onAnimationStart = (state: DragAnimationState, delta: float) => { console.log("Start " + DragAnimationState[state] + " with delta=" + delta) }
            dragY.onAnimationEnd = (state: DragAnimationState, offset: float) => { console.log("End " + DragAnimationState[state] + " at offset=" + offset) }
        })
    }
    }
}
