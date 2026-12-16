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

import { Shader } from 'arktsx.graphics'
import { lerp } from '../utils'
import { Color } from "./color"
import { GradientBase } from "./gradient"

enum DirectionType {
    None,
    Angle,
    Direction,
}

export enum GradientDirection {
    None,
    LeftTop,
    LeftCenter,
    LeftBottom,
    CenterTop,
    CenterBottom,
    RightTop,
    RightCenter,
    RightBottom,
}

export class LinearGradient extends GradientBase {
    constructor(colors: Color[], colorStops?: number[], repeating: boolean = false) {
        super(colors, colorStops, repeating)
    }
    private directionType = DirectionType.Angle
    private direction = GradientDirection.None // no direction
    private useAngle = true // TODO direction?
    private angle: number = 0.0
    private startX: number = 0
    private startY: number = 0
    private endX: number = 0
    private endY: number = 0

    protected override willChange(x: number, y: number, width: number, height: number): boolean {
        return (this.directionType == DirectionType.Angle) && super.willChange(x, y, width, height)
    }

    protected buildShader(): Shader {
        if (this.directionType !== DirectionType.None) {
            this.computeAnchorPoints()
        }
        let positionsBuffer: ArrayBuffer | undefined
        const positions = this.positions
        if (positions !== undefined) {
            positionsBuffer = positions.buffer
        }
        return Shader.makeLinearGradient(
            this.startX.toFloat(), this.startY.toFloat(),
            this.endX.toFloat(), this.endY.toFloat(),
            this.colors.buffer, positionsBuffer,
            this.defaultGradientStyle
        )
    }

    private computeAnchorPoints() {
        let angle = this.angle
        if (this.directionType == DirectionType.Direction) {
            const baseAngle = Math.atan((this.width) / this.height) * (180 / Math.PI)
            switch (this.direction) {
                case GradientDirection.LeftTop: {
                    angle = baseAngle - 90
                    break
                }
                case GradientDirection.LeftCenter: {
                    angle = -90
                    break
                }
                case GradientDirection.LeftBottom: {
                    angle = baseAngle - 180
                    break
                }
                case GradientDirection.CenterTop: {
                    angle = 0
                    break
                }
                case GradientDirection.CenterBottom: {
                    angle = 180
                    break
                }
                case GradientDirection.RightTop: {
                    angle = baseAngle
                    break
                }
                case GradientDirection.RightCenter: {
                    angle = 90
                    break
                }
                case GradientDirection.RightBottom: {
                    angle = baseAngle + 90
                    break
                }
                default:
                    break
            }
        }
        angle %= 360
        if (angle < 0) angle += 360

        let sx: number = 0, sy: number = 0, ex: number = 0, ey: number = 0
        let cx = this.x + this.width / 2
        let cy = this.y + this.height / 2

        if (angle === 0) { // To top
            sx = ex = cx
            ey = this.y
            sy = ey + this.height
        } else if (angle === 180) { // To bottom
            sx = ex = cx
            sy = this.y
            ey = sy + this.height
        } else if (angle === 90) { // To right
            sy = ey = cy
            sx = this.x
            ex = sx + this.width
        } else if (angle === 270) { // To left
            sy = ey = cy
            ex = this.x
            sx = ex + this.width
        } else {
            // See https://developer.mozilla.org/en-US/docs/Web/CSS/gradient/linear-gradient#composition_of_a_linear_gradient
            // TODO optimize 45deg?
            let angleRad = (90 - angle) / 180 * Math.PI
            let directionY = -Math.sin(angleRad) // clockwise, from top direction
            let directionX = Math.cos(angleRad)
            let dirToCornerX: number, dirToCornerY: number
            if (angle < 90 || angle > 180 && angle < 270) {
                // use top-right and bottom-left corners as closest
                dirToCornerX = this.width / 2
                dirToCornerY = -this.height / 2
            } else {
                // use top-left and bottom-right corners as closest
                dirToCornerX = -this.width / 2
                dirToCornerY = this.height / 2
            }

            let gradientHalfLength = Math.abs(directionX * dirToCornerX) + Math.abs(directionY * dirToCornerY)
            let dx = directionX * gradientHalfLength
            let dy = directionY * gradientHalfLength
            sx = cx - dx
            ex = cx + dx
            sy = cy - dy
            ey = cy + dy
        }

        if (this.repeating) {
            ex = lerp(this.gradientSize, sx, ex)
            ey = lerp(this.gradientSize, sy, ey)
        }

        this.startX = sx
        this.startY = sy
        this.endX = ex
        this.endY = ey
    }

    static makeForTwoPoints(sx: number, sy: number, ex: number, ey: number, colors: Color[], colorStops?: number[], repeating: boolean = false): LinearGradient {
        let gradient = new LinearGradient(colors, colorStops, repeating)
        gradient.startX = sx
        gradient.startY = sy
        gradient.endX = ex
        gradient.endY = ey
        gradient.directionType = DirectionType.None
        return gradient
    }

    static makeForAngle(angle: number, colors: Color[], colorStops?: number[], repeating: boolean = false): LinearGradient {
        let gradient = new LinearGradient(colors, colorStops, repeating)
        gradient.directionType = DirectionType.Angle
        gradient.angle = angle
        return gradient
    }

    static makeForDirection(direction: GradientDirection, colors: Color[], colorStops?: number[], repeating: boolean = false): LinearGradient {
        let gradient = new LinearGradient(colors, colorStops, repeating)
        gradient.directionType = DirectionType.Direction
        gradient.direction = direction
        return gradient
    }
}

export function linearGradient(sx: number, sy: number, ex: number, ey: number, colors: Color[]): LinearGradient {
    return LinearGradient.makeForTwoPoints(sx, sy, ex, ey, colors)
}

export function linearGradientByDirection(angle: number, colors: Color[], colorStops?: number[], repeating: boolean = false): LinearGradient {
    return LinearGradient.makeForAngle(angle, colors, colorStops, repeating)
}

export interface RadialGradientOptions {
    // @SuppressWarnings("optional-interface-property")
    x?: number,
    // @SuppressWarnings("optional-interface-property")
    xPct?: number,
    // @SuppressWarnings("optional-interface-property")
    y?: number,
    // @SuppressWarnings("optional-interface-property")
    yPct?: number,
    // @SuppressWarnings("optional-interface-property")
    r?: number,
    // @SuppressWarnings("optional-interface-property")
    rPct?: number,
    colors: Color[],
    // @SuppressWarnings("optional-interface-property")
    colorStops?: number[],
    // @SuppressWarnings("optional-interface-property")
    repeating?: boolean,
}

export class RadialGradient extends GradientBase {
    constructor(
        colors: Color[],
        colorStops?: number[],
        repeating: boolean = false
    ) {
        super(colors, colorStops, repeating)
    }
    private centerX: number = 0
    private centerY: number = 0
    private centerXPct?: number
    private centerYPct?: number
    private radius: number = 0
    private radiusPct?: number

    protected buildShader(): Shader {
        let radius = (this.radiusPct === undefined)
            ? this.radius
            : this.width * this.radiusPct! / 100 // TODO actually this is trash, but ArkUI-compatible trash. How to interpret ArkUI radius?!
        let cx = (this.centerXPct === undefined)
            ? this.centerX
            : this.width * this.centerXPct! / 100
        let cy = (this.centerYPct === undefined)
            ? this.centerY
            : this.height * this.centerYPct! / 100

        cx += this.x
        cy += this.y
        if (this.repeating) {
            radius *= this.gradientSize
        }

        let positionsBuffer: ArrayBuffer | undefined
        const positions = this.positions
        if (positions !== undefined) {
            positionsBuffer = positions.buffer
        }
        return Shader.makeRadialGradient(
            cx.toFloat(), cy.toFloat(), radius.toFloat(),
            this.colors.buffer,
            positionsBuffer,
            this.defaultGradientStyle
        )
    }

    protected override willChange(x: number, y: number, width: number, height: number): boolean {
        let hasSpec = this.centerXPct != undefined || this.centerYPct != undefined || this.radiusPct != undefined
        return hasSpec && super.willChange(x, y, width, height)
    }

    static makeFixed(x: number, y: number, r: number, colors: Color[], colorStops?: number[]): RadialGradient {
        let gradient = new RadialGradient(colors, colorStops)
        gradient.centerX = x
        gradient.centerY = y
        gradient.radius = r

        return gradient
    }

    static makeFromOptions(options: RadialGradientOptions): RadialGradient {
        let gradient = new RadialGradient(options.colors, options.colorStops, options.repeating)

        if (options.rPct != undefined) {
            gradient.radiusPct = options.rPct
        } else {
            gradient.radius = options.r ?? 0
        }

        if (options.xPct != undefined) {
            gradient.centerXPct = options.xPct
        } else {
            gradient.centerX = options.x ?? 0
        }

        if (options.yPct != undefined) {
            gradient.centerYPct = options.yPct
        } else {
            gradient.centerY = options.y ?? 0
        }

        return gradient
    }
}

export function radialGradient(x: number, y: number, r: number, colors: Color[], colorStops?: number[]): RadialGradient {
    return RadialGradient.makeFixed(x, y, r, colors, colorStops)
}
