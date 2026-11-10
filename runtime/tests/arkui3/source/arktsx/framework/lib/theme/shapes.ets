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

import { RoundedCorners } from "../graphics/corners"

export enum ShapeType {
    Rectangular,
    RoundedCorners,
    Circular,
    Free
}

export interface Shape {
    type: ShapeType
    value(): int
}

export enum BasicShapes {
    VeryLarge = 'veryLarge',
    Large = 'large',
    Medium = 'medium',
    Small = 'small',
    VerySmall = 'verySmall',
    Rectangle = 'rectangle',
    Circular = 'circular'
}

/*
A collection of named [Shape] presets for theming corner radii.

Used by [ThemeDescription] to define how rounded different component
categories should be. Shapes can be accessed by name (e.g. "small",
"medium", "circular") via [get].

See also: [ThemeDescription], [Shape], [Theme]
*/
export class Shapes {
    private shapesArray: Map<string, Shape>

    get(shapeName: string): Shape | undefined {
        return this.shapesArray.get(shapeName)
    }

    add(shapeName: string, value: Shape): void {
        this.shapesArray.set(shapeName, value)
    }

    constructor(
        veryLarge: Shape = RoundedCornerShape(24),
        large: Shape = RoundedCornerShape(14),
        medium: Shape = RoundedCornerShape(10),
        small: Shape = RoundedCornerShape(8),
        verySmall: Shape = RoundedCornerShape(6),
        rectangle: Shape = RectangularShape(),
        circular: Shape = CircularShape(),
    ) {
        this.shapesArray = new Map<string, Shape>([
            [BasicShapes.VeryLarge, veryLarge],
            [BasicShapes.Large, large],
            [BasicShapes.Medium, medium],
            [BasicShapes.Small, small],
            [BasicShapes.VerySmall, verySmall],
            [BasicShapes.Rectangle, rectangle],
            [BasicShapes.Circular, circular]
        ])
    }

    private defaultShape = RectangularShape()

    get veryLarge(): Shape {
        return this.get(BasicShapes.VeryLarge) ?? this.defaultShape
    }

    get large(): Shape {
        return this.get(BasicShapes.Large) ?? this.defaultShape
    }

    get medium(): Shape {
        return this.get(BasicShapes.Medium) ?? this.defaultShape
    }

    get small(): Shape {
        return this.get(BasicShapes.Small) ?? this.defaultShape
    }

    get verySmall(): Shape {
        return this.get(BasicShapes.VerySmall) ?? this.defaultShape
    }

    get rectangle(): Shape {
        return this.get(BasicShapes.Rectangle) ?? this.defaultShape
    }

    get circular(): Shape {
        return this.get(BasicShapes.Circular) ?? this.defaultShape
    }
    //
    set veryLarge(value: Shape) {
        this.add(BasicShapes.VeryLarge, value)
    }
    set large(value: Shape) {
        this.add(BasicShapes.Large, value)
    }
    set medium(value: Shape) {
        this.add(BasicShapes.Medium, value)
    }
    set small(value: Shape) {
        this.add(BasicShapes.Small, value)
    }
    set verySmall(value: Shape) {
        this.add(BasicShapes.VerySmall, value)
    }
    set rectangle(value: Shape) {
        this.add(BasicShapes.Rectangle, value)
    }
    set circular(value: Shape) {
        this.add(BasicShapes.Circular, value)
    }

    /**
     * Make {@link Shapes} instance from map
     * @param values - map with shape name as key and {@link Shape} as value.
     * @returns
     */
    static makeFromMap(values: Map<string, Shape>): Shapes {
        const dst = new Shapes()
        dst.shapesArray = values
        return dst
    }

    static toBorder(shape: Shape): RoundedCorners {
        switch (shape.type) {
            case ShapeType.Circular:
                return RoundedCorners.Circle
            case ShapeType.RoundedCorners:
                return RoundedCorners.dp(shape.value())
            default:
                return RoundedCorners.Zero
        }
    }

    static parse(s: string): Shape {
        if (s.endsWith('px')) {
            const value = parseInt(s.replace('px', '')).toInt()
            const isCircle = value == 999
            return isCircle ? CircularShape() : RoundedCornerShape(value)
        }
        throw new Error("invalid corners string: " + s)
    }
}

export class Rounded implements Shape {
    type: ShapeType = ShapeType.RoundedCorners
    constructor(value: int) {
        this._value = value
    }

    private _value: int
    value(): int {
        return this._value
    }
}

export class Rectangular implements Shape {
    type: ShapeType = ShapeType.Rectangular
    value(): int {
        return 0
    }
}

export class Circular implements Shape {
    type: ShapeType = ShapeType.Circular
    value(): int {
        return 0
    }
}

export function RoundedCornerShape(value: int): Shape {
    return new Rounded(value)
}

export function CircularShape(): Shape {
    return new Circular()
}

export function RectangularShape(): Shape {
    return new Rectangular()
}
