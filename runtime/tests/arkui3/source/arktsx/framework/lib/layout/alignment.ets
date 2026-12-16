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

const ALIGN_SID_FL = 1 << 0
const ALIGN_DIR_FL = 1 << 1
const ALIGN_REL_FL = 1 << 2

/*
Horizontal alignment within a container.

[Start]: align to the leading edge (left in LTR, right in RTL).
[End]: align to the trailing edge (right in LTR, left in RTL).
[Left] / [Right]: absolute left/right, ignore text direction.
[Center]: center horizontally.

Used by [FlowStyle.contentHorizontalAlignment] in [Row], [Column], [Flow].
*/
export enum HorizontalAlignment {
    /** Absolute left edge. */
    Left = 1,
    /** Horizontal center. Default. */
    Center = 2,
    /** Absolute right edge. */
    Right = 3,
    /** Leading edge — respects text direction (LTR = left, RTL = right). */
    Start = 5,
    /** Trailing edge — opposite of [Start]. */
    End = 7,
}

/*
Vertical alignment within a container.

[Top]: align to the top edge.
[Center]: center vertically.
[Bottom]: align to the bottom edge.

Used by [FlowStyle.contentVerticalAlignment] in [Row], [Column], [Flow].
*/
export enum VerticalAlignment {
    /** Top edge. */
    Top = 1,
    /** Vertical center. */
    Center = 2,
    /** Bottom edge. */
    Bottom = 3,
}

/*
Combined horizontal + vertical alignment.

Use with [FlowStyle.contentAlignment] to position content in both axes
at once. For individual axis control use [HorizontalAlignment] and
[VerticalAlignment] instead.

Values are organized as `HorizontalVertical` pairs:
- `LeftTop`, `LeftCenter`, `LeftBottom`
- `CenterTop`, `Center`, `CenterBottom`
- `RightTop`, `RightCenter`, `RightBottom`
- `StartTop`, `StartCenter`, `StartBottom` (direction-aware)
- `EndTop`, `EndCenter`, `EndBottom` (direction-aware)

CSS-style aliases (e.g. `TopLeft`, `BottomRight`) are also available.
*/
export enum Alignment {
    LeftTop,
    LeftCenter,
    LeftBottom,

    CenterTop,
    Center,
    CenterBottom,

    RightTop,
    RightCenter,
    RightBottom,

    StartTop,
    StartCenter,
    StartBottom,

    EndTop,
    EndCenter,
    EndBottom,

    // CSS-style aliases (HorizontalVertical naming, common in web frameworks)
    TopLeft = LeftTop,
    TopCenter = CenterTop,
    TopRight = RightTop,
    CenterLeft = LeftCenter,
    CenterRight = RightCenter,
    BottomLeft = LeftBottom,
    BottomCenter = CenterBottom,
    BottomRight = RightBottom,
}

export function horizontalAlignment(alignment: Alignment): HorizontalAlignment {
    // Alignment is row-major 0..14 (LeftTop..EndBottom): horizontal group = floor(a/3).
    // Decompose by value rather than switch(Alignment): ArkTS does not reliably match
    // case labels for aliased enum members (e.g. TopRight == RightTop == 6).
    const a: int = alignment
    const group: int = a / 3 // 0=Left, 1=Center, 2=Right, 3=Start, 4=End
    if (group === 0) return HorizontalAlignment.Left
    if (group === 1) return HorizontalAlignment.Center
    if (group === 2) return HorizontalAlignment.Right
    if (group === 3) return HorizontalAlignment.Start
    return HorizontalAlignment.End
}

export function absoluteHorizontalAlignment(horizontalAlignment: HorizontalAlignment, rtl: boolean): HorizontalAlignment {
    // @SuppressWarnings("non-exhaustive-switch")
    switch (horizontalAlignment) {
        case HorizontalAlignment.Start: return rtl ? HorizontalAlignment.Right : HorizontalAlignment.Left
        case HorizontalAlignment.End: return rtl ? HorizontalAlignment.Left : HorizontalAlignment.Right
    }
    return horizontalAlignment
}

export function verticalAlignment(alignment: Alignment): VerticalAlignment {
    // Alignment is row-major 0..14: vertical group = a % 3 (0=Top, 1=Center, 2=Bottom).
    // Decompose by value rather than switch(Alignment) — see horizontalAlignment().
    const a: int = alignment
    const group: int = a % 3
    if (group === 0) return VerticalAlignment.Top
    if (group === 2) return VerticalAlignment.Bottom
    return VerticalAlignment.Center
}

export function absoluteAlignment(alignment: Alignment, rtl: boolean): Alignment {
    // Resolve Start/End to absolute Left/Right for the given direction. Decompose by value
    // (hgroup = floor(a/3), vgroup = a%3) rather than switch(Alignment) — see horizontalAlignment().
    const a: int = alignment
    const vgroup: int = a % 3 // 0=Top, 1=Center, 2=Bottom
    const hgroup: int = a / 3 // 0=Left, 1=Center, 2=Right, 3=Start, 4=End
    if (hgroup === 3) { // Start -> Right (rtl) or Left
        if (vgroup === 0) return rtl ? Alignment.RightTop : Alignment.LeftTop
        if (vgroup === 1) return rtl ? Alignment.RightCenter : Alignment.LeftCenter
        return rtl ? Alignment.RightBottom : Alignment.LeftBottom
    }
    if (hgroup === 4) { // End -> Left (rtl) or Right
        if (vgroup === 0) return rtl ? Alignment.LeftTop : Alignment.RightTop
        if (vgroup === 1) return rtl ? Alignment.LeftCenter : Alignment.RightCenter
        return rtl ? Alignment.LeftBottom : Alignment.RightBottom
    }
    return alignment
}

export function makeAlignment(horizontal: HorizontalAlignment, vertical: VerticalAlignment): Alignment {
    // @SuppressWarnings("non-exhaustive-switch")
    switch (horizontal) {
        case HorizontalAlignment.Left:
            switch (vertical) {
                case VerticalAlignment.Top: return Alignment.LeftTop
                case VerticalAlignment.Center: return Alignment.LeftCenter
                case VerticalAlignment.Bottom: return Alignment.LeftBottom
            }
        case HorizontalAlignment.Right:
            switch (vertical) {
                case VerticalAlignment.Top: return Alignment.RightTop
                case VerticalAlignment.Center: return Alignment.RightCenter
                case VerticalAlignment.Bottom: return Alignment.RightBottom
            }
        case HorizontalAlignment.Start:
            switch (vertical) {
                case VerticalAlignment.Top: return Alignment.StartTop
                case VerticalAlignment.Center: return Alignment.StartCenter
                case VerticalAlignment.Bottom: return Alignment.StartBottom
            }
        case HorizontalAlignment.End:
            switch (vertical) {
                case VerticalAlignment.Top: return Alignment.EndTop
                case VerticalAlignment.Center: return Alignment.EndCenter
                case VerticalAlignment.Bottom: return Alignment.EndBottom
            }
    }
    //case HorizontalAlignment.Center:
    return vertical === VerticalAlignment.Top
        ? Alignment.CenterTop
        : vertical === VerticalAlignment.Bottom
            ? Alignment.CenterBottom
            : Alignment.Center
}
/*
export function setHorizontalAlignment(alignment: Alignment, horizontal: HorizontalAlignment): Alignment {
    return Alignment.fromValue((horizontal << HALIGN_OFFSET) | verticalAlignment(alignment))
}

export function setVerticalAlignment(alignment: Alignment, vertical: VerticalAlignment): Alignment {
    return Alignment.fromValue((horizontalAlignment(alignment) << HALIGN_OFFSET) | vertical)
}

export function invertHorizontalAlignment(alignment: Alignment): Alignment {
    return Alignment.fromValue(alignment ^ ((alignment & (ALIGN_SID_FL << HALIGN_OFFSET)) ? (ALIGN_DIR_FL << HALIGN_OFFSET) : 0))
}

export function invertVerticalAlignment(alignment: Alignment): Alignment {
    return Alignment.fromValue(alignment ^ (alignment & ALIGN_SID_FL ? ALIGN_DIR_FL : 0))
}

export function invertAlignment(alignment: Alignment): Alignment {
    return Alignment.fromValue(alignment ^ (alignment & ALIGN_SID_FL ? ALIGN_DIR_FL : 0) ^ ((alignment & (ALIGN_SID_FL << HALIGN_OFFSET)) ? (ALIGN_DIR_FL << HALIGN_OFFSET) : 0))
}
*/