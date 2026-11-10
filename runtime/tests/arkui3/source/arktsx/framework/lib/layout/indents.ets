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

/**
 * This class defines the indents from an element's edges.
 */
export class Indents {
    static readonly Zero: Indents = new Indents(0, 0, 0, 0)

    static equivalent(oldI: Indents, newI: Indents): boolean {
        return oldI.start == newI.start && oldI.top == newI.top && oldI.end == newI.end && oldI.bottom == newI.bottom
    }

    /**
     * @returns immutable object that defines the indents from an element's edges in device-independent pixels
     */
    static dp(start: number, top: number, end: number, bottom: number): Indents {
        if (start == 0 && top == 0 && end == 0 && bottom == 0) return new Indents(0, 0, 0, 0)
        return new Indents(start, top, end, bottom)
    }

    readonly start: number
    readonly top: number
    readonly end: number
    readonly bottom: number

    private constructor(
        start: number,
        top: number,
        end: number,
        bottom: number
    ) {
        this.bottom = bottom
        this.end = end
        this.top = top
        this.start = start
        if (!isFinite(start)) throw new Error("illegal Indents.start = " + start)
        if (!isFinite(top)) throw new Error("illegal Indents.top = " + top)
        if (!isFinite(end)) throw new Error("illegal Indents.end = " + end)
        if (!isFinite(bottom)) throw new Error("illegal Indents.bottom = " + bottom)
    }

    get amountByX(): number {
        return this.start + this.end
    }

    get amountByY(): number {
        return this.top + this.bottom
    }

    equals(indents?: Indents): boolean {
        return indents !== undefined
            && this.start == indents.start
            && this.top == indents.top
            && this.end == indents.end
            && this.bottom == indents.bottom
    }

    toString(): string {
        return `[${this.start}, ${this.top}, ${this.end}, ${this.bottom}]`
    }

    static parse(s: string): Indents {
        const values = s.replace('px', '').split(' ')
        switch (values.length) {
            case 1: return indents(parseInt(values[0]).toInt())
            case 2: return indents(parseInt(values[0]).toInt(), parseInt(values[1]).toInt())
            case 3:
            case 4:
                return indents(
                    parseInt(values[0]).toInt(),
                    parseInt(values[1]).toInt(),
                    parseInt(values[2]).toInt(),
                    values.length == 4 ? parseInt(values[3]).toInt() : 0
            )
        }
        throw new Error("invalid indents string: " + s)
    }
}

/**
 * @returns immutable object that defines the indents from an element's edges in device-independent pixels
 */
export function indents(
    start: number,
    top: number,
    end: number,
    bottom: number
): Indents {
    return Indents.dp(start, top, end, bottom)
}

export function indents(indent: number): Indents {
    return Indents.dp(indent, indent, indent, indent)
}

export function indents(horizontal: number, vertical: number): Indents {
    // TODO Clarify should it be horizontal/vertical or defined by text direction?
    return Indents.dp(horizontal, vertical, horizontal, vertical)
}
