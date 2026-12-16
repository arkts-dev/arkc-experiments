/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { Data, Paint, Font, Image, FilterMode, IRect, Rect } from './generated'
import { Canvas } from "./Canvas"
import { OS, Platform } from "./platform"
import { Drawer, Redrawer, CoreRedrawer, DamageInfo } from './redrawer';

class MyDrawer implements Drawer {
    redrawer: Redrawer
    constructor(redrawer: Redrawer) {
        this.redrawer = redrawer
        this.paint = Paint.make()
        this.font = Font.makeDefault()
        this.font.size = 32
        const imageUrl = (Platform.os == OS.Android)
            ? "/data/user/0/com.arkui3.chat/files/cat.jpg"
            : "cat.jpg"
        const data = Data.makeFromFileName(imageUrl)
        this.image = Image.makeFromEncodedData(data!)
    }
    redraw() {
        this.redrawer.needRedraw()
    }
    onResize(width: int, height: int): void {
        console.log(`MyDrawer.onResize ${width} ${height}`)
        this.width = width
        this.height = height
        this.redraw()
    }
    onText(text: string): void {
        this.text = text
        this.redraw()
    }
    onKey(key: int, modifiers: int, isPressed: int): void {
        console.log(`onKey(${key}, ${modifiers}, ${isPressed}) called!`)
        if (key == 256 && isPressed == 0) this.redrawer.exitApp(0)
    }
    onClick(count: int, xValues: int[], yValues: int[], tap: int, target: int, button: int, modifiers: int): void {
        if (count > 0) {
            this.lastX = xValues[0]
            this.lastY = yValues[0]
        }
        this.redraw()
    }
    onDrop(paths: Array<String>, x: Int, y: Int): void {
    }
    onScroll(x: int, y: int, dX: int, dY: int): void {
        this.redraw()
    }
    onMove(count: int, xValues: int[], yValues: int[]): void {
        if (count > 0) {
            this.lastX = xValues[0]
            this.lastY = yValues[0]
        }
        this.redraw()
    }
    onFrameMove(x: int, y: int): void {
    }
    onDraw(canvas: Canvas): boolean {
        this.paint.color = this.color
        this.color -= 100
        if ((this.color & 0xff000000) != 0xff000000) {
            this.color = (0xffffffff).toInt()
        }
        canvas.drawImageNine(this.image, IRect.create(0, 0, 602, 562), Rect.create(0, 0, this.width.toFloat(), this.height.toFloat()), FilterMode.NEAREST, this.paint);
        canvas.drawCircle((this.width / 2).toFloat(), (this.height / 2).toFloat(), (this.width / 4).toFloat(), this.paint)
        canvas.drawString(`Color is #${(this.color & ~0xff000000).toString(16)}`, (this.width / 3).toFloat(), 30, this.font, this.paint)
        canvas.drawString(`text=${this.text} mouse=(${this.lastX.toString()}, ${this.lastY.toString()})`, (this.width / 7 * 2).toFloat(), (this.height - 30).toFloat(), this.font, this.paint)
        // To redraw with new color.
        this.redraw()
        return true
    }
    onFrameEvent(event: int): void {
        if (event == 2) {
            // Close window
            this.redrawer.exitApp(0)
        }
    }
    frameDamage(): DamageInfo | undefined {
        return undefined
    }
    width: int = 0
    height: int = 0
    private paint: Paint
    private font: Font
    private color: int = (0xffffffff).toInt()
    private image: Image
    lastX: int = 0
    lastY: int = 0
    text: string = ""

}


function main(): void {
    const redrawer = new CoreRedrawer()
    redrawer.setDrawer(new MyDrawer(redrawer))
    redrawer.makeWindow("Graphics Demo!!!", 800, 600)
    redrawer.start()
}
