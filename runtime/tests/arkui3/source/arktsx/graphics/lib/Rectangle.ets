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

import { Rect, RRect, Point } from "./generated"

export class Rectangle extends Rect {
    get width(): float { return this.right - this.left }
    get height(): float { return this.bottom - this.top }
    constructor(left: float, top: float, right: float, bottom: float) {
        super(left, top, right, bottom)
    }
    constructor(rect: Rect) {
        super(rect.left, rect.top, rect.right, rect.bottom)
    }
    static makeWH(width: float, height: float): Rectangle {
        return new Rectangle(0, 0, width, height)
    }
    static makeXYWH(x: float, y: float, width: float, height: float): Rectangle {
        return new Rectangle(x, y, x + width, y + height)
    }
    static makeLTRB(l: float, t: float, r: float, b: float): Rectangle {
        return new Rectangle(l, t, r, b)
    }
    static makeEmpty(): Rectangle {
        return new Rectangle(0, 0, 0, 0)
    }
    equals(other: Rect): boolean {
        return this.left == other.left && this.top == other.top && this.right == other.right && this.bottom == other.bottom
    }
    intersects(other: Rect): boolean {
        return !(this.right <= other.left || other.right <= this.left || this.bottom <= other.top || other.bottom <= this.top)
    }
    intersect(other: Rect): Rectangle {
        if (this.intersects(other)) {
            return new Rectangle(
                Math.max(this.left, other.left).toFloat(),
                Math.max(this.top, other.top).toFloat(),
                Math.min(this.right, other.right).toFloat(),
                Math.min(this.bottom, other.bottom).toFloat()
            )
        } else {
            return Rectangle.makeEmpty()
        }
    }
    intersectInto(other: Rect, out: Rectangle): void {
        if (this.intersects(other)) {
            out.left = Math.max(this.left, other.left).toFloat()
            out.top = Math.max(this.top, other.top).toFloat()
            out.right = Math.min(this.right, other.right).toFloat()
            out.bottom = Math.min(this.bottom, other.bottom).toFloat()
        } else {
            out.left = 0
            out.top = 0
            out.right = 0
            out.bottom = 0
        }
    }
    contains(x: float, y: float): boolean {
        return x >= this.left && x <= this.right && y >= this.top && y <= this.bottom
    }
    scale(scale: float): Rectangle {
        return this.scaleXY(scale, scale)
    }
    scaleXY(sx: float, sy: float): Rectangle {
        return new Rectangle(this.left * sx, this.top * sy, this.right * sx, this.bottom * sy)
    }
    offsetXY(dx: float, dy: float): Rectangle {
        return new Rectangle(this.left + dx, this.top + dy, this.right + dx, this.bottom + dy)
    }
    /**
     * @param left - the indent from the left
     * @param top - the indent from the top
     * @param right - the indent from the right
     * @param bottom - the indent from the bottom
     * @returns Rect without the specified indents
     */
    innerRect(left: float, top: float = left, right: float = left, bottom: float = top): Rectangle {
        if (left == 0 && top == 0 && right == 0 && bottom == 0) return this
        top = this.top + top
        left = this.left + left
        right = this.right - right
        bottom = this.bottom - bottom
        return new Rectangle(left, top, left < right ? right : left, top < bottom ? bottom : top)
    }

    offsetPoint(vec: Point): Rectangle {
        return this.offsetXY(vec.x, vec.y)
    }
}

export class RoundedRectangle extends RRect {
    get width(): float { return this.right - this.left }
    get height(): float { return this.bottom - this.top }
    get radii(): ValueArray<float> {
        const array: ValueArray<float> = new ValueArray<float>(8)
        const buffer = this.toBuffer()
        const offset = 4;
        for (let i = 0; i < array.length; i++) {
            array[i] = buffer[offset + i]
        }
        return array
    }
    constructor(buf: ValueArray<float>, off: int) {
        super(buf, off)
    }
    static makeLTRB(left: float, top: float, right: float, bottom: float, radii: ValueArray<float> = []): RoundedRectangle {
        const array: ValueArray<float> = new ValueArray<float>(12)
        array[0] = left
        array[1] = top
        array[2] = right
        array[3] = bottom
        const offset = 4;
        let length = radii.length
        switch (length) {
            case 1:
                array[offset + 0] += radii[0]
                array[offset + 1] += radii[0]
                array[offset + 2] += radii[0]
                array[offset + 3] += radii[0]
                array[offset + 4] += radii[0]
                array[offset + 5] += radii[0]
                array[offset + 6] += radii[0]
                array[offset + 7] += radii[0]
                break
            case 2:
                array[offset + 0] += radii[0]
                array[offset + 1] += radii[1]
                array[offset + 2] += radii[0]
                array[offset + 3] += radii[1]
                array[offset + 4] += radii[0]
                array[offset + 5] += radii[1]
                array[offset + 6] += radii[0]
                array[offset + 7] += radii[1]
                break
            case 4:
                array[offset + 0] += radii[0]
                array[offset + 1] += radii[0]
                array[offset + 2] += radii[1]
                array[offset + 3] += radii[1]
                array[offset + 4] += radii[2]
                array[offset + 5] += radii[2]
                array[offset + 6] += radii[3]
                array[offset + 7] += radii[3]
                break
            case 8:
                array[offset + 0] += radii[0]
                array[offset + 1] += radii[1]
                array[offset + 2] += radii[2]
                array[offset + 3] += radii[3]
                array[offset + 4] += radii[4]
                array[offset + 5] += radii[5]
                array[offset + 6] += radii[6]
                array[offset + 7] += radii[7]
                break
        }
        return new RoundedRectangle(array, 0)
    }
    static makeWH(width: float, height: float, radii: ValueArray<float> = []): RoundedRectangle {
        return RoundedRectangle.makeLTRB(0, 0, width, height, radii)
    }
    static makeXYWH(x: float, y: float, width: float, height: float, radii: ValueArray<float> = []): RoundedRectangle {
        return RoundedRectangle.makeLTRB(x, y, x + width, y + height, radii)
    }
    static makeEmpty(): RoundedRectangle {
        return RoundedRectangle.makeWH(0, 0)
    }
    equals(other: RRect): boolean {
        if (this.left == other.left && this.top == other.top && this.right == other.right && this.bottom == other.bottom) {
            if (this.radii0 != other.radii0) return false
            if (this.radii1 != other.radii1) return false
            if (this.radii2 != other.radii2) return false
            if (this.radii3 != other.radii3) return false
            if (this.radii4 != other.radii4) return false
            if (this.radii5 != other.radii5) return false
            if (this.radii6 != other.radii6) return false
            if (this.radii7 != other.radii7) return false
            return true
        }
        return false
    }
    intersect(other: Rect): Rectangle {
        if (this.intersects(other)) {
            return new Rectangle(
                Math.max(this.left, other.left).toFloat(),
                Math.max(this.top, other.top).toFloat(),
                Math.min(this.right, other.right).toFloat(),
                Math.min(this.bottom, other.bottom).toFloat()
            )
        } else {
            return Rectangle.makeEmpty()
        }
    }
    intersectInto(other: Rect, out: Rectangle): void {
        if (this.intersects(other)) {
            out.left = Math.max(this.left, other.left).toFloat()
            out.top = Math.max(this.top, other.top).toFloat()
            out.right = Math.min(this.right, other.right).toFloat()
            out.bottom = Math.min(this.bottom, other.bottom).toFloat()
        } else {
            out.left = 0
            out.top = 0
            out.right = 0
            out.bottom = 0
        }
    }
    intersects(other: RRect | Rect): boolean {
        return !(this.right <= other.left || other.right <= this.left || this.bottom <= other.top || other.bottom <= this.top)
    }
    contains(x: float, y: float): boolean {
        return x >= this.left && x <= this.right && y >= this.top && y <= this.bottom
    }
    scale(scale: float): RoundedRectangle {
        return this.scaleXY(scale, scale)
    }
    scaleXY(sx: float, sy: float): RoundedRectangle {
        return RoundedRectangle.makeLTRB(this.left * sx, this.top * sy, this.right * sx, this.bottom * sy, this.radii)
    }
    offsetXY(dx: float, dy: float): RoundedRectangle {
        return RoundedRectangle.makeLTRB(this.left + dx, this.top + dy, this.right + dx, this.bottom + dy, this.radii)
    }
    offsetPoint(vec: Point): RoundedRectangle {
        return this.offsetXY(vec.x, vec.y)
    }
    inflate(spread: float): RoundedRectangle {
        const radii = this.radii
        let newRadii: ValueArray<float> = new ValueArray<float>(radii.length)
        for (let i = 0; i < radii.length; i++) {
            newRadii[i] = Math.max(0.0, radii[i] + spread).toFloat()
        }
        return RoundedRectangle.makeLTRB(
            this.left - spread,
            this.top - spread,
            Math.max(this.left - spread, this.right + spread).toFloat(),
            Math.max(this.top - spread, this.bottom + spread).toFloat(),
            newRadii
        )
    }
    static cloneWithInsets(rect: RoundedRectangle, left: float, top: float, right: float, bottom: float): RoundedRectangle {
        let radii: ValueArray<float> = [0, 0, 0, 0, 0, 0, 0, 0]
        let l: float = rect.left + left
        let r: float = rect.right - right
        let t: float = rect.top + top
        let b: float = rect.bottom - bottom

        let rs = rect.radii
        switch (rs.length) {
            case 1:
                radii[0] += rs[0]
                radii[1] += rs[0]
                radii[2] += rs[0]
                radii[3] += rs[0]
                radii[4] += rs[0]
                radii[5] += rs[0]
                radii[6] += rs[0]
                radii[7] += rs[0]
                break
            case 2:
                radii[0] += rs[0]!
                radii[1] += rs[1]!
                radii[2] += rs[0]!
                radii[3] += rs[1]!
                radii[4] += rs[0]!
                radii[5] += rs[1]!
                radii[6] += rs[0]!
                radii[7] += rs[1]!
                break
            case 4:
                radii[0] += rs[0]!
                radii[1] += rs[0]!
                radii[2] += rs[1]!
                radii[3] += rs[1]!
                radii[4] += rs[2]!
                radii[5] += rs[2]!
                radii[6] += rs[3]!
                radii[7] += rs[3]!
                break
            case 8:
                radii[0] += rs[0]!
                radii[1] += rs[1]!
                radii[2] += rs[2]!
                radii[3] += rs[3]!
                radii[4] += rs[4]!
                radii[5] += rs[5]!
                radii[6] += rs[6]!
                radii[7] += rs[7]!
                break
        }

        radii[0] = radii[0] === 0 ? 0 : Math.max(0, radii[0] - left).toFloat()
        radii[1] = radii[1] === 0 ? 0 : Math.max(0, radii[1] - top).toFloat()
        radii[2] = radii[2] === 0 ? 0 : Math.max(0, radii[2] - right).toFloat()
        radii[3] = radii[3] === 0 ? 0 : Math.max(0, radii[3] - top).toFloat()
        radii[4] = radii[4] === 0 ? 0 : Math.max(0, radii[4] - right).toFloat()
        radii[5] = radii[5] === 0 ? 0 : Math.max(0, radii[5] - bottom).toFloat()
        radii[6] = radii[6] === 0 ? 0 : Math.max(0, radii[6] - left).toFloat()
        radii[7] = radii[7] === 0 ? 0 : Math.max(0, radii[7] - bottom).toFloat()

        return RoundedRectangle.makeLTRB(l, t, r, b, radii)
    }
    toRect(): Rectangle {
        return new Rectangle(this.left, this.top, this.right, this.bottom)
    }
    withRadii(radii: ValueArray<float>): RoundedRectangle {
        const array: ValueArray<float> = new ValueArray<float>(12)
        array[0] = this.left
        array[1] = this.top
        array[2] = this.right
        array[3] = this.bottom
        const offset = 4;
        let length = radii.length
        switch (length) {
            case 1:
                array[offset + 0] += radii[0]
                array[offset + 1] += radii[0]
                array[offset + 2] += radii[0]
                array[offset + 3] += radii[0]
                array[offset + 4] += radii[0]
                array[offset + 5] += radii[0]
                array[offset + 6] += radii[0]
                array[offset + 7] += radii[0]
                break
            case 2:
                array[offset + 0] += radii[0]!
                array[offset + 1] += radii[1]!
                array[offset + 2] += radii[0]!
                array[offset + 3] += radii[1]!
                array[offset + 4] += radii[0]!
                array[offset + 5] += radii[1]!
                array[offset + 6] += radii[0]!
                array[offset + 7] += radii[1]!
                break
            case 4:
                array[offset + 0] += radii[0]!
                array[offset + 1] += radii[0]!
                array[offset + 2] += radii[1]!
                array[offset + 3] += radii[1]!
                array[offset + 4] += radii[2]!
                array[offset + 5] += radii[2]!
                array[offset + 6] += radii[3]!
                array[offset + 7] += radii[3]!
                break
            case 8:
                array[offset + 0] += radii[0]!
                array[offset + 1] += radii[1]!
                array[offset + 2] += radii[2]!
                array[offset + 3] += radii[3]!
                array[offset + 4] += radii[4]!
                array[offset + 5] += radii[5]!
                array[offset + 6] += radii[6]!
                array[offset + 7] += radii[7]!
                break
        }
        return new RoundedRectangle(array, 0)
    }
}
