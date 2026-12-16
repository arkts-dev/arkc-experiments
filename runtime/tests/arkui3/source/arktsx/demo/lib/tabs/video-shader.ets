/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { AnimatedImagePlayer, FileVideoSource, ShaderVideoSource, ShaderController } from "arktsx.video"
import { ShaderAvatarBuilder, AvatarColorScheme } from "arktsx.video"
import { IDLE_SIMPLE } from "arktsx.video"
import { HeadCircle, VisorBand, EyesDot, BodyRound, ChestCore, Neck, ArmsSimple, AntennaBall, SpaceBackground } from "arktsx.video"
import { GroundGlow, ParticleOrbit, HeadGlow } from "arktsx.video"
import { Canvas } from "arktsx.graphics"
import { $r } from "../res/resources"

const plasmaShader = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float t = iTime * 3.0;

    // Mouse interaction — warp UVs toward cursor
    float2 diff = uv - iMouse;
    float dist = length(diff);
    float influence = exp(-dist * dist * 12.0) * 0.12;
    float2 warpedUv = uv + float2(-diff.y, diff.x) * influence * 15.0;

    // Warped coordinates — multiple overlapping sine distortions
    float2 p = warpedUv * 6.2831;
    p.x += sin(p.y * 3.0 + t * 2.0) * 0.8;
    p.y += cos(p.x * 2.5 + t * 1.7) * 0.8;

    // Layered plasma bands
    float v1 = sin(p.x + t);
    float v2 = sin(p.y + t * 0.7);
    float v3 = sin(p.x + p.y + t * 1.3);
    float v4 = sin(length(warpedUv - 0.5) * 12.0 - t * 4.0);
    float v5 = sin(sqrt((warpedUv.x - 0.5) * (warpedUv.x - 0.5) + (warpedUv.y - 0.5) * (warpedUv.y - 0.5)) * 18.0 + t * 2.5);

    float v = (v1 + v2 + v3 + v4 + v5) * 0.2;

    // Vivid color mapping
    vec3 col = vec3(
        0.5 + 0.5 * cos(v * 6.2831 + 0.0),
        0.5 + 0.5 * cos(v * 6.2831 + 2.094),
        0.5 + 0.5 * cos(v * 6.2831 + 4.189)
    );

    // Bright glow near mouse
    col += vec3(0.3, 0.5, 0.8) * exp(-dist * dist * 20.0) * 0.7;

    // Pulsing brightness
    col *= 0.85 + 0.15 * sin(t * 5.0 + uv.x * 10.0);

    return half4(col, 1.0);
}`

export function createPlasmaController(): ShaderController {
    const source = new ShaderVideoSource(plasmaShader)
    source.setFloat2("iMouse", -1.0, -1.0)
    return new ShaderController(source)
}

export class PlasmaTouchState {
    private mx: number = -1.0
    private my: number = -1.0

    setMouse(x: number, y: number, canvasWidth: number, canvasHeight: number): void {
        this.mx = x / canvasWidth
        this.my = y / canvasHeight
    }

    applyToController(controller: ShaderController): void {
        controller.setUniform("iMouse", [this.mx, this.my])
    }
}

export function createAvatarController(): ShaderController {
    const source = new ShaderAvatarBuilder()
        .setBehavior(IDLE_SIMPLE)
        .setColorScheme(AvatarColorScheme.CYBER_BLUE)
        .addPart(SpaceBackground)
        .addPart(HeadCircle)
        .addPart(VisorBand)
        .addPart(EyesDot)
        .addPart(BodyRound)
        .addPart(ChestCore)
        .addPart(Neck)
        .addPart(ArmsSimple)
        .addPart(AntennaBall)
        .addEffect(GroundGlow)
        .addEffect(ParticleOrbit)
        .addEffect(HeadGlow)
        .build()
    return new ShaderController(source)
}

export class VideoTabState {
    private player: AnimatedImagePlayer | undefined = undefined
    private playerReady: boolean = false
    private playerInfo: string = "Not loaded"
    private lastTickTime: number = 0
    private handsUpUntil: number = 0

    get isPlayerReady(): boolean { return this.playerReady }
    get isPlayerLoadedOrFailed(): boolean { return this.playerReady || this.playerInfo !== "Not loaded" }
    get playerStatus(): string { return this.playerInfo }

    loadPlayer(): void {
        if (this.player) return
        const player = new AnimatedImagePlayer()
        this.player = player
        player.load(new FileVideoSource($r.raw.demoAnim)).then((success: boolean) => {
            if (success) {
                this.playerReady = true
                this.playerInfo = player.width.toString() + "x" + player.height.toString() +
                    ", " + player.frameCount.toString() + " frames, " +
                    player.totalDurationMs.toString() + "ms"
                player.play()
            } else {
                this.playerInfo = "Failed: " + player.error
            }
        }).catch((e: Error) => {
            this.playerInfo = "Error: " + e.message
        })
    }

    renderPlayerFrame(canvas: Canvas, x: number, y: number, w: number, h: number): void {
        const player = this.player
        // @SuppressWarnings("implicit-truthiness")
        if (this.playerReady && player) {
            player.renderFrame(canvas, x, y, w, h)
        }
    }

    tickPlayer(currentTimeMs: number): boolean {
        const player = this.player
        if (!this.playerReady || !player) return false
        if (this.lastTickTime <= 0) {
            this.lastTickTime = currentTimeMs
            return false
        }
        const deltaMs = currentTimeMs - this.lastTickTime
        this.lastTickTime = currentTimeMs
        if (deltaMs > 0 && deltaMs < 500) {
            return player.tick(deltaMs)
        }
        return false
    }

    triggerHandsUp(currentTimeMs: number): void {
        this.handsUpUntil = currentTimeMs + 1200
    }

    getHandsUpAmount(currentTimeMs: number): number {
        if (currentTimeMs >= this.handsUpUntil) return 0.0
        const remaining = this.handsUpUntil - currentTimeMs
        const duration = 1200.0
        const progress = 1.0 - remaining / duration
        if (progress < 0.15) return progress / 0.15
        if (progress > 0.7) return (1.0 - progress) / 0.3
        return 1.0
    }
}
