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

/** A named body part contributing SDF + compositing code */
export interface AvatarPart {
    readonly name: string
    /** SDF declaration order (lower = earlier) */
    readonly sortOrder: number
    /** Compositing paint order (lower = further back) */
    readonly compositingOrder: number
    /** SKSL for SDF declarations and lighting calculations */
    readonly sdfCode: string
    /** SKSL for mix()/glow compositing lines */
    readonly compositingCode: string
    // @SuppressWarnings("optional-interface-property")
    readonly requiredUniforms?: ShaderUniformDecl[]
    // @SuppressWarnings("optional-interface-property")
    readonly usesState?: boolean
}

/** Deep-space background: opaque black fill + two star layers with
 *  diffraction spikes. Paints first (lowest compositingOrder) and sets
 *  cov = 1.0, so the avatar is fully opaque. Skip this part for a
 *  transparent background (alpha = accumulated coverage of the other parts). */
export const SpaceBackground: AvatarPart = {
    name: "space_background",
    sortOrder: 1,
    compositingOrder: 1,
    sdfCode: "",
    compositingCode: `\
    // Background - deep space (opaque black fill)
    col = vec3(0.01, 0.01, 0.04);
    cov = 1.0;

    // Stars layer 1 - many small dim
    float2 g1 = floor(uv * 120.0);
    float2 f1 = fract(uv * 120.0) - 0.5;
    float s1 = hash21(g1);
    float d1 = length(f1);
    float sz1 = 0.05 + s1 * 0.08;
    float b1 = smoothstep(sz1, 0.0, d1) * step(0.82, s1);
    float tw1 = 0.5 + 0.5 * sin(t * 2.5 + s1 * 40.0);
    vec3 sc1 = mix(vec3(0.6, 0.7, 1.0), vec3(1.0, 0.95, 0.8), hash21(g1 + 7.3));
    col += b1 * tw1 * sc1 * 0.3;

    // Stars layer 2 - fewer bright with spikes
    float2 g2 = floor(uv * 40.0);
    float2 f2 = fract(uv * 40.0) - 0.5;
    float s2 = hash21(g2 + 50.0);
    float d2 = length(f2);
    float sz2 = 0.08 + s2 * 0.18;
    float b2 = smoothstep(sz2, 0.0, d2) * step(0.88, s2);
    float tw2 = 0.6 + 0.4 * sin(t * 1.8 + s2 * 30.0);
    vec3 sc2 = mix(vec3(0.5, 0.6, 1.0), vec3(1.0, 0.85, 0.6), hash21(g2 + 3.7));
    col += b2 * tw2 * sc2 * 0.5;
    // Diffraction spikes on brightest
    float spk = (exp(-abs(f2.x) * 30.0) + exp(-abs(f2.y) * 30.0)) * step(0.94, s2);
    col += spk * tw2 * sc2 * 0.12;
`,
}

/** Circular head — sphere, looks correct from any angle.
 *  Defines hp (unprojected) and hpP (projected) for downstream parts. */
export const HeadCircle: AvatarPart = {
    name: "head_circle",
    sortOrder: 10,
    compositingOrder: 40,
    sdfCode: `\
    // === HEAD (CIRCLE) ===
    // The head MASS carries the turn: 60% of the yaw slide and pitch drop
    // move the silhouette itself (features ride hpP and add the rest as
    // parallax). Without this the outline stays frozen and a nod reads as
    // features sagging inside a static circle.
    float2 hp = base + float2(lean * 0.12 + sin(t * 6.0) * act * 0.015 + hox + hYawSlide * 0.6, 0.205 + act * act * 0.1 + hoy - hPitchDrop * 0.6);
    float2 hpP = strProj(smltProj(hp, smltPivot, smltCosVal), strPivot, strCosVal);
    float headR = 0.13;
    // Head silhouette squashes with the mirrored turn: yaw narrows, pitch
    // flattens (hsq = 1.0 when head motion is disabled — legacy round head).
    float2 hsq = float2(hYawSquash, hPitchSquash);
    float head = sdCircle((sp - hpP) * hsq, headR);
    float2 hd = (sp - hpP) * hsq / headR;
    float hdLen2 = dot(hd, hd);
    float headDepth = sqrt(max(1.0 - hdLen2, 0.0));
    float3 headN = normalize(float3(hd, headDepth));
    float headDiff = max(dot(headN, lightDir), 0.0);
    float headSpec = pow(max(dot(headN, halfVec), 0.0), 32.0);
    float headRim = pow(max(1.0 - headDepth, 0.0), 3.0);
    vec3 headBase = mix(headC1, headC2, smoothstep(-0.1, 0.1, sp.y - hpP.y));
    vec3 headCol = headBase * (0.3 + 0.7 * headDiff) + vec3(0.9, 0.95, 1.0) * headSpec * 0.5;
    float inHead = smoothstep(0.005, -0.003, head);
`,
    compositingCode: `\
    // Head + rim light
    col = mix(col, headCol, smoothstep(0.004, 0.0, head));
    col += glowC * headRim * smoothstep(0.005, -0.003, head) * 0.4;
`,
}

/** Dark reflective visor band across the face — fades when viewed from behind/side */
export const VisorBand: AvatarPart = {
    name: "visor_band",
    sortOrder: 15,
    compositingOrder: 45,
    sdfCode: `\
    // === VISOR ===
    float2 vp = strProj(smltProj(hp + float2(0.0, 0.008), smltPivot, smltCosVal), strPivot, strCosVal);
    float visor = sdRoundBox(sp - vp, float2(0.072, 0.018), 0.006);
    float visorMask = smoothstep(0.003, 0.0, visor) * faceVis * faceVisStr;
`,
    compositingCode: `\
    // Visor (dark reflective band)
    vec3 visorCol = vec3(0.02, 0.04, 0.12) + vec3(0.08, 0.12, 0.2) * headSpec;
    col = mix(col, visorCol, visorMask * inHead);
`,
}

/** Dot eyes with occasional blink animation — fades when viewed from behind/side */
export const EyesDot: AvatarPart = {
    name: "eyes_dot",
    sortOrder: 20,
    compositingOrder: 50,
    sdfCode: `\
    // === EYES (with occasional blink + rhythmic action blink) ===
    float naturalBlink = 1.0 - step(0.97, sin(t * 0.5)) * 0.8;
    float actionBlink = 0.5 + 0.5 * cos(act * t * 10.0);
    float blink = mix(naturalBlink, actionBlink, min(act * 2.0, 1.0));
    float eyeSize = 0.013 * blink;
    float eL = sdCircle(sp - hpP - float2(-0.028, 0.01), eyeSize);
    float eR = sdCircle(sp - hpP - float2(0.028, 0.01), eyeSize);
    float eyes = min(eL, eR);
`,
    compositingCode: `\
    // Eyes (glow)
    col = mix(col, eyeC, smoothstep(0.003, 0.0, eyes) * inHead * faceVis * faceVisStr);
    col += eyeC * (exp(-eL * 35.0) + exp(-eR * 35.0)) * 0.3 * faceVis * faceVisStr;
`,
}

export const EyeGazeUniforms: ShaderUniformDecl[] = [
    { type: "float", name: "iGazeX" },
    { type: "float", name: "iGazeY" },
    { type: "float", name: "iEyeOpenness" },
    { type: "float", name: "iTearAmount" },
]

/** Gaze-capable eyes with pupil tracking, openness control, and tears */
export const EyesGaze: AvatarPart = {
    name: "eyes_gaze",
    sortOrder: 20,
    compositingOrder: 50,
    requiredUniforms: EyeGazeUniforms,
    sdfCode: `\
    // === EYES (gaze-capable, with blink + openness + tears) ===
    // While mirroring, the user's own blinks drive openness — the periodic
    // fake blink would fight them (hMirror = 0 keeps the legacy behavior).
    float naturalBlink = mix(1.0 - step(0.97, sin(t * 0.5)) * 0.8, 1.0, hMirror);
    float actionBlink = 0.5 + 0.5 * cos(act * t * 10.0);
    float blink = mix(naturalBlink, actionBlink, min(act * 2.0, 1.0));
    // Per-eye openness (eoL/eoR fall back to the combined eo when head motion
    // is off); mirroring drops the legacy 0.3 openness floor so a blink fully
    // closes and a wink closes exactly one eye.
    float openLegacyL = mix(0.3, 1.0, eoL);
    float openFactorL = mix(openLegacyL, eoL, hMirror);
    float eyeSizeL = 0.018 * blink * openFactorL;
    float openLegacyR = mix(0.3, 1.0, eoR);
    float openFactorR = mix(openLegacyR, eoR, hMirror);
    float eyeSizeR = 0.018 * blink * openFactorR;
    float2 gazeOff = float2(iGazeX * 0.013, iGazeY * 0.008);
    // 2.5D head turn: eye offsets compress and slide with yaw/pitch
    // (identity when head motion is disabled); pupils ride the eye centers
    float2 eOffL = float2(-0.04, 0.015) + gazeOff;
    float2 eOffR = float2(0.04, 0.015) + gazeOff;
    float2 eLC = hpP + float2(eOffL.x * hYawCos + hYawSlide * 0.6, eOffL.y * hPitchCos - hPitchDrop * 0.5);
    float2 eRC = hpP + float2(eOffR.x * hYawCos + hYawSlide * 0.6, eOffR.y * hPitchCos - hPitchDrop * 0.5);
    float eL = sdCircle(sp - eLC, eyeSizeL);
    float eR = sdCircle(sp - eRC, eyeSizeR);
    float eyes = min(eL, eR);
    float pupilSizeL = eyeSizeL * 0.55;
    float pupilSizeR = eyeSizeR * 0.55;
    float2 pupilOff = float2(iGazeX * 0.011, iGazeY * 0.007);
    float pupilL = sdCircle(sp - (eLC + pupilOff), pupilSizeL);
    float pupilR = sdCircle(sp - (eRC + pupilOff), pupilSizeR);
    // Tear drops — elongated drops below each eye
    float tearAmt = iTearAmount;
    float2 tearLTop = eLC + float2(0.0, -eyeSizeL * 0.6);
    float2 tearLBot = tearLTop + float2(0.0, -0.025 * tearAmt);
    float tearL = sdCapsule(sp, tearLTop, tearLBot, 0.005 * tearAmt);
    float tearLTip = sdCircle(sp - tearLBot, 0.006 * tearAmt);
    float2 tearRTop = eRC + float2(0.0, -eyeSizeR * 0.6);
    float2 tearRBot = tearRTop + float2(0.0, -0.025 * tearAmt);
    float tearR = sdCapsule(sp, tearRTop, tearRBot, 0.005 * tearAmt);
    float tearRTip = sdCircle(sp - tearRBot, 0.006 * tearAmt);
`,
    compositingCode: `\
    // Eyes (glow + pupil)
    col = mix(col, eyeC, smoothstep(0.003, 0.0, eyes) * inHead * faceVis * faceVisStr);
    col += eyeC * (exp(-eL * 35.0) + exp(-eR * 35.0)) * 0.3 * faceVis * faceVisStr;
    // Pupils (darker core)
    col = mix(col, vec3(0.02, 0.02, 0.04), smoothstep(0.002, 0.0, pupilL) * inHead * faceVis * faceVisStr);
    col = mix(col, vec3(0.02, 0.02, 0.04), smoothstep(0.002, 0.0, pupilR) * inHead * faceVis * faceVisStr);
    // Tears
    vec3 tearCol = vec3(0.5, 0.7, 1.0);
    col = mix(col, tearCol, smoothstep(0.003, 0.0, tearL) * tearAmt * faceVis * faceVisStr);
    col = mix(col, tearCol, smoothstep(0.003, 0.0, tearR) * tearAmt * faceVis * faceVisStr);
    col = mix(col, tearCol, smoothstep(0.003, 0.0, tearLTip) * tearAmt * faceVis * faceVisStr);
    col = mix(col, tearCol, smoothstep(0.003, 0.0, tearRTip) * tearAmt * faceVis * faceVisStr);
    col += tearCol * (exp(-tearL * 50.0) + exp(-tearR * 50.0)) * 0.3 * tearAmt * faceVis * faceVisStr;
`,
}

/** Nose / sensor dot between the eyes. Because it protrudes from the face
 *  plane, it rides FURTHER than the eyes/mouth during a head turn (1.7x the
 *  feature slide) — the parallax cue that makes the 2.5D turn read as depth. */
export const NoseDot: AvatarPart = {
    name: "nose_dot",
    sortOrder: 21,
    compositingOrder: 52,
    sdfCode: `\
    // === NOSE (parallax: rides ahead of the face plane) ===
    float2 nOff = float2(hYawSlide * 0.85, -0.012 * hPitchCos - hPitchDrop * 0.75);
    float2 nC = hpP + nOff;
    float nose = sdRoundBox(sp - nC, float2(0.0045, 0.007), 0.003);
`,
    compositingCode: `\
    // Nose (subtle darker sensor dot)
    col = mix(col, mix(headC1, headC2, 0.5) * 0.55, smoothstep(0.0015, 0.0, nose) * inHead * faceVis * faceVisStr);
`,
}

/** Capsule torso — volume-preserving 3D stretch (wider + shorter). */
export const BodyRound: AvatarPart = {
    name: "body_round",
    sortOrder: 30,
    compositingOrder: 20,
    sdfCode: `\
    // === BODY (3D CAPSULE, volume-preserving stretch) ===
    float2 bp = base + float2(lean * 0.04, -0.06);
    float bodyHW = 0.055 / strStretch;
    float bodyHH = 0.085 * strStretch;
    float2 bpP = strProj(smltProj(bp, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 bodyBotP = strProj(smltProj(bp + float2(0.0, -bodyHH), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 bodyTopP = strProj(smltProj(bp + float2(0.0, bodyHH), smltPivot, smltCosVal), strPivot, strCosVal);
    float3 bodyN;
    float body = sdCapsuleNormal(sp, bodyBotP, bodyTopP, bodyHW, bodyN);
    float bodyDepth = bodyN.z;
    float bodyDiff = max(dot(bodyN, lightDir), 0.0);
    float bodyRim = pow(max(1.0 - bodyDepth, 0.0), 3.0);
    vec3 bodyBase = mix(bodyC1, bodyC2, smoothstep(-bodyHH, bodyHH, sp.y - bpP.y));
    vec3 bodyCol = bodyBase * (0.3 + 0.7 * bodyDiff);
    vec3 armCol = bodyBase * 1.1 * (0.35 + 0.65 * bodyDiff);
`,
    compositingCode: `\
    // Body + rim light
    col = mix(col, bodyCol, smoothstep(0.004, 0.0, body));
    col += glowC * bodyRim * smoothstep(0.005, -0.003, body);
`,
}

/** Pulsing core light on chest — fades when viewed from behind/side */
export const ChestCore: AvatarPart = {
    name: "chest_core",
    sortOrder: 35,
    compositingOrder: 55,
    sdfCode: `\
    // === CHEST CORE ===
    // Small inset indicator light mid-chest, not a ball: sitting at the neck
    // seam it read as a glowing tip on the collar (a "third hand" next to the
    // two ball-ended arms), so it moved down to bp-0.02, clear of the neck.
    float2 cpP = strProj(smltProj(bp + float2(0.0, -0.02), smltPivot, smltCosVal), strPivot, strCosVal);
    float core = sdCircle(sp - cpP, 0.008);
    float coreGlow = exp(-core * 45.0);
    float corePulse = 0.7 + 0.3 * sin(t * 2.0);
`,
    compositingCode: `\
    // Chest core
    float inBody = smoothstep(0.005, -0.002, body);
    vec3 coreCol = accentC * corePulse;
    col = mix(col, coreCol, smoothstep(0.003, 0.0, core) * inBody * faceVis * faceVisStr);
    col += coreCol * coreGlow * 0.18 * faceVis * faceVisStr;
`,
}

/** Connecting piece between head and body — 3D capsule with projection */
export const Neck: AvatarPart = {
    name: "neck",
    sortOrder: 40,
    compositingOrder: 25,
    sdfCode: `\
    // === NECK (3D CAPSULE) ===
    // A short pedestal bridging torso and raised head: the bottom anchor sits
    // just inside the torso cap (top edge +0.025) and the top just inside the
    // head (bottom edge ~0.075 at the raised 0.205 center). The old deep
    // anchors (-0.03..0.06) buried the capsule 0.055 into the torso, where its
    // brighter paint read as a block misplaced inside the chest rather than a
    // neck — and left no visible span at all.
    float2 neckBase = base + float2(lean * 0.07, 0.0);
    float2 neckBotP = strProj(smltProj(neckBase, smltPivot, smltCosVal), strPivot, strCosVal);
    // Top endpoint follows the mirrored head mass (offset + yaw slide + pitch
    // drop, slightly under-paced) so the head never detaches or rides past
    // the neck during turns and nods
    float2 neckTopP = strProj(smltProj(neckBase + float2(hox * 0.6 + hYawSlide * 0.5, 0.09 + hoy * 0.6 - hPitchDrop * 0.5), smltPivot, smltCosVal), strPivot, strCosVal);
    // Collar width: clearly wider than the 0.016 arms (never reads as a third
    // limb) yet well inside the 0.055 torso half-width.
    float neck = sdCapsule(sp, neckBotP, neckTopP, 0.028);
`,
    compositingCode: `\
    // Neck
    col = mix(col, bodyCol * 1.05, smoothstep(0.004, 0.0, neck));
`,
}

/** Standard arms with per-part 3D projection.
 *  Requires behavior leftArmCode/rightArmCode to set leftAngle/rightAngle. */
export const ArmsSimple: AvatarPart = {
    name: "arms_simple",
    sortOrder: 45,
    compositingOrder: 30,
    usesState: false,
    sdfCode: `\
    // === LEFT ARM (3D CAPSULE) ===
    // Shoulders sit wide and high (outside the 0.055-half-width torso) and
    // hands are sized to the 0.016 arm — at the old ±0.065 pivots the big
    // 0.026 hands overlapped the torso silhouette and read as dangling legs.
    float2 lPivot = base + float2(-0.078, 0.012);
    float2 lEnd = lPivot + rot(float2(0.0, -0.085), leftAngle);
    float2 lPivotP = strProj(smltProj(lPivot, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 lEndP = strProj(smltProj(lEnd, smltPivot, smltCosVal), strPivot, strCosVal);
    float armL = sdCapsule(sp, lPivotP, lEndP, 0.016 * strStretch);
    float2 handLPos = lEndP;
    float handL = sdCircle(sp - handLPos, 0.017);
    float handLGlow = exp(-sdCircle(sp - handLPos, 0.03) * 14.0);

    // === RIGHT ARM (3D CAPSULE) ===
    float2 rPivot = base + float2(0.078, 0.012);
    float2 rEnd = rPivot + rot(float2(0.0, -0.085), rightAngle);
    float2 rPivotP = strProj(smltProj(rPivot, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 rEndP = strProj(smltProj(rEnd, smltPivot, smltCosVal), strPivot, strCosVal);
    float armR = sdCapsule(sp, rPivotP, rEndP, 0.016 * strStretch);
    float2 handRPos = rEndP;
    float handR = sdCircle(sp - handRPos, 0.017);
    float handRGlow = exp(-sdCircle(sp - handRPos, 0.03) * 14.0);
`,
    compositingCode: `\
    // Arms
    col = mix(col, armCol, smoothstep(0.004, 0.0, armL));
    col = mix(col, armCol, smoothstep(0.004, 0.0, armR));
    // Hands
    col = mix(col, handC, smoothstep(0.004, 0.0, handL));
    col = mix(col, handC, smoothstep(0.004, 0.0, handR));
    col += mix(vec3(0.2, 0.5, 1.0), vec3(0.2, 0.7, 0.2), st) * handLGlow * 0.5;
    col += mix(vec3(0.2, 0.5, 1.0), vec3(0.2, 0.7, 0.2), st) * handRGlow * 0.5;
    cov = max(cov, smoothstep(0.004, 0.0, min(min(armL, armR), min(handL, handR))));
`,
}

/** Ball antenna with pulse — projects stem as capsule */
export const AntennaBall: AvatarPart = {
    name: "antenna_ball",
    sortOrder: 55,
    compositingOrder: 60,
    sdfCode: `\
    // === ANTENNA ===
    // Rises from the head's top edge, ball above the silhouette. hTop tracks
    // the pitch squash so a nod keeps the stem planted on the flattening
    // dome (the old anchors — stem from head center, ball at +0.105 inside
    // the 0.13-radius head — drew the stem through the middle of the face
    // and left the ball on the forehead).
    float hTop = headR / hPitchSquash;
    float2 ap = hp + float2(0.0, hTop + 0.034);
    float2 apP = strProj(smltProj(ap, smltPivot, smltCosVal), strPivot, strCosVal);
    float antenna = sdCircle(sp - apP, 0.007 + sin(t * 4.0) * 0.002);
    float2 stemBotP = strProj(smltProj(hp + float2(0.0, hTop - 0.01), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 stemTopP = strProj(smltProj(hp + float2(0.0, hTop + 0.028), smltPivot, smltCosVal), strPivot, strCosVal);
    float stem = sdCapsule(sp, stemBotP, stemTopP, 0.003);
`,
    compositingCode: `\
    // Antenna
    col = mix(col, headCol * 1.2, smoothstep(0.003, 0.0, stem));
    col = mix(col, mix(vec3(0.6, 0.85, 1.0), vec3(0.5, 1.0, 0.5), st), smoothstep(0.003, 0.0, antenna));
    col += particleC * exp(-antenna * 50.0) * 0.6;
`,
}

/** Square head with rounded corners — projected position, sphere normals */
export const HeadSquare: AvatarPart = {
    name: "head_square",
    sortOrder: 10,
    compositingOrder: 40,
    sdfCode: `\
    // === HEAD (SQUARE) ===
    float2 hp = base + float2(lean * 0.12 + sin(t * 5.5) * act * 0.015, 0.1 + act * act * 0.1);
    float2 hpP = strProj(smltProj(hp, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 headHalf = float2(0.085, 0.078);
    float head = sdRoundBox(sp - hpP, headHalf, 0.015);
    float2 hd = (sp - hpP) / max(headHalf, float2(0.001));
    float hdLen2 = min(dot(hd, hd), 1.0);
    float headDepth = sqrt(max(1.0 - hdLen2, 0.0));
    float3 headN = normalize(float3(hd, headDepth));
    float headDiff = max(dot(headN, lightDir), 0.0);
    float headSpec = pow(max(dot(headN, halfVec), 0.0), 32.0);
    float headRim = pow(max(1.0 - headDepth, 0.0), 3.0);
    vec3 headBase = mix(headC1, headC2, smoothstep(-0.1, 0.1, sp.y - hpP.y));
    vec3 headCol = headBase * (0.3 + 0.7 * headDiff) + vec3(0.9, 0.95, 1.0) * headSpec * 0.5;
    float inHead = smoothstep(0.005, -0.003, head);
`,
    compositingCode: `\
    // Head + rim light
    col = mix(col, headCol, smoothstep(0.004, 0.0, head));
    col += glowC * headRim * smoothstep(0.005, -0.003, head) * 0.4;
`,
}

/** Diamond/angular head shape — projected position */
export const HeadDiamond: AvatarPart = {
    name: "head_diamond",
    sortOrder: 10,
    compositingOrder: 40,
    sdfCode: `\
    // === HEAD (DIAMOND) ===
    float2 hp = base + float2(lean * 0.12 + sin(t * 7.0) * act * 0.015, 0.1 + act * act * 0.12);
    float2 hpP = strProj(smltProj(hp, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 dp = sp - hpP;
    float2 dpRot = rot(dp, 0.785398);
    float head = sdRoundBox(dpRot, float2(0.065, 0.065), 0.01);
    float headR_local = 0.09;
    float2 hd = dp / headR_local;
    float hdLen2 = min(dot(hd, hd), 1.0);
    float headDepth = sqrt(max(1.0 - hdLen2, 0.0));
    float3 headN = normalize(float3(hd, headDepth));
    float headDiff = max(dot(headN, lightDir), 0.0);
    float headSpec = pow(max(dot(headN, halfVec), 0.0), 32.0);
    float headRim = pow(max(1.0 - headDepth, 0.0), 3.0);
    vec3 headBase = mix(headC1, headC2, smoothstep(-0.1, 0.1, sp.y - hpP.y));
    vec3 headCol = headBase * (0.3 + 0.7 * headDiff) + vec3(0.9, 0.95, 1.0) * headSpec * 0.5;
    float inHead = smoothstep(0.005, -0.003, head);
`,
    compositingCode: `\
    // Head + rim light
    col = mix(col, headCol, smoothstep(0.004, 0.0, head));
    col += glowC * headRim * smoothstep(0.005, -0.003, head) * 0.4;
`,
}

/** Single horizontal glowing visor eye — fades when viewed from behind/side */
export const EyesVisorGlow: AvatarPart = {
    name: "eyes_visor_glow",
    sortOrder: 20,
    compositingOrder: 50,
    sdfCode: `\
    // === EYE (SINGLE VISOR GLOW) ===
    float eyePulse = 0.5 + 0.5 * cos(act * t * 10.0);
    float eyeAct = 1.0 - act * 0.8 * eyePulse;
    float eyeVisor = sdRoundBox(sp - hpP - float2(0.0, 0.0), float2(0.05 * eyeAct, 0.012 * eyeAct), 0.004);
    float eyeVisorMask = smoothstep(0.003, 0.0, eyeVisor);
    float eyeVisorGlow = exp(-eyeVisor * 30.0);
`,
    compositingCode: `\
    // Single eye visor glow
    col = mix(col, eyeC * 1.2, eyeVisorMask * inHead * faceVis * faceVisStr);
    col += eyeC * eyeVisorGlow * 0.4 * faceVis * faceVisStr;
`,
}

/** Slim/wiry body with per-part 3D projection */
export const BodySlim: AvatarPart = {
    name: "body_slim",
    sortOrder: 30,
    compositingOrder: 20,
    sdfCode: `\
    // === BODY (SLIM 3D CAPSULE, volume-preserving stretch) ===
    float2 bp = base + float2(lean * 0.04, -0.06);
    float bodyHW = 0.035 / strStretch;
    float bodyHH = 0.09 * strStretch;
    float2 bpP = strProj(smltProj(bp, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 bodyBotP = strProj(smltProj(bp + float2(0.0, -bodyHH), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 bodyTopP = strProj(smltProj(bp + float2(0.0, bodyHH), smltPivot, smltCosVal), strPivot, strCosVal);
    float3 bodyN;
    float body = sdCapsuleNormal(sp, bodyBotP, bodyTopP, bodyHW, bodyN);
    float bodyDepth = bodyN.z;
    float bodyDiff = max(dot(bodyN, lightDir), 0.0);
    float bodyRim = pow(max(1.0 - bodyDepth, 0.0), 3.0);
    vec3 bodyBase = mix(bodyC1, bodyC2, smoothstep(-bodyHH, bodyHH, sp.y - bpP.y));
    vec3 bodyCol = bodyBase * (0.3 + 0.7 * bodyDiff);
    vec3 armCol = bodyBase * 1.1 * (0.35 + 0.65 * bodyDiff);
`,
    compositingCode: `\
    // Body + rim light
    col = mix(col, bodyCol, smoothstep(0.004, 0.0, body));
    col += glowC * bodyRim * smoothstep(0.005, -0.003, body);
`,
}

/** Pointed horns — 3D capsules with per-part projection */
export const Horns: AvatarPart = {
    name: "horns",
    sortOrder: 56,
    compositingOrder: 62,
    sdfCode: `\
    // === HORNS (3D CAPSULES) ===
    float2 hLBase = hp + float2(-0.055, 0.065);
    float2 hRBase = hp + float2(0.055, 0.065);
    float2 hLTip = hLBase + float2(-0.02, 0.04);
    float2 hRTip = hRBase + float2(0.02, 0.04);
    float2 hLBaseP = strProj(smltProj(hLBase, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 hRBaseP = strProj(smltProj(hRBase, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 hLTipP = strProj(smltProj(hLTip, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 hRTipP = strProj(smltProj(hRTip, smltPivot, smltCosVal), strPivot, strCosVal);
    float hornStemL = sdCapsule(sp, hLBaseP, hLTipP, 0.009);
    float hornStemR = sdCapsule(sp, hRBaseP, hRTipP, 0.009);
    float hornTipL = sdCircle(sp - hLTipP, 0.009);
    float hornTipR = sdCircle(sp - hRTipP, 0.009);
`,
    compositingCode: `\
    // Horns
    vec3 hornCol = accentC * 1.3;
    col = mix(col, hornCol, smoothstep(0.003, 0.0, hornStemL));
    col = mix(col, hornCol, smoothstep(0.003, 0.0, hornStemR));
    col = mix(col, hornCol * 1.5, smoothstep(0.003, 0.0, hornTipL));
    col = mix(col, hornCol * 1.5, smoothstep(0.003, 0.0, hornTipR));
    col += glowC * (exp(-hornTipL * 40.0) + exp(-hornTipR * 40.0)) * 0.3;
`,
}

/** Round ears on sides of head — projected positions */
export const EarsRound: AvatarPart = {
    name: "ears_round",
    sortOrder: 16,
    compositingOrder: 38,
    sdfCode: `\
    // === EARS ===
    float2 earLP = strProj(smltProj(hp + float2(-0.095, 0.0), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 earRP = strProj(smltProj(hp + float2(0.095, 0.0), smltPivot, smltCosVal), strPivot, strCosVal);
    float earL = sdCircle(sp - earLP, 0.022);
    float earR = sdCircle(sp - earRP, 0.022);
    float earInnerL = sdCircle(sp - earLP, 0.013);
    float earInnerR = sdCircle(sp - earRP, 0.013);
`,
    compositingCode: `\
    // Ears
    col = mix(col, headCol * 1.1, smoothstep(0.003, 0.0, earL));
    col = mix(col, headCol * 1.1, smoothstep(0.003, 0.0, earR));
    col = mix(col, accentC * 0.8, smoothstep(0.003, 0.0, earInnerL));
    col = mix(col, accentC * 0.8, smoothstep(0.003, 0.0, earInnerR));
`,
}
