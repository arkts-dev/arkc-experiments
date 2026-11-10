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

export const EyebrowUniforms: ShaderUniformDecl[] = [
    { type: "float", name: "iBrowHeight" },
    { type: "float", name: "iBrowFurrow" },
]

export const Eyebrows: AvatarPart = {
    name: "eyebrows",
    sortOrder: 18,
    compositingOrder: 48,
    requiredUniforms: EyebrowUniforms,
    sdfCode: `\
    // === EYEBROWS ===
    float browDy = 0.05 + iBrowHeight * 0.025;
    float browFurrowInner = iBrowFurrow * 0.012;
    float browFurrowOuter = -iBrowFurrow * 0.008;
    // 2.5D head turn: brow offsets compress and slide with yaw/pitch
    // (identity when head motion is disabled)
    float browInY = (browDy - browFurrowInner) * hPitchCos - hPitchDrop * 0.5;
    float browOutY = (browDy - browFurrowOuter + 0.005) * hPitchCos - hPitchDrop * 0.5;
    float2 browLInner = float2(hpP.x - 0.016 * hYawCos + hYawSlide * 0.6, hpP.y + browInY);
    float2 browLOuter = float2(hpP.x - 0.062 * hYawCos + hYawSlide * 0.6, hpP.y + browOutY);
    float2 browRInner = float2(hpP.x + 0.016 * hYawCos + hYawSlide * 0.6, hpP.y + browInY);
    float2 browROuter = float2(hpP.x + 0.062 * hYawCos + hYawSlide * 0.6, hpP.y + browOutY);
    float browL = sdCapsule(sp, browLInner, browLOuter, 0.006);
    float browR = sdCapsule(sp, browRInner, browROuter, 0.006);
`,
    compositingCode: `\
    // Eyebrows
    col = mix(col, headBase * 0.35, smoothstep(0.004, 0.0, browL) * inHead * faceVis * faceVisStr);
    col = mix(col, headBase * 0.35, smoothstep(0.004, 0.0, browR) * inHead * faceVis * faceVisStr);
`,
}
