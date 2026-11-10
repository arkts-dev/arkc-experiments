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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, Row, Container, Color, Text, SizePolicy, RoundedCorners,
         Button, ButtonCornersType, ButtonViewType, ButtonSizeType, indents,
         OnDoubleClick, shadow,
         ShaderEffect, ShaderSurface, tr, ProgressBar } from "arktsx.ui"
import { PointerEvent } from "arktsx.graphics"
import { remember, rememberMutableState, rememberAnimatedState, timeAnimation, MutableState, RepeatByArray } from "arkui.incremental.runtime"
import { Title, Title3 } from "../utils/headers"


// ---------------------------------------------------------------------------
// SKSL shader sources — six creative, interactive effects
// ---------------------------------------------------------------------------

const SHADER_GRAVITY: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

half4 main(float2 fragCoord) {
    float2 uv = (fragCoord - 0.5 * iResolution) / iResolution.y;
    float2 mouse = (iMouse * iResolution - 0.5 * iResolution) / iResolution.y;
    float2 delta = uv - mouse;
    float dist = length(delta);

    // Gravitational lensing: deflect background sampling coordinates
    float einsteinR = 0.08;
    float2 deflected = uv;
    if (dist > 0.005) {
        float2 deflection = delta * (einsteinR * einsteinR) / (dist * dist);
        // Fade out distortion far from the lens
        float falloff = 1.0 - smoothstep(einsteinR * 1.5, einsteinR * 4.0, dist);
        deflected = uv - deflection * falloff;
    }
    float2 sampleCoord = deflected * iResolution.y + 0.5 * iResolution;

    half4 bg = iBackground.eval(sampleCoord);

    // Chromatic aberration as color fringe near the lens
    float aberration = (1.0 - smoothstep(0.0, einsteinR * 4.0, dist)) * 0.003;

    // Point-like stars with gaussian falloff
    float3 col = float3(0.0, 0.0, 0.02);
    for (float layer = 0.0; layer < 3.0; layer++) {
        float scale = 15.0 + layer * 10.0;
        float2 starUv = uv * scale;
        float2 starId = floor(starUv);
        float2 starOffset = fract(starUv) - float2(hash(starId), hash(starId + 73.0));
        float starDist = length(starOffset);
        float starHash = hash(starId + 137.0);
        if (starHash > 0.88) {
            float brightness = (starHash - 0.88) * 8.3;
            float twinkle = 0.6 + 0.4 * sin(iTime * (1.5 + starHash * 4.0) + starHash * 80.0);
            float glow = exp(-starDist * starDist * 60.0);
            col += float3(0.9, 0.95, 1.0) * brightness * twinkle * glow;
        }
    }

    // Einstein ring
    float ring = (1.0 - smoothstep(0.0, 0.01, abs(dist - einsteinR))) * 2.0;
    col += float3(ring * 0.3, ring * 0.5, ring);

    // Central mass glow
    float glow = 0.008 / (dist + 0.004);
    col += float3(glow * 0.2, glow * 0.4, glow * 0.9);

    float3 result = bg.rgb + float3(-aberration, 0.0, aberration) + col * 0.5;
    return half4(result, 1.0);
}`

const SHADER_AURORA: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

float noise(float2 p) {
    return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453);
}

float smoothNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = noise(i);
    float b = noise(i + float2(1.0, 0.0));
    float c = noise(i + float2(0.0, 1.0));
    float d = noise(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * smoothNoise(p);
        p *= 2.0;
        a *= 0.5;
    }
    return v;
}

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float t = iTime * 0.3;
    float mouseInfluence = (iMouse.x - 0.5) * 0.5;

    float3 col = mix(float3(0.0, 0.0, 0.05), float3(0.0, 0.02, 0.12), uv.y);

    float star = noise(floor(uv * 200.0));
    if (star > 0.98) {
        col += float3((star - 0.98) * 50.0 * (0.5 + 0.5 * sin(iTime * 3.0 + star * 100.0)));
    }

    for (float layer = 0.0; layer < 3.0; layer++) {
        float yOffset = 0.3 + layer * 0.15 + mouseInfluence * 0.1;
        float wave = uv.x * 3.0 + t + layer * 1.5;
        float auroraY = yOffset + sin(wave) * 0.08 + sin(wave * 1.7 + t * 0.5) * 0.05;
        auroraY += fbm(float2(uv.x * 2.0 + t * 0.3 + layer, t * 0.1)) * 0.1;

        float dist = abs(uv.y - auroraY);
        float intensity = 0.015 / (dist + 0.01);
        intensity *= smoothstep(0.0, 0.3, uv.y) * (1.0 - smoothstep(0.4, 0.9, uv.y));

        float3 auroraColor;
        if (layer < 1.0) {
            auroraColor = float3(0.1, 0.9, 0.4) * intensity * 0.6;
        } else if (layer < 2.0) {
            auroraColor = float3(0.2, 0.6, 0.9) * intensity * 0.5;
        } else {
            auroraColor = float3(0.6, 0.2, 0.9) * intensity * 0.4;
        }
        col += auroraColor;
    }

    float ray = fbm(float2(uv.x * 10.0 + t, uv.y * 0.5 + t * 0.1));
    float curtain = smoothstep(0.3, 0.6, ray) * smoothstep(0.0, 0.3, uv.y) * (1.0 - smoothstep(0.3, 0.8, uv.y));
    col += float3(0.1, 0.7, 0.3) * curtain * 0.15;

    float terrain = fbm(float2(uv.x * 3.0, 0.0)) * 0.08;
    if (uv.y < 0.08 + terrain) {
        col = float3(0.01, 0.01, 0.02);
    }

    half4 bg = iBackground.eval(fragCoord);
    float3 result = bg.rgb + col * 0.6;
    return half4(result, 1.0);
}`

const SHADER_NEON_GRID: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

half4 main(float2 fragCoord) {
    float2 uv = (fragCoord - 0.5 * iResolution) / iResolution.y;
    float2 mouse = (iMouse * iResolution - 0.5 * iResolution) / iResolution.y;
    float t = iTime;

    float3 col = float3(0.0);

    float horizon = 0.3;
    if (uv.y < horizon) {
        float depth = 1.0 / (horizon - uv.y + 0.01);
        float2 gridUv = float2(uv.x * depth, depth - t * 2.0);

        float lineX = abs(fract(gridUv.x) - 0.5);
        float lineY = abs(fract(gridUv.y) - 0.5);
        float grid = min(
            smoothstep(0.48, 0.5, lineX),
            smoothstep(0.48, 0.5, lineY)
        );

        float3 neonColor = float3(0.0, 0.8, 1.0);
        float fade = exp(-depth * 0.05);
        col += neonColor * grid * fade * 2.0;
        col += float3(0.02, 0.0, 0.05) * (1.0 - fade);
    }

    float beamDist = abs(uv.x - mouse.x);
    float beam = 0.01 / (beamDist + 0.005);
    col += float3(1.0, 0.1, 0.4) * beam * 0.5;

    float pulseDist = length(uv - mouse);
    float pulse = sin(pulseDist * 20.0 - t * 8.0) * 0.5 + 0.5;
    pulse *= 1.0 - smoothstep(0.0, 0.5, pulseDist);
    col += float3(0.0, 1.0, 0.8) * pulse * 0.3;

    for (float i = 0.0; i < 4.0; i++) {
        float2 center = float2(
            sin(t * 0.7 + i * 1.57) * 0.5,
            cos(t * 0.5 + i * 2.09) * 0.3 + 0.15
        );
        float r = 0.08 + 0.03 * sin(t + i);
        float dist = length(uv - center);
        float ring = 1.0 - smoothstep(0.0, 0.02, abs(dist - r));
        float3 ringColor;
        if (i < 1.0) ringColor = float3(1.0, 0.2, 0.6);
        else if (i < 2.0) ringColor = float3(0.2, 0.6, 1.0);
        else if (i < 3.0) ringColor = float3(0.0, 1.0, 0.5);
        else ringColor = float3(1.0, 0.8, 0.0);
        col += ringColor * ring * 2.0;
    }

    float scanline = sin(fragCoord.y * 1.5) * 0.03 + 1.0;
    col *= scanline;

    float sunGlow = 0.05 / (abs(uv.y - horizon) + 0.02);
    col += float3(1.0, 0.3, 0.1) * sunGlow * 0.15;

    half4 bg = iBackground.eval(fragCoord);
    float3 result = bg.rgb + col * 0.6;
    return half4(result, 1.0);
}`

const SHADER_FRACTAL: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

half4 main(float2 fragCoord) {
    float2 uv = (fragCoord - 0.5 * iResolution) / iResolution.y;
    float t = iTime * 0.4;
    float2 mouse = (iMouse - 0.5) * 2.0;

    float2 c = float2(
        -0.7 + 0.15 * sin(t * 0.7) + mouse.x * 0.1,
        0.27 + 0.1 * cos(t * 0.5) + mouse.y * 0.1
    );

    float2 z = uv * 2.0;
    float iter = 0.0;
    float maxIter = 80.0;

    for (float i = 0.0; i < 80.0; i++) {
        z = float2(z.x * z.x - z.y * z.y, 2.0 * z.x * z.y) + c;
        if (dot(z, z) > 4.0) break;
        iter++;
    }

    float smooth_iter = iter - log2(log2(dot(z, z))) + 4.0;

    float hue = smooth_iter * 0.02 + t * 0.1;
    float3 col;
    col.r = 0.5 + 0.5 * sin(6.2832 * (hue + 0.0));
    col.g = 0.5 + 0.5 * sin(6.2832 * (hue + 0.33));
    col.b = 0.5 + 0.5 * sin(6.2832 * (hue + 0.67));

    float intensity = iter / maxIter;
    col *= smoothstep(0.0, 0.02, intensity);

    float glow = exp(-intensity * 3.0) * 0.3;
    col += float3(glow * 0.5, glow * 0.7, glow);

    if (iter >= maxIter - 1.0) {
        col = float3(0.0, 0.0, 0.02);
        float edgeDist = length(z);
        col += float3(0.1, 0.05, 0.2) * (1.0 - smoothstep(0.5, 2.0, edgeDist));
    }

    half4 bg = iBackground.eval(fragCoord);
    float3 result = bg.rgb + col * 0.6;
    return half4(result, 1.0);
}`

const SHADER_KALEIDOSCOPE: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

half4 main(float2 fragCoord) {
    float2 uv = (fragCoord - 0.5 * iResolution) / iResolution.y;
    float t = iTime * 0.5;
    float2 mouse = iMouse;

    float angle = atan(uv.y, uv.x);
    float radius = length(uv);

    float segments = 6.0 + floor(mouse.x * 6.0);
    float segAngle = 6.2832 / segments;
    angle = mod(angle, segAngle);
    angle = abs(angle - segAngle * 0.5);

    float2 p = float2(cos(angle), sin(angle)) * radius;

    float3 col = float3(0.0);

    float spiral = sin(radius * 30.0 - t * 3.0 + angle * segments) * 0.5 + 0.5;
    col += float3(0.9, 0.2, 0.6) * spiral * (1.0 - smoothstep(0.0, 0.5, radius));

    float rings = sin(radius * 15.0 - t * 2.0) * 0.5 + 0.5;
    col += float3(0.2, 0.5, 0.9) * rings * (1.0 - smoothstep(0.1, 0.6, radius));

    float petal = 1.0 - smoothstep(0.0, 0.02, abs(radius - 0.15 - 0.05 * sin(angle * 3.0 + t)));
    col += float3(1.0, 0.8, 0.0) * petal * 2.0;

    float diamond = 1.0 - smoothstep(0.0, 0.02, abs(p.x * p.y) * 10.0 - 0.1 * sin(t + radius * 5.0));
    col += float3(0.0, 1.0, 0.7) * diamond * 0.5;

    float centerGem = 1.0 - smoothstep(0.03, 0.08, radius);
    float gemFacet = sin(angle * segments * 2.0 + t) * 0.5 + 0.5;
    col += float3(1.0, 0.9, 0.95) * centerGem * (0.5 + gemFacet * 0.5);

    float outerRing = 1.0 - smoothstep(0.0, 0.02, abs(radius - 0.5));
    col += float3(0.8, 0.4, 1.0) * outerRing;

    col *= 1.0 - smoothstep(0.2, 0.7, radius);

    half4 bg = iBackground.eval(fragCoord);
    float3 result = bg.rgb + col * 0.6;
    return half4(result, 1.0);
}`

const SHADER_FLUID: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;

float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash(i);
    float b = hash(i + float2(1.0, 0.0));
    float c = hash(i + float2(0.0, 1.0));
    float d = hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    float2x2 rot = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    for (int i = 0; i < 5; i++) {
        v += a * noise(p);
        p = rot * p * 2.0;
        a *= 0.5;
    }
    return v;
}

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float2 mouse = iMouse;
    float t = iTime * 0.3;

    float2 q = float2(
        fbm(uv * 3.0 + float2(0.0, 0.0) + t * 0.4),
        fbm(uv * 3.0 + float2(5.2, 1.3) + t * 0.3)
    );

    float mouseDist = length(uv - mouse);
    float mouseInfluence = exp(-mouseDist * 5.0) * 0.5;

    float2 r = float2(
        fbm(uv * 3.0 + 4.0 * q + float2(1.7, 9.2) + t * 0.15 + mouseInfluence),
        fbm(uv * 3.0 + 4.0 * q + float2(8.3, 2.8) + t * 0.2 - mouseInfluence)
    );

    float f = fbm(uv * 3.0 + 4.0 * r);

    float3 col = float3(0.0);
    col = mix(float3(0.1, 0.15, 0.3), float3(0.7, 0.2, 0.3), clamp(f * f * 2.0, 0.0, 1.0));
    col = mix(col, float3(0.0, 0.5, 0.6), clamp(length(q), 0.0, 1.0));
    col = mix(col, float3(1.0, 0.7, 0.2), clamp(length(r.x), 0.0, 1.0));

    col *= 0.6 + 1.4 * f * f;

    float ripple = sin(mouseDist * 30.0 - iTime * 3.0) * exp(-mouseDist * 4.0);
    col += float3(0.2, 0.5, 0.8) * ripple * 0.3;

    float vignette = 1.0 - 0.3 * length(uv - 0.5);
    col *= vignette;

    half4 bg = iBackground.eval(fragCoord);
    float3 result = bg.rgb + col * 0.6;
    return half4(result, 1.0);
}`

// ---------------------------------------------------------------------------
// Shader entry — holds effect + metadata
// ---------------------------------------------------------------------------

class ShaderEntry {
    readonly labelKey: string
    readonly descriptionKey: string
    readonly skslSource: string

    constructor(labelKey: string, descriptionKey: string, skslSource: string) {
        this.labelKey = labelKey
        this.descriptionKey = descriptionKey
        this.skslSource = skslSource
    }
}

function buildShaderGallery(): ShaderEntry[] {
    return [
        new ShaderEntry("shaderNeonPulseGrid",
            "shaderNeonPulseGridDesc",
            SHADER_NEON_GRID),
        new ShaderEntry("shaderAuroraBorealis",
            "shaderAuroraBorealisDesc",
            SHADER_AURORA),
        new ShaderEntry("shaderGravitationalLensing",
            "shaderGravitationalLensingDesc",
            SHADER_GRAVITY),
        new ShaderEntry("shaderFractalFlame",
            "shaderFractalFlameDesc",
            SHADER_FRACTAL),
        new ShaderEntry("shaderKaleidoscope",
            "shaderKaleidoscopeDesc",
            SHADER_KALEIDOSCOPE),
        new ShaderEntry("shaderFluidSimulation",
            "shaderFluidSimulationDesc",
            SHADER_FLUID),
    ]
}

// ---------------------------------------------------------------------------
// UI Components
// ---------------------------------------------------------------------------

@memo
function ShaderCard(entry: ShaderEntry, expanded: boolean, onDoubleClick: () => void): void {
    const effectState = rememberMutableState(ShaderEffect.createShaderEffect(entry.skslSource))
    if (expanded) {
        ShaderSurface(effectState.value, {
            heightPolicy: SizePolicy.Stretched,
            widthPolicy: SizePolicy.Stretched,
            corners: RoundedCorners.dp(5),
            shadow: shadow(4, Color.Black.withAlpha(120), false),
            color: Color.Black,
        }) {
            OnDoubleClick((event: PointerEvent) => {
                onDoubleClick()
            })
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Black.withAlpha(150),
                padding: indents(8, 12, 8, 12),
                corners: RoundedCorners.dp(8, 8, 0, 0),
            }) {
                Text(tr(entry.labelKey), { fontSize: 18, color: Color.White })
                Text(tr(entry.descriptionKey), { fontSize: 11, color: Color.White.withAlpha(180) })
                Text(tr("shaderTouchInfo", [
                    effectState.value.width.toString(),
                    effectState.value.height.toString(),
                    effectState.value.mouseX().toFixed(2),
                    effectState.value.mouseY().toFixed(2)]),
                    { fontSize: 10, color: Color.White.withAlpha(140) })
                Button({
                    text: tr("backToGallery"),
                    buttonView: ButtonViewType.Outlined,
                    buttonCorners: ButtonCornersType.Rounded,
                    buttonSize: ButtonSizeType.Small,
                    color: Color.White.withAlpha(220),
                    foreground: Color.White,
                    onClick: (_event: PointerEvent) => {
                        onDoubleClick()
                    }
                })
                const progress = rememberAnimatedState(() => timeAnimation((time: long): number => {
                    const period = 3000.0
                    const t = (time.toFloat() % period) / period
                    const v = t < 0.5 ? t * 2.0 : (1.0 - t) * 2.0
                    return v * 100.0
                }), true)
                Row({ contentGap: 6, widthPolicy: SizePolicy.Stretched, height: 30, color: Color.Black.withAlpha(150) }) {
                    ProgressBar(progress.value, {
                        height: 4,
                        trackColor: Color.White.withAlpha(40),
                        progressColor: Color.Red.withAlpha(220),
                        corners: RoundedCorners.dp(2),
                    })
                    Text(progress.value.toInt().toString() + "%", {
                        fontSize: 10, color: Color.White.withAlpha(180),
                    })
                }
            }
        }
    } else {
        Container({ height: 220, heightPolicy: SizePolicy.Fixed, widthPolicy: SizePolicy.Stretched }) {
            ShaderSurface(effectState.value, {
                heightPolicy: SizePolicy.Stretched,
                widthPolicy: SizePolicy.Stretched,
                corners: RoundedCorners.dp(5),
                shadow: shadow(4, Color.Black.withAlpha(120), false),
                color: Color.Black,
            }) {
                OnDoubleClick((event: PointerEvent) => {
                    onDoubleClick()
                })
                Column({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Black.withAlpha(200),
                    padding: indents(3, 8, 3, 8),
                    corners: RoundedCorners.dp(0, 0, 5, 0),
                }) {
                    Text(tr(entry.labelKey), { fontSize: 10, color: Color.White.withAlpha(240) })
                    Button({text: tr('expand'), onClick: onDoubleClick })
                }
            }
        }
    }
}

@memo
function ShaderTile(entry: ShaderEntry, idx: int, expandedIndex: MutableState<number>): void {
    if (expandedIndex.value == idx) {
        ShaderCard(entry, true, () => {
            expandedIndex.value = -1
        })
    } else {
        Column({
            contentGap: 2,
            widthPolicy: SizePolicy.Stretched,
        }) {
            ShaderCard(entry, false, () => {
                expandedIndex.value = idx
            })
            Row({
                contentGap: 4,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                Text(tr(entry.labelKey), { fontSize: 10, color: Color.Navy })
            }
        }
    }
}

@memo
export function TabShaderGallery(): void {
    const effects = remember(() => buildShaderGallery())
    const expandedIndex = rememberMutableState<number>(-1)

    Column({
        contentGap: 6,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        if (expandedIndex.value >= 0) {
            const entry = effects[expandedIndex.value.toInt()]
            ShaderTile(entry, expandedIndex.value.toInt(), expandedIndex)
        } else {
            Title("shaderEffectsGallery")
            Title3("shaderEffectsGalleryHint")

            RepeatByArray([0, 1, 2],
                (row: int) => row,
                (row: int) => {
                    Row({ contentGap: 6 }) {
                        RepeatByArray([0, 1],
                            (col: int) => row * 2 + col,
                            (col: int) => {
                                const idx = row * 2 + col
                                ShaderTile(effects[idx], idx, expandedIndex)
                            })
                    }
                })
        }
    }
}
