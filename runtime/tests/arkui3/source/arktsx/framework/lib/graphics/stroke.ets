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
import { Color } from "./color"
import { Gradient } from "./gradient"

export enum StrokePosition {
    Default,
    Outside,
    Inside
}

export enum StrokeStyle {
    Solid,
    Dashed,
    Dotted
}

export class StrokeOptions {
    public start: number = 0
    public top: number = 0
    public end: number = 0
    public bottom: number = 0
    public color: Color = Color.Transparent
    public gradient?: Gradient
    public position: StrokePosition = StrokePosition.Inside
    public style: StrokeStyle = StrokeStyle.Solid
    public shift: number = 0
    public dash: number = 10
    public gap: number = 10


    equals(stroke: StrokeOptions): boolean {
        return (
            stroke.start === this.start &&
            stroke.top === this.top &&
            stroke.end === this.end &&
            stroke.bottom === this.bottom &&
            stroke.color.value === this.color.value &&
            stroke.gradient === this.gradient &&
            stroke.position === this.position &&
            stroke.dash === this.dash &&
            stroke.gap === this.gap
        )
    }
}

export class Stroke {
    static readonly Zero: Stroke = new Stroke(0, Color.Transparent)
    private options = new StrokeOptions()

    constructor(
        width: number = 2,
        color: Color = Color.White,
        position: StrokePosition = StrokePosition.Inside,
        style: StrokeStyle = StrokeStyle.Solid,
        shift: number = 0,
        dash: number = 10,
        gap: number = 10,
        gradient?: Gradient,
    ) {
        let options = this.options
        options.start = options.top = options.end = options.bottom = width
        options.color = color
        options.position = position
        options.style = style
        options.shift = shift
        options.gradient = gradient
        options.dash = dash
        options.gap = gap
    }

    position(position: StrokePosition): this {
        this.options.position = position
        return this
    }

    color(color: Color): this {
        this.options.color = color
        return this
    }

    gradient(gradient?: Gradient): this {
        this.options.gradient = gradient
        return this
    }

    style(style: StrokeStyle): this {
        this.options.style = style
        return this
    }

    equals(stroke: Stroke): boolean {
        return stroke.options.equals(this.options)
    }

    /** @internal */ build(): StrokeOptions {
        return this.options
    }

    /* @internal */ setWidth(start: number, top: number, end: number, bottom: number): void {
        let options = this.options
        options.start = start
        options.top = top
        options.end = end
        options.bottom = bottom
    }

    static equivalent(oldS: Stroke, newS: Stroke): boolean {
        return oldS.options.equals(newS.options)
    }
}

export function stroke(
    width: number = 2,
    color: Color = Color.White,
    position: StrokePosition = StrokePosition.Inside,
    style: StrokeStyle = StrokeStyle.Solid,
    shift: number = 0,
    dash: number = 5,
    gap: number = 5,
): Stroke {
    return new Stroke(width, color, position, style, shift, dash, gap)
}

/**
 * Convenience alias for stroke() — creates a border from a color and width.
 * Agents/users naturally expect a "border" function; this redirects to stroke().
 */
export function border(
    color: Color = Color.White,
    width: number = 1,
): Stroke {
    return new Stroke(width, color)
}

/**
 * Shorthand: creates a stroke from just a color (1px default width).
 * Usage: strokeFromColor(Color.Red) instead of stroke(1, Color.Red)
 */
export function strokeFromColor(color: Color): Stroke {
    return new Stroke(1, color)
}
