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

export enum ValueType {
    Pct,
    Dp,
    Px
}

/**
 * This class defines the radius of an element's corners.
 */
export class RoundedCorners {
    static readonly Zero: RoundedCorners = new RoundedCorners(ValueType.Dp, 0, 0, 0, 0)
    static readonly Circle: RoundedCorners = new RoundedCorners(ValueType.Pct, 50, 50, 50, 50)

    /**
     * @returns immutable object that defines the radius of a component's corners in device-independent pixels
     */
    static dp(startTop: number, endTop: number = startTop, endBottom: number = endTop, startBottom: number = endBottom): RoundedCorners {
        if (startTop == 0 && endTop == 0 && endBottom == 0 && startBottom == 0) return RoundedCorners.Zero
        return new RoundedCorners(ValueType.Dp, startTop, endTop, endBottom, startBottom)
    }

    /**
     * @returns immutable object that defines the radius of a component's corners in percents of its size
     */
    static pct(startTop: number, endTop: number = startTop, endBottom: number = endTop, startBottom: number = endBottom): RoundedCorners {
        if (startTop == 0 && endTop == 0 && endBottom == 0 && startBottom == 0) return RoundedCorners.Zero
        if (startTop == 50 && endTop == 50 && endBottom == 50 && startBottom == 50) return RoundedCorners.Circle
        // if (startTop > 50) throw new Error("RoundedCorners.startTop = " + startTop + ", but must be <= 50%")
        // if (endTop > 50) throw new Error("RoundedCorners.endTop = " + endTop + ", but must be <= 50%")
        // if (endBottom > 50) throw new Error("RoundedCorners.endBottom = " + endBottom + ", but must be <= 50%")
        // if (startBottom > 50) throw new Error("RoundedCorners.startBottom = " + startBottom + ", but must be <= 50%")
        return new RoundedCorners(ValueType.Pct, startTop, endTop, endBottom, startBottom)
    }

    static equivalent(oldRC: RoundedCorners, newRC: RoundedCorners): boolean {
        return oldRC.type == newRC.type
            && oldRC.startTop == newRC.startTop
            && oldRC.endTop == newRC.endTop
            && oldRC.endBottom == newRC.endBottom
            && oldRC.startBottom == newRC.startBottom
    }

    readonly type: ValueType
    readonly startTop: number
    readonly endTop: number
    readonly endBottom: number
    readonly startBottom: number

    private constructor(
        type: ValueType,
        startTop: number,
        endTop: number,
        endBottom: number,
        startBottom: number
    ) {
        this.startBottom = startBottom
        this.endBottom = endBottom
        this.endTop = endTop
        this.startTop = startTop
        this.type = type
        // if (!isFinite(startTop) || (startTop < 0)) throw new Error("illegal RoundedCorners.startTop = " + startTop)
        // if (!isFinite(endTop) || (endTop < 0)) throw new Error("illegal RoundedCorners.endTop = " + endTop)
        // if (!isFinite(endBottom) || (endBottom < 0)) throw new Error("illegal RoundedCorners.endBottom = " + endBottom)
        // if (!isFinite(startBottom) || (startBottom < 0)) throw new Error("illegal RoundedCorners.startBottom = " + startBottom)
    }

    equals(corners?: RoundedCorners): boolean {
        return corners !== undefined
            && this.type == corners.type
            && this.startTop == corners.startTop
            && this.endTop == corners.endTop
            && this.endBottom == corners.endBottom
            && this.startBottom == corners.startBottom
    }

    toString(): string {
        return `[${this.startTop}, ${this.endTop}, ${this.endBottom}, ${this.startBottom} ${ValueType[this.type]}]`
    }
}

/**
 * @returns immutable object that defines the radius of a component's corners in device-independent pixels
 */
export function roundedCorners(
    startTop: number,
    endTop?: number,
    endBottom?: number,
    startBottom?: number
): RoundedCorners {
    return RoundedCorners.dp(startTop, endTop, endBottom, startBottom)
}

/**
 * @returns immutable object that defines the radius of a component's corners in percents of its size
 */
export function roundedCornersPct(
    startTop: number,
    endTop?: number,
    endBottom?: number,
    startBottom?: number
): RoundedCorners {
    return RoundedCorners.pct(startTop, endTop, endBottom, startBottom)
}
