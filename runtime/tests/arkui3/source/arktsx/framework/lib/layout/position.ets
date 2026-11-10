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

import { AnimationRange } from "arkui.incremental.runtime"
import { lerp } from '../utils'

/**
 * This class represents a position in (x,y) coordinate space.
 */
export class Position {
    readonly x: float
    readonly y: float

    constructor(x: float, y: float) {
        this.y = y
        this.x = x
    }

    /**
     * Returns new position translated by `dx` along the X axis and `dy` along the Y axis.
     * @param dx - the distance to move this point along the X axis
     * @param dy - the distance to move this point along the Y axis
     */
    translate(dx: float, dy: float): Position {
        return new Position(this.x + dx, this.y + dy)
    }

    copy(): Position {
        return position(this.x, this.y)
    }

    equals(position: Position): boolean {
        return this.x == position.x && this.y == position.y
    }

    toString(): string {
        return `[${this.x}, ${this.y}]`
    }

    static readonly Zero: Position = new Position(0, 0)

    static equivalent(oldP: Position, newP: Position): boolean {
        return oldP.x == newP.x && oldP.y == newP.y
    }
}

export function position(x: float, y: float): Position {
    return x == 0 && y == 0 ? Position.Zero : new Position(x, y)
}

/**
 * @param from a first base position that corresponds to the `0` state
 * @param to a second base position that corresponds to the `1` state
 * @returns a function to generate interpolated positions
 */
export function PositionAnimationRange(from: Position, to: Position): AnimationRange<Position> {
    return weight => new Position(lerp(weight, from.x, to.x).toFloat(), lerp(weight, from.y, to.y).toFloat())
}


/** @internal */
export class MutablePosition {
    private cached?: Position
    private x: float
    private y: float

    constructor(x: float, y: float) {
        this.y = y
        this.x = x
    }

    public getPosition(): Position {
        let cached = this.cached
        if (cached) return cached
        cached = position(this.x, this.y)
        this.cached = cached
        return cached
    }

    public getX(): float {
        return this.x
    }

    public setX(x: float): void {
        if (this.x === x) return
        this.cached = undefined
        this.x = x
    }

    public getY(): float {
        return this.y
    }

    public setY(y: float): void {
        if (this.y === y) return
        this.cached = undefined
        this.y = y
    }
}
