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

import { FontStyleBase, FontWeight, FontWidth, FontSlant, Rect, Point } from "./generated"

export class FontStyle extends FontStyleBase {
    static NORMAL: FontStyle = FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT)
    static ITALIC: FontStyle = FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.ITALIC)
    static BOLD: FontStyle = FontStyle.make(FontWeight.BOLD, FontWidth.NORMAL, FontSlant.UPRIGHT)
    static BOLD_ITALIC: FontStyle = FontStyle.make(FontWeight.BOLD, FontWidth.NORMAL, FontSlant.ITALIC)

    static make(weight: int, width: int = FontWidth.NORMAL, slant: FontSlant = FontSlant.UPRIGHT): FontStyle {
        return new FontStyle(FontStyleBase.create(weight, width, slant).toBuffer(), 0)
    }

    protected constructor(buf: ValueArray<int>, off: int) {
        super(buf, off)
    }

    withWeight(weight: int): FontStyle {
        return FontStyle.make(weight, this.width, this.slant)
    }

    withWidth(width: int): FontStyle {
        return FontStyle.make(this.weight, width, this.slant)
    }

    withSlant(slant: FontSlant): FontStyle {
        return FontStyle.make(this.weight, this.width, slant)
    }
}

export function offsetXY(this: Rect, dx: float, dy: float): Rect {
    return Rect.create(
        this.left + dx,
        this.top + dy,
        this.right + dx,
        this.bottom + dy
    )
}

export function offsetPoint(this: Rect, point: Point): Rect {
    return this.offsetXY(point.x, point.y)
}

export function inflate(this: Rect, spread: float): Rect {
    return Rect.create(
        this.left - spread,
        this.top - spread,
        Math.max(this.left - spread, this.right + spread).toFloat(),
        Math.max(this.top - spread, this.bottom + spread).toFloat()
    )
}

export function intersects(this: Rect, other: Rect): boolean {
    return !(this.right <= other.left ||
             this.left >= other.right ||
             this.bottom <= other.top ||
             this.top >= other.bottom)
}

export function intersect(this: Rect, other: Rect): Rect {
    if (!this.intersects(other)) {
        return Rect.empty()
    }
    return Rect.create(
        Math.max(this.left, other.left).toFloat(),
        Math.max(this.top, other.top).toFloat(),
        Math.min(this.right, other.right).toFloat(),
        Math.min(this.bottom, other.bottom).toFloat()
    )
}
