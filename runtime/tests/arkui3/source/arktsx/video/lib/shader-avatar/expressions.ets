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

export enum AvatarExpression {
    NEUTRAL,
    HAPPY,
    SMILE,
    CONCERNED,
    SURPRISED,
    CONFIDENT,
    CONFUSED,
    APOLOGETIC,
    CRY,
}

export class ExpressionTargets {
    readonly mouthOpen: number
    readonly mouthWidth: number
    readonly browHeight: number
    readonly browFurrow: number
    readonly eyeOpenness: number
    readonly tearAmount: number

    constructor(
        mouthOpen: number, mouthWidth: number,
        browHeight: number, browFurrow: number, eyeOpenness: number,
        tearAmount: number = 0.0
    ) {
        this.mouthOpen = mouthOpen
        this.mouthWidth = mouthWidth
        this.browHeight = browHeight
        this.browFurrow = browFurrow
        this.eyeOpenness = eyeOpenness
        this.tearAmount = tearAmount
    }

    static readonly NEUTRAL: ExpressionTargets = new ExpressionTargets(0.0, 0.0, 0.5, 0.0, 0.7)
    static readonly HAPPY: ExpressionTargets = new ExpressionTargets(0.3, 0.8, 0.6, 0.0, 0.8)
    static readonly SMILE: ExpressionTargets = new ExpressionTargets(0.05, 1.0, 0.55, 0.0, 0.65)
    static readonly CONCERNED: ExpressionTargets = new ExpressionTargets(0.0, -0.3, 0.7, 0.6, 0.8)
    static readonly SURPRISED: ExpressionTargets = new ExpressionTargets(0.6, 0.3, 0.9, 0.0, 1.0)
    static readonly CONFIDENT: ExpressionTargets = new ExpressionTargets(0.1, 0.4, 0.6, 0.0, 0.8)
    static readonly CONFUSED: ExpressionTargets = new ExpressionTargets(0.15, -0.2, 0.4, 0.3, 0.6)
    static readonly APOLOGETIC: ExpressionTargets = new ExpressionTargets(0.2, -0.4, 0.6, 0.5, 0.5)
    static readonly CRY: ExpressionTargets = new ExpressionTargets(0.4, -0.6, 0.7, 0.7, 0.3, 1.0)

    static forExpression(expr: AvatarExpression): ExpressionTargets {
        switch (expr) {
            case AvatarExpression.NEUTRAL: return ExpressionTargets.NEUTRAL
            case AvatarExpression.HAPPY: return ExpressionTargets.HAPPY
            case AvatarExpression.SMILE: return ExpressionTargets.SMILE
            case AvatarExpression.CONCERNED: return ExpressionTargets.CONCERNED
            case AvatarExpression.SURPRISED: return ExpressionTargets.SURPRISED
            case AvatarExpression.CONFIDENT: return ExpressionTargets.CONFIDENT
            case AvatarExpression.CONFUSED: return ExpressionTargets.CONFUSED
            case AvatarExpression.APOLOGETIC: return ExpressionTargets.APOLOGETIC
            case AvatarExpression.CRY: return ExpressionTargets.CRY
            default: return ExpressionTargets.NEUTRAL
        }
    }

    static lerp(a: ExpressionTargets, b: ExpressionTargets, t: number): ExpressionTargets {
        const s = 1.0 - t
        return new ExpressionTargets(
            a.mouthOpen * s + b.mouthOpen * t,
            a.mouthWidth * s + b.mouthWidth * t,
            a.browHeight * s + b.browHeight * t,
            a.browFurrow * s + b.browFurrow * t,
            a.eyeOpenness * s + b.eyeOpenness * t,
            a.tearAmount * s + b.tearAmount * t,
        )
    }

    static forExpressionWithIntensity(expr: AvatarExpression, intensity: number): ExpressionTargets {
        const clamped = Math.max(0.0, Math.min(1.0, intensity))
        const targets = ExpressionTargets.forExpression(expr)
        return ExpressionTargets.lerp(ExpressionTargets.NEUTRAL, targets, clamped)
    }
}
