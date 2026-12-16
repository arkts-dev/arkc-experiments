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

import { ShaderUniformDecl } from "./behaviors"

/** A named effect that contributes calculation + compositing code */
export interface AvatarEffect {
    readonly name: string
    readonly compositingOrder: number
    /** SKSL calculation code (before compositing) */
    readonly calcCode: string
    /** SKSL compositing code */
    readonly compositingCode: string
    // @SuppressWarnings("optional-interface-property")
    readonly requiredUniforms?: ShaderUniformDecl[]
    // @SuppressWarnings("optional-interface-property")
    readonly usesState?: boolean
}

/** 6 particles orbiting the head */
export const ParticleOrbit: AvatarEffect = {
    name: "particle_orbit",
    compositingOrder: 65,
    calcCode: `\
    // === ORBITING PARTICLES ===
    float particles = 0.0;
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float ang = t * (0.8 + fi * 0.15) + fi * 1.047;
        float rad = 0.135 + sin(t * 1.3 + fi * 1.8) * 0.01;
        float2 pp = hp + vec2(cos(ang), sin(ang)) * rad;
        float d = length(sp - pp);
        particles += exp(-d * 180.0) * 0.5;
    }
`,
    compositingCode: `\
    // Orbiting particles
    col += particleC * particles;
`,
}

/** Reflection glow below avatar */
export const GroundGlow: AvatarEffect = {
    name: "ground_glow",
    compositingOrder: 10,
    usesState: true,
    calcCode: `\
    // === GROUND GLOW ===
    float gGlow = exp(-abs(p.y - base.y + 0.175) * 25.0) *
                  exp(-(p.x - base.x) * (p.x - base.x) * 40.0) * 0.12;
`,
    compositingCode: `\
    // Ground reflection
    col += mix(vec3(0.08, 0.15, 0.35), vec3(0.05, 0.2, 0.08), st) * gGlow;
`,
}

/** Outer glow around the head */
export const HeadGlow: AvatarEffect = {
    name: "head_glow",
    compositingOrder: 70,
    calcCode: "",
    compositingCode: `\
    // Head outer glow
    col += glowC * exp(-head * 4.0) * 0.5;
`,
}

/** Spinning arc progress indicator around the avatar */
export const ProgressRing: AvatarEffect = {
    name: "progress_ring",
    compositingOrder: 75,
    requiredUniforms: [{ type: "float", name: "iProgress" }],
    calcCode: `\
    // === PROGRESS RING ===
    float ringR = 0.44;
    float ringW = 0.018;
    float dCenter = length(p);
    float ringMask = smoothstep(ringW, 0.0, abs(dCenter - ringR));
    float progAngle = atan(p.x, p.y);
    float isSpinning = 1.0 - step(-0.5, iProgress);
    float sweepAngle = mod(t * 2.5, 6.28318530);
    float pixelAngle = mod(progAngle, 6.28318530);
    float behind = mod(sweepAngle - pixelAngle + 6.28318530, 6.28318530);
    float progMask = (1.0 - smoothstep(0.0, 1.5, behind)) * isSpinning;
    vec3 progCol = vec3(0.2, 0.9, 0.35);
`,
    compositingCode: `\
    // Progress ring
    col = mix(col, progCol, ringMask * progMask);
    col += progCol * exp(-abs(dCenter - ringR) * 40.0) * progMask * 0.15;
`,
}
