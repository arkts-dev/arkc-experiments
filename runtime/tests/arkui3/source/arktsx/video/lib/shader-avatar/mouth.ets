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
import { AvatarPart } from "./parts"

export const MouthUniforms: ShaderUniformDecl[] = [
    { type: "float", name: "iMouthOpen" },
    { type: "float", name: "iMouthWidth" },
]

export const Mouth: AvatarPart = {
    name: "mouth",
    sortOrder: 22,
    compositingOrder: 52,
    requiredUniforms: MouthUniforms,
    sdfCode: `\
    // === MOUTH (smile/frown curve + open jaw) ===
    // 2.5D head turn: mouth offsets compress and slide with yaw/pitch
    // (identity when head motion is disabled)
    float mouthDy = -0.025 * hPitchCos - hPitchDrop * 0.5;
    float mouthY = hpP.y + mouthDy;
    float mouthW = 0.042 + iMouthWidth * 0.018;
    float mouthH = mo * 0.032;
    float2 mouthP = float2(hpP.x + hYawSlide * 0.6, mouthY);
    // Smile: chain 5 sdCapsule segments to trace a parabolic arc
    float smileCurve = iMouthWidth * 0.014 * hPitchCos;
    float thick = 0.005 + mo * 0.004 + max(0.0, iMouthWidth) * 0.003;
    float2 m0 = float2(hpP.x - mouthW * hYawCos + hYawSlide * 0.6,       mouthY + smileCurve);
    float2 m1 = float2(hpP.x - mouthW * 0.5 * hYawCos + hYawSlide * 0.6, mouthY + smileCurve * 0.25);
    float2 m2 = float2(hpP.x + hYawSlide * 0.6,                          mouthY);
    float2 m3 = float2(hpP.x + mouthW * 0.5 * hYawCos + hYawSlide * 0.6, mouthY + smileCurve * 0.25);
    float2 m4 = float2(hpP.x + mouthW * hYawCos + hYawSlide * 0.6,       mouthY + smileCurve);
    float d01 = sdCapsule(sp, m0, m1, thick);
    float d12 = sdCapsule(sp, m1, m2, thick);
    float d23 = sdCapsule(sp, m2, m3, thick);
    float d34 = sdCapsule(sp, m3, m4, thick);
    float mouthLine = min(min(d01, d12), min(d23, d34));
    // Open area inside the mouth
    float mouthOpen = sdRoundBox(sp - mouthP, float2(mouthW - 0.004, mouthH), 0.004 + mouthH * 0.3);
    float mouthMask = smoothstep(0.003, 0.0, mouthOpen) * faceVis * faceVisStr;
    float lineMask = smoothstep(0.003, 0.0, mouthLine) * faceVis * faceVisStr;
`,
    compositingCode: `\
    // Mouth (open cavity)
    vec3 mouthCol = mix(vec3(0.15, 0.04, 0.06), vec3(0.25, 0.08, 0.10), mo);
    col = mix(col, mouthCol, mouthMask * inHead);
    col += accentC * exp(-mouthOpen * 60.0) * 0.15 * mo * faceVis * faceVisStr;
    // Mouth line (smile/frown curve visible even when closed)
    col = mix(col, mix(headBase * 0.3, mouthCol, 0.5), lineMask * inHead * faceVis * faceVisStr);
`,
}
