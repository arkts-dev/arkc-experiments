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

import {
    Drawer, Redrawer, Paint, Canvas, DamageInfo
} from "arktsx.graphics"
import {
    Color
} from "../graphics/color"

export class UIDrawer implements Drawer {
    redrawer: Redrawer
    constructor(redrawer: Redrawer) {
        this.redrawer = redrawer
        this.paint = Paint.make()
    }
    redraw(): void {
        this.redrawer.needRedraw()
    }
    onResize(width: int, height: int): void {
        console.log(`resize ${width} ${height}`)
        this.width = width
        this.height = height
        this.redraw()
    }
    onText(text: string): void {
        this.redraw()
    }
    onKey(key: int, modifiers: int, isPressed: int): void {
        if (key == 256 && isPressed == 0) this.redrawer.exitApp(0)
    }
    onClick(count: int, xValues: int[], yValues: int[], tap: int, target: int, button: int, modifiers: int): void {
        this.redraw()
    }
    onScroll(x: int, y: int, deltaX: int, deltaY: int): void {
        this.redraw()
    }
    onMove(count: int, xValues: int[], yValues: int[]): void {
        this.redraw()
    }
    onFrameMove(x: int, y: int): void {
    }
    onDrop(paths: string[], x: int, y: int): void {
    }
    onDraw(canvas: Canvas): boolean {
        this.paint.color = Color.Lime.value
        canvas.drawCircle((this.width / 2).toFloat(), (this.height / 2).toFloat(), (this.width / 4).toFloat(), this.paint)
        return true
    }
    frameDamage(): DamageInfo | undefined {
        return undefined
    }
    onFrameEvent(event: int): void {
        if (event == 2) {
            // Close window
            this.redrawer.exitApp(0)
        }
    }
    width: int = 0
    height: int = 0
    private paint: Paint
}
