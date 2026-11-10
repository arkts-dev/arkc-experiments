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

import { parseNumber } from '../utils'

export enum LengthType {
    Pixels,
    Percents,
    Fractions,
}

export class Length {
    static readonly Min: Length = new Length(LengthType.Pixels, 0)
    static readonly Max: Length = new Length(LengthType.Percents, 100)
    static readonly One: Length = new Length(LengthType.Fractions, 1)
    static readonly Two: Length = new Length(LengthType.Fractions, 2)

    static dp(value: number): Length {
        return value == 0 ? Length.Min : new Length(LengthType.Pixels, value)
    }

    static pct(value: number): Length {
        return value == 0 ? Length.Min : value == 100 ? Length.Max : new Length(LengthType.Percents, value)
    }

    static fr(value: number): Length {
        return value == 0 ? Length.Min : value == 1 ? Length.One : value == 2 ? Length.Two : new Length(LengthType.Fractions, value)
    }

    static parse(str: string, allowFractions: boolean = false): Length {
        return str.endsWith("%")
            ? Length.pct(parseNumber(str.substring(0, str.length - 1), "percents"))
            : allowFractions && str.endsWith("fr")
                ? Length.fr(parseNumber(str.substring(0, str.length - 2), "fractions"))
                : Length.dp(parseNumber(str, "pixels"))
    }

    static equivalent(oldL: Length, newL: Length): boolean {
        return oldL.type == newL.type && oldL.value == newL.value
    }

    public readonly type: LengthType
    public readonly value: number

    constructor(type: LengthType, value: number) {
        this.value = value
        this.type = type
        if (!isFinite(value) || (value < 0)) throw new Error("illegal Length.value = " + value)
    }

    equals(corners?: Length): boolean {
        return corners !== undefined
            && this.type == corners.type
            && this.value == corners.value
    }

    toString(): string {
        return "[" + this.value + " " + LengthType[this.type] + "]"
    }
}


export class Lengths {
    gap?: Length

    private _pixels: number = 0
    private _percents: number = 0
    private _fractions: number = 0
    private readonly lengths: Length[]

    constructor(lengths: Length[]) {
        this.lengths = lengths
        for (const length of lengths) {
            switch (length.type) {
                case LengthType.Pixels:
                    this._pixels += length.value
                    break
                case LengthType.Percents:
                    this._percents += length.value
                    break
                case LengthType.Fractions:
                    this._fractions += length.value
                    break
            }
        }
    }

    getAllPixels(available: number): number[] {
        return this.lengths.map((length: Length): number => this.compute(available, length))
    }

    getPixelsFor(index: int, available: number): number {
        return this.compute(available, this.lengths[index])
    }

    getPixelsForGap(available: number): number {
        return this.compute(available, this.gap)
    }

    private compute(available: number, length?: Length): number {
        if (!length) return 0
        switch (length.type) {
            case LengthType.Pixels:
                return length.value
            case LengthType.Percents:
                return this.pixels < available
                    ? (available - this.pixels) * length.value / 100
                    : 0
            case LengthType.Fractions:
                return this.pixels < available && this.percents < 100 && this.fractions > 0
                    ? (available - this.pixels) * (100 - this.percents) * length.value / (100 * this.fractions)
                    : 0
            default:
                return 0
        }
    }

    private gaps(type: LengthType): number {
        const gapType = this.gap?.type
        return gapType === type && this.count > 1 ? (this.count - 1) * this.gap!.value : 0
    }

    get count(): number {
        return this.lengths.length
    }

    get pixels(): number {
        return this._pixels + this.gaps(LengthType.Pixels)
    }

    get percents(): number {
        return this._percents + this.gaps(LengthType.Percents)
    }

    get fractions(): number {
        return this._fractions + this.gaps(LengthType.Fractions)
    }

    toString(): string {
        return this.lengths.toString()
    }

    static create(...lengths: Length[]): Lengths {
        return new Lengths(lengths)
    }

    static createEqual(count: number): Lengths {
        if (!Number.isInteger(count) || (count < 1)) throw new Error("illegal count = " + count)
        const arr: Length[] = []
        for (let i = 0; i < count; i++) {
            arr.push(Length.One)
        }
        return new Lengths(arr)
    }

    static parse(template: string): Lengths {
        return new Lengths(template.split(" ").map((str: string): Length => Length.parse(str, true)))
    }
}
