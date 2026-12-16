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

import { AnimatedState } from "arkui.incremental.runtime"
import { memo } from "arkui.incremental.runtime.annotations"
import { ShaderEffect } from "./shader-effect"
import { ShaderSurface } from "./shader-surface"

// Shader 1: Water Ripple — expanding concentric wave distortions.
// Creates an underwater / heat-haze effect with spiral rings and shimmer.
export const CAMERA_SHADER_WATER_RIPPLE: string = `
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float2 centered = uv - 0.5;
    float dist = length(centered);
    float angle = atan(centered.y, centered.x);

    // Expanding ring waves
    float ring1 = sin(dist * 18.0 - iTime * 2.0) * 0.035;
    float ring2 = sin(dist * 28.0 - iTime * 3.5 + angle * 4.0) * 0.022;
    // Cross-hatch shimmer
    float shimmer = cos(centered.x * 12.0 + iTime * 1.5)
                  * sin(centered.y * 12.0 + iTime * 1.5) * 0.018;

    float totalDistort = ring1 + ring2 + shimmer;
    float2 sampleUV = uv + normalize(centered + 0.001) * totalDistort;
    half4 col = iBackground.eval(sampleUV * iResolution);

    // Cool blue tint on distortion peaks (refraction look)
    float peak = abs(totalDistort) * 25.0;
    col.rgb = mix(col.rgb, col.rgb * float3(0.85, 0.95, 1.2), peak * 0.35);

    // Vignette
    col.rgb *= 1.0 - dist * 0.45;

    return col;
}
`

// Shader 2: Chromatic Aberration — obvious R/B channel split with glitch.
// Red channel shifted right, blue shifted left, with horizontal glitch bands.
export const CAMERA_SHADER_CHROMATIC: string = `
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float shift = 12.0 + 6.0 * sin(iTime * 1.2);  // 12-18 pixel shift

    // R shifted right, B shifted left — strong chromatic aberration
    float r = iBackground.eval(float2(fragCoord.x + shift, fragCoord.y)).r;
    float g = iBackground.eval(fragCoord).g;
    float b = iBackground.eval(float2(fragCoord.x - shift, fragCoord.y)).b;

    // Glitch: periodic horizontal blocks with random horizontal shift
    float block = floor(uv.y * 40.0);
    float glitch = fract(sin(block * 127.1 + iTime * 3.0) * 1000.0);
    if (glitch > 0.90) {
        float gShift = (glitch - 0.90) * 200.0;
        r = iBackground.eval(float2(fragCoord.x + gShift, fragCoord.y)).r;
    }

    // Scanlines
    float scan = 0.92 + 0.08 * sin(fragCoord.y * 2.5 + iTime * 3.0);

    float3 result = float3(r, g, b) * scan;

    // Edge vignette darkening
    float2 c = uv - 0.5;
    float vignette = 1.0 - dot(c, c) * 0.6;
    result *= vignette;

    return half4(result, 1.0);
}
`

// Shader 3: Edge Glow — Sobel-like edge detection with bright neon outlines.
// Darkens smooth areas, traces object edges in cycling neon colors.
export const CAMERA_SHADER_EDGE_GLOW: string = `
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;

float gray(half4 c) {
    return dot(c.rgb, float3(0.299, 0.587, 0.114));
}

half4 main(float2 fragCoord) {
    float s = 4.0;  // sample distance — larger = thicker edges
    half4 tl = iBackground.eval(float2(fragCoord.x - s, fragCoord.y - s));
    half4 t  = iBackground.eval(float2(fragCoord.x,     fragCoord.y - s));
    half4 tr = iBackground.eval(float2(fragCoord.x + s, fragCoord.y - s));
    half4 l  = iBackground.eval(float2(fragCoord.x - s, fragCoord.y));
    half4 r  = iBackground.eval(float2(fragCoord.x + s, fragCoord.y));
    half4 bl = iBackground.eval(float2(fragCoord.x - s, fragCoord.y + s));
    half4 b  = iBackground.eval(float2(fragCoord.x,     fragCoord.y + s));
    half4 br = iBackground.eval(float2(fragCoord.x + s, fragCoord.y + s));

    // Sobel operator — horizontal and vertical gradients
    float gx = -gray(tl) - 2.0*gray(l) - gray(bl) + gray(tr) + 2.0*gray(r) + gray(br);
    float gy = -gray(tl) - 2.0*gray(t) - gray(tr) + gray(bl) + 2.0*gray(b) + gray(br);
    float edge = sqrt(gx*gx + gy*gy);

    half4 center = iBackground.eval(fragCoord);

    // Neon edge color cycling
    float3 neon = float3(
        0.5 + 0.5 * sin(iTime * 0.7 + edge * 1.5),
        0.5 + 0.5 * cos(iTime * 0.6 + edge * 2.0 + 1.0),
        0.5 + 0.5 * sin(iTime * 0.8 + edge * 2.5 + 2.0)
    );

    // Darken background, brighten edges
    float edgeMask = smoothstep(0.08, 0.3, edge);
    float3 result = center.rgb * (0.15 + 0.85 * (1.0 - edgeMask));
    result += neon * edgeMask * 2.5;

    // Bloom glow on strongest edges
    float bloom = smoothstep(0.25, 0.6, edge);
    result += neon * bloom * 0.6;

    return half4(result, 1.0);
}
`

// Shader 4: Ink Wash (水墨画) — Chinese ink wash painting effect.
// Posterizes into 5 ink tones with dark brush-stroke outlines on xuan paper.
export const CAMERA_SHADER_INK_WASH: string = `
uniform shader iBackground;
uniform float2 iResolution;

float gray(half4 c) {
    return dot(c.rgb, float3(0.299, 0.587, 0.114));
}

half4 main(float2 fragCoord) {
    float s = 3.0;
    half4 c = iBackground.eval(fragCoord);
    half4 l = iBackground.eval(float2(fragCoord.x - s, fragCoord.y));
    half4 r = iBackground.eval(float2(fragCoord.x + s, fragCoord.y));
    half4 t = iBackground.eval(float2(fragCoord.x, fragCoord.y - s));
    half4 b = iBackground.eval(float2(fragCoord.x, fragCoord.y + s));
    float edge = abs(gray(l) - gray(r)) + abs(gray(t) - gray(b));

    // 5 classical ink tones: 焦 burnt / 浓 thick / 重 heavy / 淡 light / 清 clear
    float lum = dot(c.rgb, float3(0.299, 0.587, 0.114));
    float ink = floor(lum * 5.0) / 4.0;

    float3 inkColor = float3(0.06, 0.05, 0.04);
    float3 paper    = float3(0.93, 0.89, 0.82);
    float3 result = mix(paper, inkColor, 1.0 - ink);

    // Brush-stroke outlines (darker where edges detected)
    float stroke = smoothstep(0.06, 0.22, edge);
    result = mix(result, inkColor * 0.85, stroke * 0.55);

    // Soft ink bleed: darken near-ink areas slightly for watercolor diffusion feel
    float bleed = smoothstep(0.3, 0.7, lum) * 0.08;
    result += inkColor * bleed * 0.3;

    // Xuan paper grain
    float noise = fract(sin(dot(fragCoord, float2(12.9898, 78.233))) * 43758.5453);
    result *= 0.965 + 0.035 * noise;

    // Corner vignette
    float2 uv = fragCoord / iResolution;
    result *= 1.0 - dot(uv - 0.5, uv - 0.5) * 0.35;

    return half4(result, 1.0);
}
`

export function compileCameraEffect(sksl: string): AnimatedState<ShaderEffect> | undefined {
    try {
        console.log("[CameraEffects] Compiling shader (" + sksl.length.toString() + " chars)")
        const result = ShaderEffect.create(sksl)
        console.log("[CameraEffects] Shader compiled OK")
        return result
    } catch (e) {
        console.error("[CameraEffects] Shader compile error: " + e.message)
        return undefined
    }
}

export function cameraEffectLabel(index: int): string {
    if (index === 0) return "Off"
    if (index === 1) return "Ink Wash"
    if (index === 2) return "Water Ripple"
    if (index === 3) return "Chromatic"
    if (index === 4) return "Edge Glow"
    return "Off"
}

/**
 * Conditionally wraps content in a ShaderSurface when an effect is active.
 * Callers compile effects and manage selection; this component handles the
 * render branching (ShaderSurface vs direct content).
 *
 * Usage:
 *   const compiled = remember(() => compileCameraEffect(SOME_SHADER))
 *   ShaderEffectOverlay(compiled?.value) { ImageCore(painter, { ... }) }
 */
@memo
export function ShaderEffectOverlay(
    effect: ShaderEffect | undefined,
    content: () => void,
): void {
    if (effect !== undefined) {
        // @memo params are re-read as `T | undefined` on every access, so the
        // guard above does not narrow `effect` — assert once into an alias.
        // @SuppressWarnings("redundant-non-null-assertion")
        const active: ShaderEffect = effect!
        ShaderSurface(active) {
            content()
        }
    } else {
        content()
    }
}
