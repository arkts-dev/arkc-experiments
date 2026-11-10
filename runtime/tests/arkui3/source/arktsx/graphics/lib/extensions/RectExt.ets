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

import { Rect } from "../generated/Rect"

export namespace RectExt {
    export function makeWH(w: float, h: float): Rect {
        if (w < 0) throw new Error(`Rect::makeWH expected w >= 0, got: ${w}`)
        if (h < 0) throw new Error(`Rect::makeWH expected h >= 0, got: ${h}`)
        return new Rect(0.0f, 0.0f, w, h)
    }

    export function makeXYWH(l: float, t: float, w: float, h: float): Rect {
        if (w < 0) throw new Error(`Rect::makeXYWH expected w >= 0, got: ${w}`)
        if (h < 0) throw new Error(`Rect::makeXYWH expected h >= 0, got: ${h}`)
        return new Rect(l, t, l + w, t + h)
    }

    export function equals(first: Rect, second: Rect): boolean {
        return (first.left === second.left) && (first.top === second.top) && (first.right === second.right) && (first.bottom === second.bottom)
    }

    export function width(rect: Rect): float {
        return rect.right - rect.left
    }

    export function height(rect: Rect): float {
        return rect.bottom - rect.top
    }

    export function isEmpty(rect: Rect): boolean {
        return rect.right == rect.left || rect.top == rect.bottom
    }
}