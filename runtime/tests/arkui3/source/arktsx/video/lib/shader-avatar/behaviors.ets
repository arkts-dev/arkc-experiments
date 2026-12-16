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

export interface ShaderUniformDecl {
    readonly type: string
    readonly name: string
}

/**
 * Animation behavior for a shader avatar.
 * Provides SKSL code fragments for base motion and arm movement.
 */
export interface AvatarBehavior {
    readonly name: string
    readonly usesState: boolean
    /** SKSL code computing moveX, bob, base, lean, zBreath, relP, perspScale, sp */
    readonly motionCode: string
    /** SKSL code computing leftAngle */
    readonly leftArmCode: string
    /** SKSL code computing rightAngle */
    readonly rightArmCode: string
    // @SuppressWarnings("optional-interface-property")
    readonly requiredUniforms?: ShaderUniformDecl[]
}

/** State-dependent motion: gentle idle <-> energetic playing */
export const IDLE_PLAYING: AvatarBehavior = {
    name: "idle_playing",
    usesState: true,
    motionCode: `\
    // Constant frequencies — never change with state, avoids phase discontinuities.
    // Sway/lean are disabled while mirroring (hMirror): they drown the mirrored
    // head motion; the breathing bob stays so the avatar still feels alive.
    float moveX = sin(t * 0.5) * (0.03 + st * 0.04) * (1.0 - hMirror);
    float bob = sin(t * 1.0) * (0.008 + st * 0.012);
    float2 base = float2(moveX, bob);
    float lean = sin(t * 0.333) * (0.04 + st * 0.05) * (1.0 - hMirror);
    float zBreath = 1.0 + sin(t * 1.0) * 0.018;
    float2 relP = p - base;
    float perspScale = (1.0 + relP.y * lean * 2.0) * zBreath;
    float2 sp = base + float2(relP.x * perspScale + lean * max(relP.y, 0.0) * 0.5, relP.y * perspScale);
`,
    leftArmCode: `\
    float leftAngle = mix(-0.3, -1.8, hu);
`,
    rightArmCode: `\
    float rightWave = sin(t * 1.5) * (0.08 + st * 0.15);
    float rightAngle = mix(rightWave + 0.3, 1.8, hu);
`,
}

/** Simple fixed motion, no state uniform needed */
export const IDLE_SIMPLE: AvatarBehavior = {
    name: "idle_simple",
    usesState: false,
    motionCode: `\
    float moveX = sin(t * 0.4) * 0.1;
    float bob = sin(t * 1.8) * 0.025;
    float2 base = float2(moveX, bob);
    float lean = sin(t * 0.7) * 0.18;
    float zBreath = 1.0 + sin(t * 1.1) * 0.03;
    float2 relP = p - base;
    float perspScale = (1.0 + relP.y * lean * 2.0) * zBreath;
    float2 sp = base + float2(relP.x * perspScale + lean * max(relP.y, 0.0) * 0.5, relP.y * perspScale);
`,
    leftArmCode: `\
    float leftAngle = mix(-0.3, -3.0, hu);
`,
    rightArmCode: `\
    float rightAngle = mix(sin(t * 3.5) * 0.5 + 0.7, 3.0, hu);
`,
}

/** Attentive listening posture: slight lean forward, minimal sway, steady */
export const LISTENING: AvatarBehavior = {
    name: "listening",
    usesState: false,
    motionCode: `\
    float moveX = sin(t * 0.3) * 0.015;
    float bob = sin(t * 0.8) * 0.005;
    float2 base = float2(moveX, bob);
    float lean = 0.02 + sin(t * 0.5) * 0.01;
    float zBreath = 1.0 + sin(t * 0.8) * 0.01;
    float2 relP = p - base;
    float perspScale = (1.0 + relP.y * lean * 2.0) * zBreath;
    float2 sp = base + float2(relP.x * perspScale + lean * max(relP.y, 0.0) * 0.5, relP.y * perspScale);
`,
    leftArmCode: `\
    float leftAngle = -0.4 + sin(t * 0.6) * 0.05;
`,
    rightArmCode: `\
    float rightAngle = 0.4 + sin(t * 0.6 + 1.0) * 0.05;
`,
}

/** Thinking pose: slower movements, slight head tilt, inward focus */
export const THINKING: AvatarBehavior = {
    name: "thinking",
    usesState: false,
    motionCode: `\
    float moveX = sin(t * 0.25) * 0.02;
    float bob = sin(t * 0.6) * 0.008;
    float2 base = float2(moveX, bob);
    float lean = sin(t * 0.3) * 0.03 + 0.02;
    float zBreath = 1.0 + sin(t * 0.7) * 0.012;
    float2 relP = p - base;
    float perspScale = (1.0 + relP.y * lean * 2.0) * zBreath;
    float2 sp = base + float2(relP.x * perspScale + lean * max(relP.y, 0.0) * 0.5, relP.y * perspScale);
`,
    leftArmCode: `\
    float leftAngle = -0.8 + sin(t * 0.4) * 0.03;
`,
    rightArmCode: `\
    float rightAngle = 0.2 + sin(t * 0.3) * 0.04;
`,
}

/** Speaking: animated, expressive, hands move with emphasis */
export const SPEAKING: AvatarBehavior = {
    name: "speaking",
    usesState: true,
    motionCode: `\
    float moveX = sin(t * 0.6) * (0.02 + st * 0.03);
    float bob = sin(t * 1.2) * (0.006 + st * 0.01);
    float2 base = float2(moveX, bob);
    float lean = sin(t * 0.5) * (0.03 + st * 0.04);
    float zBreath = 1.0 + sin(t * 1.0) * 0.015;
    float2 relP = p - base;
    float perspScale = (1.0 + relP.y * lean * 2.0) * zBreath;
    float2 sp = base + float2(relP.x * perspScale + lean * max(relP.y, 0.0) * 0.5, relP.y * perspScale);
`,
    leftArmCode: `\
    float leftAngle = -0.4 + sin(t * 2.0) * 0.3 * st;
`,
    rightArmCode: `\
    float rightAngle = 0.4 + sin(t * 2.5 + 0.5) * 0.35 * st;
`,
}

export function getBehaviorByName(name: string): AvatarBehavior | undefined {
    if (name === "idle_playing") return IDLE_PLAYING
    if (name === "idle_simple") return IDLE_SIMPLE
    if (name === "listening") return LISTENING
    if (name === "thinking") return THINKING
    if (name === "speaking") return SPEAKING
    return undefined
}
