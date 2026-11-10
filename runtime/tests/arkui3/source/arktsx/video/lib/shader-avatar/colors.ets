/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/**
 * Color scheme for shader avatar rendering.
 * Each role has an idle value and an active value for state transitions.
 */
export class AvatarColorScheme {
    readonly name: string
    readonly headC1: number[]
    readonly headC1Active: number[]
    readonly headC2: number[]
    readonly headC2Active: number[]
    readonly bodyC1: number[]
    readonly bodyC1Active: number[]
    readonly bodyC2: number[]
    readonly bodyC2Active: number[]
    readonly accentC: number[]
    readonly accentCActive: number[]
    readonly eyeC: number[]
    readonly eyeCActive: number[]
    readonly glowC: number[]
    readonly glowCActive: number[]
    readonly handC: number[]
    readonly handCActive: number[]
    readonly particleC: number[]
    readonly particleCActive: number[]

    constructor(name: string,
        headC1: number[], headC1Active: number[],
        headC2: number[], headC2Active: number[],
        bodyC1: number[], bodyC1Active: number[],
        bodyC2: number[], bodyC2Active: number[],
        accentC: number[], accentCActive: number[],
        eyeC: number[], eyeCActive: number[],
        glowC: number[], glowCActive: number[],
        handC: number[], handCActive: number[],
        particleC: number[], particleCActive: number[]) {
        this.name = name
        this.headC1 = headC1; this.headC1Active = headC1Active
        this.headC2 = headC2; this.headC2Active = headC2Active
        this.bodyC1 = bodyC1; this.bodyC1Active = bodyC1Active
        this.bodyC2 = bodyC2; this.bodyC2Active = bodyC2Active
        this.accentC = accentC; this.accentCActive = accentCActive
        this.eyeC = eyeC; this.eyeCActive = eyeCActive
        this.glowC = glowC; this.glowCActive = glowCActive
        this.handC = handC; this.handCActive = handCActive
        this.particleC = particleC; this.particleCActive = particleCActive
    }

    /** Format [r,g,b] as vec3(r, g, b) SKSL expression */
    static vec3(rgb: number[]): string {
        return `vec3(${rgb[0]}, ${rgb[1]}, ${rgb[2]})`
    }

    static readonly ROBOT_BLUE: AvatarColorScheme = new AvatarColorScheme("robot_blue",
        [0.10, 0.12, 0.35], [0.08, 0.28, 0.12],
        [0.22, 0.42, 0.78], [0.18, 0.65, 0.28],
        [0.07, 0.09, 0.28], [0.05, 0.22, 0.08],
        [0.14, 0.23, 0.52], [0.12, 0.48, 0.18],
        [0.3, 0.5, 1.0],    [0.2, 0.9, 0.3],
        [0.0, 0.7, 0.85],   [0.2, 1.0, 0.3],
        [0.12, 0.2, 0.45],  [0.1, 0.5, 0.15],
        [0.3, 0.75, 1.0],   [0.4, 0.9, 0.3],
        [0.3, 0.5, 1.0],    [0.2, 0.8, 0.3],
    )

    static readonly CYBER_BLUE: AvatarColorScheme = new AvatarColorScheme("cyber_blue",
        [0.10, 0.12, 0.35], [0.10, 0.12, 0.35],
        [0.22, 0.42, 0.78], [0.22, 0.42, 0.78],
        [0.07, 0.09, 0.28], [0.07, 0.09, 0.28],
        [0.14, 0.23, 0.52], [0.14, 0.23, 0.52],
        [0.3, 0.7, 1.0],    [0.3, 0.7, 1.0],
        [0.0, 1.0, 0.85],   [0.0, 1.0, 0.85],
        [0.08, 0.2, 0.5],   [0.08, 0.2, 0.5],
        [0.3, 0.75, 1.0],   [0.3, 0.75, 1.0],
        [0.3, 0.5, 1.0],    [0.3, 0.5, 1.0],
    )

    static readonly NATURE_GREEN: AvatarColorScheme = new AvatarColorScheme("nature_green",
        [0.06, 0.18, 0.08], [0.12, 0.35, 0.06],
        [0.15, 0.45, 0.12], [0.28, 0.65, 0.10],
        [0.04, 0.12, 0.05], [0.08, 0.28, 0.04],
        [0.10, 0.30, 0.08], [0.18, 0.52, 0.10],
        [0.2, 0.8, 0.3],    [0.5, 1.0, 0.2],
        [0.1, 0.9, 0.3],    [0.4, 1.0, 0.2],
        [0.05, 0.3, 0.08],  [0.1, 0.5, 0.05],
        [0.2, 0.7, 0.3],    [0.4, 0.9, 0.2],
        [0.15, 0.6, 0.2],   [0.3, 0.8, 0.15],
    )

    static readonly SUNSET_WARM: AvatarColorScheme = new AvatarColorScheme("sunset_warm",
        [0.30, 0.10, 0.08], [0.40, 0.15, 0.05],
        [0.60, 0.25, 0.10], [0.75, 0.35, 0.08],
        [0.20, 0.08, 0.06], [0.30, 0.12, 0.04],
        [0.40, 0.15, 0.08], [0.55, 0.22, 0.06],
        [1.0, 0.5, 0.1],    [1.0, 0.7, 0.2],
        [1.0, 0.6, 0.2],    [1.0, 0.8, 0.3],
        [0.4, 0.12, 0.05],  [0.5, 0.2, 0.08],
        [1.0, 0.6, 0.3],    [1.0, 0.75, 0.3],
        [0.8, 0.4, 0.15],   [1.0, 0.6, 0.2],
    )

    static readonly NEON_CYBER: AvatarColorScheme = new AvatarColorScheme("neon_cyber",
        [0.12, 0.04, 0.25], [0.20, 0.02, 0.35],
        [0.30, 0.08, 0.55], [0.45, 0.05, 0.70],
        [0.08, 0.03, 0.18], [0.15, 0.02, 0.28],
        [0.18, 0.06, 0.38], [0.30, 0.04, 0.52],
        [0.0, 1.0, 0.9],    [1.0, 0.0, 0.9],
        [0.0, 1.0, 0.9],    [1.0, 0.0, 1.0],
        [0.15, 0.02, 0.35], [0.25, 0.0, 0.5],
        [0.5, 0.0, 1.0],    [0.0, 1.0, 0.9],
        [0.3, 0.0, 0.8],    [0.0, 0.8, 1.0],
    )

    static readonly LAVA_RED: AvatarColorScheme = new AvatarColorScheme("lava_red",
        [0.35, 0.08, 0.04], [0.45, 0.12, 0.03],
        [0.55, 0.15, 0.06], [0.70, 0.20, 0.05],
        [0.25, 0.06, 0.03], [0.35, 0.10, 0.02],
        [0.40, 0.12, 0.05], [0.55, 0.15, 0.04],
        [1.0, 0.4, 0.1],    [1.0, 0.6, 0.15],
        [1.0, 0.8, 0.2],    [1.0, 0.9, 0.3],
        [0.5, 0.15, 0.05],  [0.7, 0.2, 0.08],
        [0.9, 0.5, 0.15],   [1.0, 0.6, 0.2],
        [1.0, 0.3, 0.1],    [1.0, 0.5, 0.15],
    )

    static readonly ICE_FROST: AvatarColorScheme = new AvatarColorScheme("ice_frost",
        [0.85, 0.90, 0.95], [0.90, 0.95, 1.0],
        [0.70, 0.82, 0.92], [0.80, 0.90, 0.98],
        [0.65, 0.78, 0.88], [0.75, 0.85, 0.95],
        [0.55, 0.70, 0.82], [0.65, 0.78, 0.90],
        [0.4, 0.7, 1.0],    [0.5, 0.8, 1.0],
        [0.2, 0.8, 1.0],    [0.4, 0.9, 1.0],
        [0.5, 0.7, 0.9],    [0.6, 0.8, 0.95],
        [0.8, 0.88, 0.95],  [0.9, 0.95, 1.0],
        [0.3, 0.6, 0.9],    [0.4, 0.7, 1.0],
    )

    static readonly GOLD_ROYAL: AvatarColorScheme = new AvatarColorScheme("gold_royal",
        [0.40, 0.30, 0.15], [0.50, 0.38, 0.18],
        [0.70, 0.55, 0.20], [0.80, 0.65, 0.25],
        [0.25, 0.18, 0.10], [0.35, 0.25, 0.12],
        [0.45, 0.35, 0.15], [0.55, 0.42, 0.18],
        [1.0, 0.85, 0.3],   [1.0, 0.9, 0.4],
        [1.0, 0.9, 0.4],    [1.0, 0.95, 0.5],
        [0.6, 0.45, 0.15],  [0.7, 0.55, 0.2],
        [0.85, 0.7, 0.3],   [0.95, 0.8, 0.35],
        [0.9, 0.75, 0.25],  [1.0, 0.85, 0.3],
    )

    // Anime girl schemes: headC = skin, bodyC = dress, accentC = hair,
    // eyeC = iris, handC = skin, particleC = ribbon. Idle == active
    // (hair/dress colors don't shift with behavior state).

    static readonly ANIME_SAKURA: AvatarColorScheme = new AvatarColorScheme("anime_sakura",
        [1.0, 0.9, 0.84],   [1.0, 0.9, 0.84],
        [0.93, 0.76, 0.68], [0.93, 0.76, 0.68],
        [0.16, 0.22, 0.48], [0.16, 0.22, 0.48],
        [0.10, 0.14, 0.36], [0.10, 0.14, 0.36],
        [0.99, 0.55, 0.75], [0.99, 0.55, 0.75],
        [0.30, 0.60, 0.98], [0.30, 0.60, 0.98],
        [1.0, 0.85, 0.9],   [1.0, 0.85, 0.9],
        [1.0, 0.9, 0.84],   [1.0, 0.9, 0.84],
        [0.92, 0.26, 0.36], [0.92, 0.26, 0.36],
    )

    static readonly ANIME_MIDNIGHT: AvatarColorScheme = new AvatarColorScheme("anime_midnight",
        [1.0, 0.92, 0.87],  [1.0, 0.92, 0.87],
        [0.94, 0.8, 0.73],  [0.94, 0.8, 0.73],
        [0.16, 0.07, 0.12], [0.16, 0.07, 0.12],
        [0.10, 0.05, 0.09], [0.10, 0.05, 0.09],
        [0.13, 0.16, 0.38], [0.13, 0.16, 0.38],
        [0.98, 0.72, 0.25], [0.98, 0.72, 0.25],
        [0.8, 0.9, 1.0],    [0.8, 0.9, 1.0],
        [1.0, 0.92, 0.87],  [1.0, 0.92, 0.87],
        [0.9, 0.25, 0.35],  [0.9, 0.25, 0.35],
    )

    static getByName(name: string): AvatarColorScheme | undefined {
        if (name === "robot_blue") return AvatarColorScheme.ROBOT_BLUE
        if (name === "cyber_blue") return AvatarColorScheme.CYBER_BLUE
        if (name === "nature_green") return AvatarColorScheme.NATURE_GREEN
        if (name === "sunset_warm") return AvatarColorScheme.SUNSET_WARM
        if (name === "neon_cyber") return AvatarColorScheme.NEON_CYBER
        if (name === "lava_red") return AvatarColorScheme.LAVA_RED
        if (name === "ice_frost") return AvatarColorScheme.ICE_FROST
        if (name === "gold_royal") return AvatarColorScheme.GOLD_ROYAL
        if (name === "anime_sakura") return AvatarColorScheme.ANIME_SAKURA
        if (name === "anime_midnight") return AvatarColorScheme.ANIME_MIDNIGHT
        return undefined
    }
}
