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

import { ShaderUniformDecl } from "./behaviors"
import { AvatarPart, EyeGazeUniforms } from "./parts"
import { AvatarEffect } from "./effects"
import { MouthUniforms } from "./mouth"

/**
 * Chibi anime girl parts.
 * Color role mapping (see AvatarColorScheme):
 *   headC1/headC2 = skin, bodyC1/bodyC2 = dress, accentC = hair,
 *   eyeC = iris, handC = skin (hands), particleC = ribbon, glowC = rim light.
 * All parts anchor to base/hpP like the robot parts, so behaviors,
 * somersault projection and the spring driver work unchanged.
 */

/** Anime face: wide skull ellipse smoothly unioned with a pointed chin wedge.
 *  Defines the same contract as HeadCircle (hp, hpP, head, inHead, headCol, ...)
 *  so Mouth/HeadGlow-style consumers keep working. */
export const AnimeHead: AvatarPart = {
    name: "anime_head",
    sortOrder: 10,
    compositingOrder: 40,
    sdfCode: `\
    // === HEAD (ANIME FACE: ellipse skull + triangle chin) ===
    float2 hp = base + float2(lean * 0.1 + sin(t * 5.0) * act * 0.01, 0.17 + act * act * 0.06);
    float2 hpP = strProj(smltProj(hp, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 fp = sp - hpP;
    float headR = 0.15;
    float skull = sdEllipse(fp - float2(0.0, 0.02), float2(0.105, 0.105));
    float chin = sdTriangle(fp, float2(-0.105, 0.03), float2(0.105, 0.03), float2(0.0, -0.145));
    float head = smin(skull, chin, 0.035);
    float2 hd = fp / headR;
    float hdLen2 = min(dot(hd, hd), 1.0);
    float headDepth = sqrt(max(1.0 - hdLen2, 0.0));
    float3 headN = normalize(float3(hd, headDepth));
    float headDiff = max(dot(headN, lightDir), 0.0);
    float headSpec = pow(max(dot(headN, halfVec), 0.0), 48.0);
    float headRim = pow(max(1.0 - headDepth, 0.0), 3.0);
    vec3 headBase = mix(headC1, headC2, smoothstep(-0.1, 0.1, fp.y));
    vec3 headCol = headBase * (0.45 + 0.55 * headDiff) + vec3(0.9, 0.95, 1.0) * headSpec * 0.4;
    float inHead = smoothstep(0.005, -0.003, head);
`,
    compositingCode: `\
    // Head + rim light
    col = mix(col, headCol, smoothstep(0.004, 0.0, head));
    col += glowC * headRim * smoothstep(0.005, -0.003, head) * 0.4;
    cov = max(cov, smoothstep(0.004, 0.0, head));
`,
}

/** Hair mass behind the head — a big circle with a vertical color gradient.
 *  Composites BEFORE the head (sortOrder 8 < 10), so it computes its own
 *  projected head center instead of relying on the head part's hpP. */
export const AnimeHairBack: AvatarPart = {
    name: "anime_hair_back",
    sortOrder: 8,
    compositingOrder: 30,
    sdfCode: `\
    // === HAIR (BACK MASS) ===
    float2 ahpB = base + float2(lean * 0.1 + sin(t * 5.0) * act * 0.01, 0.17 + act * act * 0.06);
    float2 ahpBP = strProj(smltProj(ahpB, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 hbp = ahpBP + float2(0.0, 0.03);
    float hairBackAll = sdCircle(sp - hbp, 0.165);
`,
    compositingCode: `\
    // Back hair
    vec3 hairBackCol = mix(accentC * 0.75, accentC * 0.5, smoothstep(0.25, -0.25, sp.y - ahpBP.y));
    col = mix(col, hairBackCol, smoothstep(0.004, 0.0, hairBackAll));
    col += accentC * exp(-hairBackAll * 25.0) * 0.1;
    cov = max(cov, smoothstep(0.004, 0.0, hairBackAll));
`,
}

/** Long flowing hair down the back and sides (for long-hair variants).
 *  Composites BEFORE the head (sortOrder 9 < 10), so it computes its own
 *  projected head center instead of relying on the head part's hpP. */
export const AnimeLongHair: AvatarPart = {
    name: "anime_long_hair",
    sortOrder: 9,
    compositingOrder: 31,
    sdfCode: `\
    // === LONG HAIR (swaying) ===
    float2 ahpL = base + float2(lean * 0.1 + sin(t * 5.0) * act * 0.01, 0.17 + act * act * 0.06);
    float2 ahpLP = strProj(smltProj(ahpL, smltPivot, smltCosVal), strPivot, strCosVal);
    float lhSway = sin(t * 1.1) * 0.05;
    float2 lhL1 = ahpLP + float2(-0.10, 0.0);
    float2 lhL2 = ahpLP + rot(float2(-0.125, -0.30), lhSway);
    float2 lhR1 = ahpLP + float2(0.10, 0.0);
    float2 lhR2 = ahpLP + rot(float2(0.125, -0.30), -lhSway);
    float2 lhC1 = ahpLP + float2(0.0, -0.06);
    float2 lhC2 = ahpLP + rot(float2(0.0, -0.32), lhSway * 0.5);
    float lhL = sdCapsule(sp, lhL1, lhL2, 0.06);
    float lhR = sdCapsule(sp, lhR1, lhR2, 0.06);
    float lhC = sdCapsule(sp, lhC1, lhC2, 0.10);
    float longHair = min(min(lhL, lhR), lhC);
`,
    compositingCode: `\
    // Long hair
    vec3 longHairCol = mix(accentC * 0.8, accentC * 0.55, smoothstep(0.1, -0.3, sp.y - ahpLP.y));
    col = mix(col, longHairCol, smoothstep(0.004, 0.0, longHair));
    col += accentC * exp(-longHair * 22.0) * 0.12;
    cov = max(cov, smoothstep(0.004, 0.0, longHair));
`,
}

/** Twin ponytails hanging from both sides of the head, swaying in opposite phase.
 *  Composites BEFORE the head (sortOrder 9 < 10), so it computes its own
 *  projected head center instead of relying on the head part's hpP. */
export const AnimeTwintails: AvatarPart = {
    name: "anime_twintails",
    sortOrder: 9,
    compositingOrder: 32,
    sdfCode: `\
    // === TWINTAILS ===
    float2 ahpT = base + float2(lean * 0.1 + sin(t * 5.0) * act * 0.01, 0.17 + act * act * 0.06);
    float2 ahpTP = strProj(smltProj(ahpT, smltPivot, smltCosVal), strPivot, strCosVal);
    float ttSway = sin(t * 1.5) * 0.05;
    float2 ttLTop = ahpTP + float2(-0.125, 0.05);
    float2 ttLBot = ahpTP + rot(float2(-0.155, -0.14), ttSway);
    float2 ttRTop = ahpTP + float2(0.125, 0.05);
    float2 ttRBot = ahpTP + rot(float2(0.155, -0.14), -ttSway);
    float ttL = sdCapsule(sp, ttLTop, ttLBot, 0.048);
    float ttR = sdCapsule(sp, ttRTop, ttRBot, 0.048);
    float ttTipL = sdCircle(sp - ttLBot, 0.055);
    float ttTipR = sdCircle(sp - ttRBot, 0.055);
    float tieL = sdCircle(sp - ttLTop, 0.022);
    float tieR = sdCircle(sp - ttRTop, 0.022);
`,
    compositingCode: `\
    // Twintails
    vec3 ttCol = accentC * (0.85 + 0.25 * headSpec);
    col = mix(col, ttCol, smoothstep(0.004, 0.0, ttL));
    col = mix(col, ttCol, smoothstep(0.004, 0.0, ttR));
    col = mix(col, accentC * 0.75, smoothstep(0.004, 0.0, ttTipL));
    col = mix(col, accentC * 0.75, smoothstep(0.004, 0.0, ttTipR));
    // Hair ties (ribbon color)
    col = mix(col, particleC, smoothstep(0.003, 0.0, tieL));
    col = mix(col, particleC, smoothstep(0.003, 0.0, tieR));
    cov = max(cov, smoothstep(0.004, 0.0, min(ttL, ttR)));
`,
}

/** Front hair: scalloped bangs, side locks framing the face, and an ahoge curl */
export const AnimeHairFront: AvatarPart = {
    name: "anime_hair_front",
    sortOrder: 17,
    compositingOrder: 45,
    sdfCode: `\
    // === BANGS + SIDE LOCKS + AHOGE ===
    float2 fb = hpP + float2(0.0, 0.115);
    float bangC = sdCircle(sp - fb, 0.040);
    float bangL1 = sdCircle(sp - (fb + float2(-0.048, -0.01)), 0.038);
    float bangR1 = sdCircle(sp - (fb + float2(0.048, -0.01)), 0.038);
    float bangL2 = sdCircle(sp - (fb + float2(-0.09, 0.005)), 0.034);
    float bangR2 = sdCircle(sp - (fb + float2(0.09, 0.005)), 0.034);
    float bangs = min(min(min(bangC, bangL1), min(bangR1, bangL2)), bangR2);
    float2 slL1 = hpP + float2(-0.103, 0.055);
    float2 slL2 = hpP + float2(-0.118, -0.05);
    float2 slR1 = hpP + float2(0.103, 0.055);
    float2 slR2 = hpP + float2(0.118, -0.05);
    float slL = sdCapsule(sp, slL1, slL2, 0.021);
    float slR = sdCapsule(sp, slR1, slR2, 0.021);
    float2 ah1 = hpP + float2(0.02, 0.165);
    float2 ah2 = hpP + float2(0.055 + sin(t * 2.0) * 0.015, 0.20);
    float ahoge = sdCapsule(sp, ah1, ah2, 0.006);
    float ahCurl = sdCircle(sp - (ah2 + float2(0.02, 0.008)), 0.012);
`,
    compositingCode: `\
    // Bangs + side locks + ahoge
    vec3 hairFrontCol = accentC * (0.9 + 0.35 * headSpec);
    col = mix(col, hairFrontCol, smoothstep(0.003, 0.0, bangs));
    col = mix(col, accentC * 0.85, smoothstep(0.003, 0.0, slL));
    col = mix(col, accentC * 0.85, smoothstep(0.003, 0.0, slR));
    col = mix(col, accentC, smoothstep(0.002, 0.0, ahoge));
    col = mix(col, accentC * 1.1, smoothstep(0.002, 0.0, ahCurl));
    cov = max(cov, smoothstep(0.003, 0.0, min(min(min(bangs, slL), slR), ahCurl)));
`,
}

/** Big anime eyes: sclera ellipse, iris with gradient, pupil, twin highlights,
 *  upper lash with wing, lower lash. Blink, gaze, openness and tears follow
 *  the same uniforms as EyesGaze, so expressions work unchanged. */
export const AnimeEyes: AvatarPart = {
    name: "anime_eyes",
    sortOrder: 20,
    compositingOrder: 50,
    requiredUniforms: EyeGazeUniforms,
    sdfCode: `\
    // === EYES (ANIME: sclera + iris + pupil + highlights + lashes) ===
    float naturalBlink = 1.0 - step(0.97, sin(t * 0.5)) * 0.85;
    float actionBlink = 0.5 + 0.5 * cos(act * t * 10.0);
    float blink = mix(naturalBlink, actionBlink, min(act * 2.0, 1.0));
    float openFactor = mix(0.25, 1.0, eo);
    float eyeRY = 0.042 * blink * openFactor;
    float2 gazeOff = float2(gx * 0.008, gy * 0.006);
    float2 eLC = hpP + float2(-0.042, 0.025) + gazeOff;
    float2 eRC = hpP + float2(0.042, 0.025) + gazeOff;
    float eL = sdEllipse(sp - eLC, float2(0.030, eyeRY));
    float eR = sdEllipse(sp - eRC, float2(0.030, eyeRY));
    float2 irisOff = gazeOff * 1.6;
    float irisL = sdCircle(sp - (eLC + irisOff), 0.020);
    float irisR = sdCircle(sp - (eRC + irisOff), 0.020);
    float irisLm = smoothstep(0.004, 0.0, irisL) * smoothstep(0.004, 0.0, eL);
    float irisRm = smoothstep(0.004, 0.0, irisR) * smoothstep(0.004, 0.0, eR);
    float pupilL = sdCircle(sp - (eLC + irisOff), 0.010);
    float pupilR = sdCircle(sp - (eRC + irisOff), 0.010);
    float hiL1 = sdCircle(sp - (eLC + float2(-0.008, 0.014)), 0.007);
    float hiL2 = sdCircle(sp - (eLC + float2(0.010, -0.012)), 0.004);
    float hiR1 = sdCircle(sp - (eRC + float2(-0.008, 0.014)), 0.007);
    float hiR2 = sdCircle(sp - (eRC + float2(0.010, -0.012)), 0.004);
    // Upper lashes: upward arc hugging the eye top; shorter on the inner side
    // so the two eyes' lashes stay clearly apart (no unibrow)
    float lashL1 = min(
        min(sdCapsule(sp, eLC + float2(-0.030, eyeRY * 0.30), eLC + float2(-0.015, eyeRY * 0.82), 0.006),
            sdCapsule(sp, eLC + float2(-0.015, eyeRY * 0.82), eLC + float2(0.0, eyeRY * 1.00), 0.006)),
        min(sdCapsule(sp, eLC + float2(0.0, eyeRY * 1.00), eLC + float2(0.012, eyeRY * 0.82), 0.006),
            sdCapsule(sp, eLC + float2(0.012, eyeRY * 0.82), eLC + float2(0.018, eyeRY * 0.30), 0.006)));
    float lashR1 = min(
        min(sdCapsule(sp, eRC + float2(0.030, eyeRY * 0.30), eRC + float2(0.015, eyeRY * 0.82), 0.006),
            sdCapsule(sp, eRC + float2(0.015, eyeRY * 0.82), eRC + float2(0.0, eyeRY * 1.00), 0.006)),
        min(sdCapsule(sp, eRC + float2(0.0, eyeRY * 1.00), eRC + float2(-0.012, eyeRY * 0.82), 0.006),
            sdCapsule(sp, eRC + float2(-0.012, eyeRY * 0.82), eRC + float2(-0.018, eyeRY * 0.30), 0.006)));
    // Lower lashes (soft)
    float lashLLo = sdCapsule(sp, eLC + float2(-0.024, -eyeRY * 0.9), eLC + float2(0.024, -eyeRY * 0.9), 0.003);
    float lashRLo = sdCapsule(sp, eRC + float2(-0.024, -eyeRY * 0.9), eRC + float2(0.024, -eyeRY * 0.9), 0.003);
    // Tears (CRY expression)
    float tearAmt = iTearAmount;
    float2 tearLTop = eLC + float2(0.0, -eyeRY * 0.6);
    float2 tearLBot = tearLTop + float2(0.0, -0.022 * tearAmt);
    float tearL = sdCapsule(sp, tearLTop, tearLBot, 0.004 * tearAmt);
    float2 tearRTop = eRC + float2(0.0, -eyeRY * 0.6);
    float2 tearRBot = tearRTop + float2(0.0, -0.022 * tearAmt);
    float tearR = sdCapsule(sp, tearRTop, tearRBot, 0.004 * tearAmt);
`,
    compositingCode: `\
    // Eyes
    float eyeMask = inHead * faceVis * faceVisStr;
    vec3 scleraCol = vec3(0.98, 0.98, 1.0) * (0.8 + 0.2 * headDiff);
    col = mix(col, scleraCol, smoothstep(0.003, 0.0, eL) * eyeMask);
    col = mix(col, scleraCol, smoothstep(0.003, 0.0, eR) * eyeMask);
    // Iris (darker at the top, lighter at the bottom)
    vec3 irisColL = mix(eyeC * 0.55, eyeC, smoothstep(-eyeRY, eyeRY, sp.y - eLC.y));
    vec3 irisColR = mix(eyeC * 0.55, eyeC, smoothstep(-eyeRY, eyeRY, sp.y - eRC.y));
    col = mix(col, irisColL, irisLm * eyeMask);
    col = mix(col, irisColR, irisRm * eyeMask);
    // Pupils
    col = mix(col, vec3(0.03, 0.03, 0.06), smoothstep(0.002, 0.0, pupilL) * irisLm * eyeMask);
    col = mix(col, vec3(0.03, 0.03, 0.06), smoothstep(0.002, 0.0, pupilR) * irisRm * eyeMask);
    // Highlights
    col = mix(col, vec3(1.0), smoothstep(0.002, 0.0, hiL1) * irisLm * eyeMask);
    col = mix(col, vec3(1.0), smoothstep(0.002, 0.0, hiR1) * irisRm * eyeMask);
    col = mix(col, vec3(1.0), smoothstep(0.0015, 0.0, hiL2) * irisLm * eyeMask);
    col = mix(col, vec3(1.0), smoothstep(0.0015, 0.0, hiR2) * irisRm * eyeMask);
    // Lashes
    vec3 lashCol = vec3(0.08, 0.06, 0.10);
    col = mix(col, lashCol, smoothstep(0.002, 0.0, lashL1) * eyeMask);
    col = mix(col, lashCol, smoothstep(0.002, 0.0, lashR1) * eyeMask);
    // Lower lashes (soft, light)
    vec3 loLashCol = vec3(0.66, 0.62, 0.72);
    col = mix(col, loLashCol, smoothstep(0.002, 0.0, lashLLo) * eyeMask);
    col = mix(col, loLashCol, smoothstep(0.002, 0.0, lashRLo) * eyeMask);
    // Tears
    vec3 tearCol = vec3(0.55, 0.75, 1.0);
    col = mix(col, tearCol, smoothstep(0.003, 0.0, tearL) * tearAmt * eyeMask);
    col = mix(col, tearCol, smoothstep(0.003, 0.0, tearR) * tearAmt * eyeMask);
    col += tearCol * (exp(-tearL * 50.0) + exp(-tearR * 50.0)) * 0.3 * tearAmt * eyeMask;
    cov = max(cov, smoothstep(0.003, 0.0, eL) * eyeMask);
    cov = max(cov, smoothstep(0.003, 0.0, eR) * eyeMask);
`,
}

/** Soft pink blush on the cheeks */
export const AnimeBlush: AvatarPart = {
    name: "anime_blush",
    sortOrder: 21,
    compositingOrder: 53,
    sdfCode: `\
    // === BLUSH ===
    float2 blL = hpP + float2(-0.062, -0.012);
    float2 blR = hpP + float2(0.062, -0.012);
    float blushL = sdEllipse(sp - blL, float2(0.026, 0.014));
    float blushR = sdEllipse(sp - blR, float2(0.026, 0.014));
`,
    compositingCode: `\
    // Blush
    vec3 blushCol = vec3(1.0, 0.55, 0.62);
    col = mix(col, blushCol, smoothstep(0.012, -0.008, blushL) * 0.35 * inHead * faceVis * faceVisStr);
    col = mix(col, blushCol, smoothstep(0.012, -0.008, blushR) * 0.35 * inHead * faceVis * faceVisStr);
`,
}

/** Small cute mouth — smile/frown curve with open jaw, follows expression uniforms */
export const AnimeMouth: AvatarPart = {
    name: "anime_mouth",
    sortOrder: 22,
    compositingOrder: 52,
    requiredUniforms: MouthUniforms,
    sdfCode: `\
    // === MOUTH (anime: small smile/frown + open jaw) ===
    float mouthY = hpP.y - 0.052;
    float mouthW = 0.024 + mw * 0.012;
    float mouthH = mo * 0.026;
    float2 mouthP = float2(hpP.x, mouthY);
    float smileCurve = mw * 0.008;
    float thick = 0.0035 + mo * 0.003 + max(0.0, mw) * 0.002;
    float2 m0 = float2(hpP.x - mouthW, mouthY + smileCurve);
    float2 m1 = float2(hpP.x - mouthW * 0.5, mouthY + smileCurve * 0.25);
    float2 m2 = float2(hpP.x, mouthY);
    float2 m3 = float2(hpP.x + mouthW * 0.5, mouthY + smileCurve * 0.25);
    float2 m4 = float2(hpP.x + mouthW, mouthY + smileCurve);
    float d01 = sdCapsule(sp, m0, m1, thick);
    float d12 = sdCapsule(sp, m1, m2, thick);
    float d23 = sdCapsule(sp, m2, m3, thick);
    float d34 = sdCapsule(sp, m3, m4, thick);
    float mouthLine = min(min(d01, d12), min(d23, d34));
    float mouthOpen = sdRoundBox(sp - mouthP, float2(mouthW - 0.003, mouthH), 0.003 + mouthH * 0.3);
    float mouthMask = smoothstep(0.003, 0.0, mouthOpen) * faceVis * faceVisStr;
    float lineMask = smoothstep(0.003, 0.0, mouthLine) * faceVis * faceVisStr;
`,
    compositingCode: `\
    // Mouth (open cavity + line)
    vec3 mouthCol = mix(vec3(0.45, 0.15, 0.18), vec3(0.55, 0.2, 0.22), mo);
    col = mix(col, mouthCol, mouthMask * inHead);
    col = mix(col, mix(headBase * 0.35, mouthCol, 0.5), lineMask * inHead);
`,
}

/** Chibi body: sailor dress (torso + swaying trapezoid skirt), white sailor
 *  collar with ribbon, and a skin neck. Defines bodyCol/armCol/bodyBase so
 *  ArmsSimple/Neck-style consumers keep working. */
export const AnimeBody: AvatarPart = {
    name: "anime_body",
    sortOrder: 30,
    compositingOrder: 20,
    sdfCode: `\
    // === BODY (DRESS: torso + skirt + collar + neck) ===
    float2 bp = base + float2(lean * 0.04, -0.10);
    float2 bpP = strProj(smltProj(bp, smltPivot, smltCosVal), strPivot, strCosVal);
    float2 bodyBotP = strProj(smltProj(bp + float2(0.0, -0.085), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 bodyTopP = strProj(smltProj(bp + float2(0.0, 0.075), smltPivot, smltCosVal), strPivot, strCosVal);
    float3 bodyN;
    float body = sdCapsuleNormal(sp, bodyBotP, bodyTopP, 0.042, bodyN);
    float bodyDepth = bodyN.z;
    float bodyDiff = max(dot(bodyN, lightDir), 0.0);
    float bodyRim = pow(max(1.0 - bodyDepth, 0.0), 3.0);
    vec3 bodyBase = mix(bodyC1, bodyC2, smoothstep(-0.08, 0.08, sp.y - bpP.y));
    vec3 bodyCol = bodyBase * (0.45 + 0.55 * bodyDiff);
    vec3 armCol = bodyBase * 1.05 * (0.5 + 0.5 * bodyDiff);
    // Skirt (trapezoid with sway)
    float skirtSway = sin(t * 0.9) * 0.05;
    float2 skP = bpP + float2(0.0, -0.085);
    float2 skq = rot(sp - skP, skirtSway);
    float skirt = sdTrapezoid(skq, 0.052, 0.13, 0.10);
    vec3 skirtCol = bodyC2 * (0.5 + 0.5 * bodyDiff);
    // Sailor collar (two white flaps)
    float2 collL1 = bpP + float2(-0.062, 0.055);
    float2 collL2 = bpP + float2(-0.005, -0.045);
    float2 collR1 = bpP + float2(0.062, 0.055);
    float2 collR2 = bpP + float2(0.005, -0.045);
    float collarL = sdCapsule(sp, collL1, collL2, 0.030);
    float collarR = sdCapsule(sp, collR1, collR2, 0.030);
    // Ribbon knot
    float2 ribP = bpP + float2(0.0, -0.03);
    float ribL = sdCircle(sp - (ribP + float2(-0.016, 0.0)), 0.014);
    float ribR = sdCircle(sp - (ribP + float2(0.016, 0.0)), 0.014);
    float ribC = sdCircle(sp - ribP, 0.008);
    // Neck (skin, between chin and collar)
    float2 nkBot = bpP + float2(0.0, 0.06);
    float2 nkTop = hpP + float2(0.0, -0.12);
    float neck = sdCapsule(sp, nkBot, nkTop, 0.018);
`,
    compositingCode: `\
    // Neck (skin)
    vec3 neckCol = headC1 * (0.55 + 0.45 * bodyDiff);
    col = mix(col, neckCol, smoothstep(0.004, 0.0, neck));
    // Dress torso
    col = mix(col, bodyCol, smoothstep(0.004, 0.0, body));
    col += glowC * bodyRim * smoothstep(0.005, -0.003, body) * 0.25;
    // Skirt
    col = mix(col, skirtCol, smoothstep(0.004, 0.0, skirt));
    // Sailor collar
    vec3 collarCol = vec3(0.93, 0.95, 1.0) * (0.65 + 0.35 * bodyDiff);
    col = mix(col, collarCol, smoothstep(0.004, 0.0, min(collarL, collarR)));
    // Ribbon
    col = mix(col, particleC, smoothstep(0.003, 0.0, ribL));
    col = mix(col, particleC, smoothstep(0.003, 0.0, ribR));
    col = mix(col, particleC * 1.2, smoothstep(0.003, 0.0, ribC));
    cov = max(cov, smoothstep(0.004, 0.0, min(min(min(neck, body), skirt), min(collarL, collarR))));
`,
}

/** Short chibi legs with white socks and shoes */
export const AnimeLegs: AvatarPart = {
    name: "anime_legs",
    sortOrder: 25,
    compositingOrder: 19,
    sdfCode: `\
    // === LEGS + SOCKS + SHOES ===
    float2 legL1 = strProj(smltProj(base + float2(-0.032, -0.175), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 legL2 = strProj(smltProj(base + float2(-0.038, -0.31), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 legR1 = strProj(smltProj(base + float2(0.032, -0.175), smltPivot, smltCosVal), strPivot, strCosVal);
    float2 legR2 = strProj(smltProj(base + float2(0.038, -0.31), smltPivot, smltCosVal), strPivot, strCosVal);
    float legL = sdCapsule(sp, legL1, legL2, 0.013);
    float legR = sdCapsule(sp, legR1, legR2, 0.013);
    float sockL = sdCapsule(sp, legL1 + float2(0.0, -0.09), legL1 + float2(0.0, -0.125), 0.015);
    float sockR = sdCapsule(sp, legR1 + float2(0.0, -0.09), legR1 + float2(0.0, -0.125), 0.015);
    float shoeL = sdCircle(sp - (legL2 + float2(-0.006, 0.0)), 0.021);
    float shoeR = sdCircle(sp - (legR2 + float2(0.006, 0.0)), 0.021);
`,
    compositingCode: `\
    // Legs (skin)
    vec3 legCol = headC1 * (0.6 + 0.4 * bodyDiff);
    col = mix(col, legCol, smoothstep(0.004, 0.0, legL));
    col = mix(col, legCol, smoothstep(0.004, 0.0, legR));
    // Socks (white)
    vec3 sockCol = vec3(0.95, 0.96, 1.0) * (0.7 + 0.3 * bodyDiff);
    col = mix(col, sockCol, smoothstep(0.004, 0.0, sockL));
    col = mix(col, sockCol, smoothstep(0.004, 0.0, sockR));
    // Shoes
    vec3 shoeCol = accentC * 0.7;
    col = mix(col, shoeCol, smoothstep(0.004, 0.0, shoeL));
    col = mix(col, shoeCol, smoothstep(0.004, 0.0, shoeR));
    col += accentC * (exp(-shoeL * 30.0) + exp(-shoeR * 30.0)) * 0.15;
    cov = max(cov, smoothstep(0.004, 0.0, min(min(legL, legR), min(shoeL, shoeR))));
`,
}

/** Outer-only halo around the anime head. Unlike the shared HeadGlow effect,
 *  this is masked to the head exterior (head > 0), so it cannot wash out
 *  the face or the eyes. */
export const AnimeHeadHalo: AvatarEffect = {
    name: "anime_head_halo",
    compositingOrder: 70,
    calcCode: "",
    compositingCode: `\
    // Head halo (outside only)
    col += glowC * exp(-head * 5.0) * smoothstep(0.0, 0.03, head) * 0.45;
    cov = max(cov, exp(-head * 5.0) * smoothstep(0.0, 0.03, head) * 0.45);
`,
}
