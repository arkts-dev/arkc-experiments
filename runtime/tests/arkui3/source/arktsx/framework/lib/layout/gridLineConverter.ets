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

import { Pair } from "arktsx.graphics"
import { Orientation } from "./policy"
import { IntegerRange } from "./IntegerRange"

export interface GridLineConverter {
    toLineIndex(itemIndex: long): long
    toItemIndex(lineIndex: long): long
    toPhaseIndex(itemIndex: long): long
    alignIndex(itemIndex: long, bound: GridLineBound): long
    alignRange(range: IntegerRange, bound: GridLineBound): void
}

export const IDENTITY_GRID_LINE_CONVERTER: GridLineConverter = {
    toLineIndex(itemIndex: long): long {
        return itemIndex
    },

    toItemIndex(lineIndex: long): long {
        return lineIndex
    },

    alignIndex(itemIndex: long, bound: GridLineBound): long {
        return itemIndex
    },

    toPhaseIndex(itemIndex: long): long {
        return 0
    },

    alignRange(range: IntegerRange, bound: GridLineBound): void {
    }
}

export class GridLineConverterImpl implements GridLineConverter {
    public readonly columns: long
    public readonly rows: long
    public readonly orientation: Orientation
    private readonly _lineSize: long

    constructor(
        columns: long = 1,
        rows: long = 1,
        orientation: Orientation = Orientation.Vertical
    ) {
        this.orientation = orientation
        this.rows = rows
        this.columns = columns
        this._lineSize = this.orientation == Orientation.Vertical ? this.columns : this.rows
    }

    protected get lineSize(): long {
        return this._lineSize
    }

    toLineIndex(itemIndex: long): long {
        if (this.noop(itemIndex)) return itemIndex
        return Math.floor(itemIndex / this.lineSize).toLong()
    }

    toItemIndex(lineIndex: long): long {
        if (this.noop(lineIndex)) return lineIndex
        return this.alignIndex(lineIndex * this.lineSize, GridLineBound.End)
    }

    private phaseIndexCache: Pair<long, long> = Pair.create<long, long>((-1).toLong(), (-1).toLong())

    toPhaseIndex(itemIndex: long): long {
        if (this.phaseIndexCache.first != itemIndex) {
            const phaseIndex = this.orientation == Orientation.Vertical ?
                this.toLineIndex(itemIndex) % this.rows :
                this.toLineIndex(itemIndex) % this.columns
            this.phaseIndexCache.first = itemIndex
            this.phaseIndexCache.second = phaseIndex
        }
        return this.phaseIndexCache.second
    }

    alignIndex(itemIndex: long, bound: GridLineBound): long {
        if (this.noop(itemIndex)) return itemIndex
        return bound == GridLineBound.Start ?
            itemIndex - (itemIndex % this.lineSize) :
            itemIndex - (itemIndex % this.lineSize) + this.lineSize - 1
    }

    alignRange(range: IntegerRange, bound: GridLineBound): void {
        if (bound == GridLineBound.Start)
            range.first = this.alignIndex(range.first, bound)
        else
            range.last = this.alignIndex(range.last, bound)
    }

    private noop(itemIndex: long): boolean {
        return this.lineSize <= 1 || itemIndex == Number.POSITIVE_INFINITY.toLong() || itemIndex < 0
    }
}

export enum GridLineBound {
    Start,
    End
}
