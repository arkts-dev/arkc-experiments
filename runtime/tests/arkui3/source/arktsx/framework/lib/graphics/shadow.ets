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

import { Color } from "./color"
import { Gradient } from "./gradient"
import { GradientDirection, LinearGradient } from "./gradients"
import { Point } from "arktsx.graphics"

export enum ShadowType {
    Blur,
    Light,
    Inner,
}

/*
Describes a shadow effect. Used in [Style.shadow] and [TextStyle.textShadow].

Shadows can be [Blur], [Light] (physically-based), or [Inner]. Nested
shadows create layered effects.

See also: [Style.shadow], [TextStyle.textShadow], [ShadowType]
*/
export class Shadow {
    /** Shadow type: [Blur], [Light], or [Inner]. */
    type: ShadowType = ShadowType.Light
    /** Shadow color. */
    color: Color = Color.Black
    shadowGradient?: Gradient
    childShadow?: Shadow
    clip: boolean = false

    // Light
    elevation: number = 5
    ambientAlpha: number = 0.04

    // Blur and Inner
    offset: Point = Point.create(0, 5)
    radius: number = 10
    spread: number = 0

    constructor(
        type: ShadowType,
        color: Color,
        clip: boolean,
        elevation: number,
        ambientAlpha: number,
        offset: Point,
        radius: number,
        spread: number
    ) {
        this.type = type
        this.color = color
        this.clip = clip

        this.elevation = elevation
        this.ambientAlpha = ambientAlpha

        this.offset = Point.create(offset.x, offset.y)
        this.radius = radius
        this.spread = spread
    }

    equals(value: Shadow): boolean {
        switch (this.type) {
            case ShadowType.Blur:
            case ShadowType.Inner:
                return (
                    value.type === this.type &&
                    value.offset.x === this.offset.x &&
                    value.offset.y === this.offset.y &&
                    value.radius === this.radius &&
                    value.color.value === this.color.value &&
                    value.clip === this.clip &&
                    value.spread === this.spread
                )
            case ShadowType.Light:
                return (
                    value.type === this.type &&
                    value.elevation === this.elevation &&
                    value.ambientAlpha === this.ambientAlpha &&
                    value.color.value === this.color.value &&
                    value.clip === this.clip
                )

            default: return false
        }
    }

    gradient(gradient?: Gradient): this {
        this.shadowGradient = gradient
        return this
    }

    shadow(shadow?: Shadow): this {
        this.childShadow = shadow
        return this
    }
    
    withClip(clip: boolean): this {
        this.clip = clip
        return this
    }

    static equivalent(oldS: Shadow, newS: Shadow): boolean {
        return oldS.equals(newS)
    }
}

const emptyPoint = Point.create(0f, 0f)

export function shadow(
    elevation: number = 5,
    color: Color = Color.Black,
    clip: boolean = false,
    ambientAlpha: number = 0.04
): Shadow {
    return new Shadow(
        ShadowType.Light,
        color,
        clip,
        elevation,
        ambientAlpha,
        emptyPoint,
        10,
        1
    )
}

export function shadowBlur(
    offset: Point = emptyPoint,
    radius: number = 10,
    color: Color = Color.Black,
    spread: number = 1,
    clip: boolean = false,
): Shadow {
    return new Shadow(
        ShadowType.Blur,
        color,
        clip,
        0,
        0,
        offset,
        radius,
        spread
    )
}

export function shadowInner(
    offset: Point = emptyPoint,
    radius: number = 10,
    color: Color = Color.Black,
    spread: number = 1,
    clip: boolean = false,
): Shadow {
    return new Shadow(
        ShadowType.Inner,
        color,
        clip,
        0,
        0,
        offset,
        radius,
        spread
    )
}

export function shadowVoluminousInner(
    offset: Point = emptyPoint,
    radius: number = 10,
    gradient: Gradient = LinearGradient.makeForDirection(
        GradientDirection.RightBottom,
        [Color.Black.withAlpha(150), Color.gray(50).withAlpha(150), Color.gray(200).withAlpha(150), Color.White.withAlpha(150)],
        [0, 0.4, 0.6, 1]
    ),
    spread: number = 1,
    clip: boolean = false,
): Shadow {
    return new Shadow(
        ShadowType.Inner,
        Color.Black,
        clip,
        0,
        0,
        offset,
        radius,
        spread
    ).gradient(gradient)
}

export function shadowVoluminousOuter(
    offset: Point = emptyPoint,
    radius: number = 10,
    gradient: Gradient = LinearGradient.makeForDirection(
        GradientDirection.LeftTop,
        [Color.Black, Color.gray(50), Color.gray(200), Color.White],
        [0, 0.4, 0.8, 1]
    ),
    spread: number = 1,
    clip: boolean = false,
): Shadow {
    return new Shadow(
        ShadowType.Blur,
        Color.Black,
        clip,
        0,
        0,
        offset,
        radius,
        spread
    ).gradient(gradient)
}