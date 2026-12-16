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

import { ShaderVideoSource } from "../source"
import { AvatarColorScheme } from "./colors"
import { AvatarBehavior, ShaderUniformDecl, IDLE_PLAYING } from "./behaviors"
import { AvatarPart } from "./parts"
import { AvatarEffect, ProgressRing } from "./effects"

const SKSL_UTILITIES = `\
float sdCircle(float2 p, float r) {
    return length(p) - r;
}

float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) - r;
}

float2 rot(float2 p, float a) {
    float c = cos(a);
    float s = sin(a);
    return float2(p.x * c - p.y * s, p.x * s + p.y * c);
}

float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float sdCapsule(float2 p, float2 a, float2 b, float r) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdCapsuleNormal(float2 p, float2 a, float2 b, float r, out float3 outN) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    float2 closest = ba * h;
    float2 delta = pa - closest;
    float d = length(delta);
    float localX = delta.x / r;
    float depth = sqrt(max(1.0 - localX * localX, 0.0));
    outN = normalize(float3(localX, 0.0, depth));
    return d - r;
}

float2 smltProj(float2 pt, float2 pivot, float cosVal) {
    float2 rel = pt - pivot;
    return pivot + float2(rel.x, rel.y * cosVal);
}

float2 strProj(float2 pt, float2 pivot, float cosVal) {
    float2 rel = pt - pivot;
    return pivot + float2(rel.x * cosVal, rel.y);
}

float sdEllipse(float2 p, float2 r) {
    float2 q = p / r;
    return (length(q) - 1.0) * min(r.x, r.y);
}

float sdTrapezoid(float2 p, float wTop, float wBot, float h) {
    float2 k1 = float2(wTop * 0.5, h * 0.5);
    float2 k2 = float2((wTop - wBot) * 0.5, h);
    p.x = abs(p.x);
    float2 ca = float2(p.x - min(p.x, (p.y < 0.0) ? (wBot * 0.5) : (wTop * 0.5)), abs(p.y) - h * 0.5);
    float2 cb = p - k1 + k2 * clamp(dot(k1 - p, k2) / dot(k2, k2), 0.0, 1.0);
    float s = (cb.x < 0.0 && ca.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(min(dot(ca, ca), dot(cb, cb)));
}

float sdTriangle(float2 p, float2 p0, float2 p1, float2 p2) {
    float2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
    float2 v0 = p - p0, v1 = p - p1, v2 = p - p2;
    float2 pq0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    float2 pq1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    float2 pq2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    float2 d = min(min(float2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
                      float2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
                      float2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
`

export class ShaderAvatarBuilder {
    private parts: AvatarPart[] = []
    private effects: AvatarEffect[] = []
    private extraUniforms: Map<string, ShaderUniformDecl> = new Map<string, ShaderUniformDecl>()
    private scheme: AvatarColorScheme = AvatarColorScheme.ROBOT_BLUE
    private behavior: AvatarBehavior = IDLE_PLAYING
    private includeState: boolean = false
    private includeExpression: boolean = false
    private includeGaze: boolean = false
    private includeSpeech: boolean = false
    private includeHeadMotion: boolean = false

    addPart(part: AvatarPart): ShaderAvatarBuilder {
        this.parts.push(part)
        this.registerUniforms(part.requiredUniforms)
        if (part.usesState === true) this.includeState = true
        return this
    }

    addEffect(effect: AvatarEffect): ShaderAvatarBuilder {
        this.effects.push(effect)
        this.registerUniforms(effect.requiredUniforms)
        if (effect.usesState === true) this.includeState = true
        return this
    }

    setColorScheme(scheme: AvatarColorScheme): ShaderAvatarBuilder {
        this.scheme = scheme
        return this
    }

    setBehavior(behavior: AvatarBehavior): ShaderAvatarBuilder {
        this.behavior = behavior
        this.registerUniforms(behavior.requiredUniforms)
        if (behavior.usesState) this.includeState = true
        return this
    }

    addUniform(name: string, type: string): ShaderAvatarBuilder {
        this.extraUniforms.set(name, { type: type, name: name })
        return this
    }

    withExpression(enabled: boolean): ShaderAvatarBuilder {
        this.includeExpression = enabled
        return this
    }

    withGaze(enabled: boolean): ShaderAvatarBuilder {
        this.includeGaze = enabled
        return this
    }

    withSpeech(enabled: boolean): ShaderAvatarBuilder {
        this.includeSpeech = enabled
        return this
    }

    // Mirror head motion: registers the head-pose and per-eye openness
    // uniforms and emits the shared locals parts use for the 2.5D head turn +
    // offset. Per-eye openness lets a wink close exactly one avatar eye.
    withHeadMotion(enabled: boolean): ShaderAvatarBuilder {
        this.includeHeadMotion = enabled
        if (enabled) {
            this.addUniform("iHeadYaw", "float")
            this.addUniform("iHeadPitch", "float")
            this.addUniform("iHeadOffsetX", "float")
            this.addUniform("iHeadOffsetY", "float")
            this.addUniform("iEyeOpennessL", "float")
            this.addUniform("iEyeOpennessR", "float")
        }
        return this
    }

    withProgressRing(enabled: boolean): ShaderAvatarBuilder {
        if (enabled) {
            this.addEffect(ProgressRing)
        }
        return this
    }

    build(): ShaderVideoSource {
        const sksl = this.buildSKSL()
        return new ShaderVideoSource(sksl)
    }

    buildSKSL(): string {
        return this.assemble()
    }

    // --- Private ---

    private registerUniforms(decls: ShaderUniformDecl[] | undefined): void {
        if (decls === undefined) return
        for (let i = 0; i < decls.length; i++) {
            const d = decls[i]
            this.extraUniforms.set(d.name, d)
        }
    }

    private assemble(): string {
        let s = ""

        // 1. Uniforms
        s += this.uniformsBlock()

        // 2. Utilities
        s += SKSL_UTILITIES

        // 3. Main function header
        s += "half4 main(float2 fragCoord) {\n"
        s += "    float2 uv = fragCoord / iResolution;\n"
        s += "    uv.y = 1.0 - uv.y;\n"
        s += "    float aspect = iResolution.x / iResolution.y;\n"
        s += "    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);\n"
        s += "    float t = iTime;\n"
        s += "    float hu = iHandsUp;\n"
        s += "    float act = iAction;\n"
        s += "    float smlt = iSomersault;\n"
        if (this.includeExpression) {
            s += "    float mo = iMouthOpen;\n"
            s += "    float mw = iMouthWidth;\n"
            s += "    float bh = iBrowHeight;\n"
            s += "    float bf = iBrowFurrow;\n"
            s += "    float eo = iEyeOpenness;\n"
        } else {
            s += "    float mo = 0.0;\n"
            s += "    float mw = 0.0;\n"
            s += "    float bh = 0.5;\n"
            s += "    float bf = 0.0;\n"
            s += "    float eo = 0.7;\n"
        }
        if (this.includeGaze) {
            s += "    float gx = iGazeX;\n"
            s += "    float gy = iGazeY;\n"
        } else {
            s += "    float gx = 0.0;\n"
            s += "    float gy = 0.0;\n"
        }
        if (this.includeSpeech) {
            s += "    float ae = iAudioEnergy;\n"
        } else {
            s += "    float ae = 0.0;\n"
        }
        if (this.includeState) {
            s += "    float st = iState;\n"
        } else {
            s += "    float st = 0.0;\n"
        }
        // Mirror head motion locals — identity constants when disabled so
        // parts referencing them are no-ops and existing avatars render
        // bit-identically. hMirror lets parts switch curves (not just
        // geometry) when mirroring is on.
        if (this.includeHeadMotion) {
            s += "    float hy = clamp(iHeadYaw, -0.4, 0.4);\n"
            s += "    float hpt = clamp(iHeadPitch, -0.4, 0.4);\n"
            s += "    float hox = iHeadOffsetX;\n"
            s += "    float hoy = iHeadOffsetY;\n"
            s += "    float hMirror = 1.0;\n"
            s += "    float eoL = clamp(iEyeOpennessL, 0.0, 1.0);\n"
            s += "    float eoR = clamp(iEyeOpennessR, 0.0, 1.0);\n"
        } else {
            s += "    float hy = 0.0;\n"
            s += "    float hpt = 0.0;\n"
            s += "    float hox = 0.0;\n"
            s += "    float hoy = 0.0;\n"
            s += "    float hMirror = 0.0;\n"
            s += "    float eoL = eo;\n"
            s += "    float eoR = eo;\n"
        }
        s += "    float hYawCos = cos(hy);\n"
        s += "    float hYawSlide = sin(hy) * 0.15;\n"
        s += "    float hPitchCos = cos(hpt);\n"
        s += "    float hPitchDrop = sin(hpt) * 0.115;\n"
        // Head silhouette squash (1.0 = round): the outline narrows with yaw
        // and flattens with pitch, selling the turn far more than feature
        // compression alone. Identity when head motion is disabled.
        s += "    float hYawSquash = 1.0 + abs(sin(hy)) * 0.5;\n"
        s += "    float hPitchSquash = 1.0 + abs(sin(hpt)) * 0.5;\n"
        s += "\n"

        // 4. Color + coverage base (parts paint on top; the optional
        // SpaceBackground part fills the deep space and sets cov = 1.0,
        // without it alpha = accumulated part coverage -> transparent)
        s += "    vec3 col = vec3(0.0);\n\n"
        s += "    float cov = 0.0;\n\n"

        // 5. Behavior motion
        s += this.behavior.motionCode
        s += "\n"

        // 5.5 Y-axis 3D turn + per-part stretch + jump
        s += "    float stretchAngle = act * t * 5.0;\n"
        s += "    float stretchJump = sin(stretchAngle) * 0.05 * act;\n"
        // While mirroring, hold the body still: the constant idle sway swamps
        // the (subtle) mirrored head motion. Non-mirror avatars keep it.
        s += "    float idleTurn = sin(t * 0.8) * 0.3 * (1.0 - hMirror);\n"
        s += "    float activeTurn = sin(stretchAngle) * 1.2 * act;\n"
        s += "    float strTurnAngle = idleTurn + activeTurn;\n"
        s += "    float strCosVal = cos(strTurnAngle);\n"
        s += "    float2 strPivot = base + float2(0.0, 0.0);\n"
        s += "    float faceVisStr = smoothstep(-0.1, 0.3, strCosVal);\n"
        // Stretch: widen body, narrow arms (per-part via strStretch uniform)
        s += "    float strStretch = mix(1.0, 0.5 + 0.5 * abs(cos(stretchAngle)), act);\n"
        s += "    sp = sp + float2(0.0, stretchJump);\n"
        s += "\n"

        // 5.6 Somersault - per-part 3D projection (parts project their own endpoints)
        s += "    float smltPhase = smlt * t * 4.0;\n"
        s += "    float smltCosVal = cos(smltPhase);\n"
        s += "    float smltSinVal = sin(smltPhase);\n"
        s += "    float2 smltPivot = base + float2(0.0, 0.03);\n"
        s += "    float faceVis = mix(1.0, smoothstep(-0.1, 0.3, smltCosVal), smlt);\n"
        // Left-right wobble during somersault (~25 degrees)
        s += "    float wobble = sin(t * 3.0) * 0.44 * smlt;\n"
        s += "    float2 relW = sp - smltPivot;\n"
        s += "    sp = smltPivot + rot(relW, wobble);\n"
        s += "\n"

        // 6. 3D lighting setup + rotate normals with camera
        s += this.lightingBlock()
        s += "    lightDir = normalize(float3(lightDir.x,\n"
        s += "        lightDir.y * smltCosVal - lightDir.z * smltSinVal * smlt,\n"
        s += "        lightDir.y * smltSinVal * smlt + lightDir.z * smltCosVal));\n"
        s += "    halfVec = normalize(lightDir + viewDir);\n"

        // 7. Color palette
        s += this.colorPalette()
        s += "\n"

        // 8. Arm angle code from behavior
        s += this.behavior.leftArmCode
        s += this.behavior.rightArmCode
        s += "\n"

        // 9. Parts SDF (sorted by sortOrder)
        const sortedParts = this.parts.slice().sort((a: AvatarPart, b: AvatarPart): int => (a.sortOrder - b.sortOrder).toInt())
        for (const part of sortedParts) {
            s += part.sdfCode
            s += "\n"
        }

        // 10. Effects calculation
        for (const effect of this.effects) {
            const calc = effect.calcCode
            if (calc.length > 0) {
                s += calc
                s += "\n"
            }
        }

        // 11. Compositing
        s += "    // ============================\n"
        s += "    // COMPOSITING\n"
        s += "    // ============================\n\n"
        const compParts: AvatarPart[] = sortedParts.slice()
        const compEffects: AvatarEffect[] = this.effects.slice()
        // Interleave parts and effects sorted by compositingOrder using merge
        let pi = 0
        let ei = 0
        while (pi < compParts.length || ei < compEffects.length) {
            const partOrder = pi < compParts.length ? compParts[pi].compositingOrder : 999.0
            const effectOrder = ei < compEffects.length ? compEffects[ei].compositingOrder : 999.0
            if (partOrder <= effectOrder) {
                s += compParts[pi].compositingCode
                s += "\n"
                pi++
            } else {
                s += compEffects[ei].compositingCode
                s += "\n"
                ei++
            }
        }

        // 12. Post-processing
        s += "    // Somersault edge darkening (fade at edge-on views)\n"
        s += "    float smltEdge = 1.0 - smlt * (1.0 - abs(smltCosVal)) * 0.5;\n"
        s += "    col *= smltEdge;\n\n"
        s += "    // Vignette\n"
        s += "    float vig = 1.0 - 0.4 * length(uv - 0.5);\n"
        s += "    col *= vig;\n\n"
        s += "    return half4(col, cov);\n"
        s += "}\n"
        return s
    }

    private uniformsBlock(): string {
        let s = "uniform shader iBackground;\n"
        s += "uniform float iTime;\n"
        s += "uniform float2 iResolution;\n"
        s += "uniform float iHandsUp;\n"
        s += "uniform float iAction;\n"
        s += "uniform float iSomersault;\n"
        if (this.includeState) {
            s += "uniform float iState;\n"
        }
        // Expression, gaze, and speech uniforms are registered via
        // extraUniforms when parts (Mouth, Eyebrows, EyesGaze) are added,
        // so we only need to emit iValence and the extraUniforms here.
        s += "uniform float iValence;\n"
        this.extraUniforms.forEach((decl: ShaderUniformDecl, _key: string) => {
            s += "uniform " + decl.type + " " + decl.name + ";\n"
        })
        s += "\n"
        return s
    }

    private lightingBlock(): string {
        return "\
    // 3D light direction\n\
    float3 lightDir = normalize(float3(-0.4, 0.6, 0.8));\n\
    float3 viewDir = float3(0.0, 0.0, 1.0);\n\
    float3 halfVec = normalize(lightDir + viewDir);\n\n"
    }

    private colorLine(idle: number[], active: number[], varName: string): string {
        if (this.includeState) {
            return "    vec3 " + varName + " = mix(" + AvatarColorScheme.vec3(idle) + ", " + AvatarColorScheme.vec3(active) + ", st);\n"
        }
        return "    vec3 " + varName + " = " + AvatarColorScheme.vec3(idle) + ";\n"
    }

    private colorPalette(): string {
        const sc = this.scheme
        let s = "    // Colors\n"
        s += this.colorLine(sc.headC1, sc.headC1Active, "headC1")
        s += this.colorLine(sc.headC2, sc.headC2Active, "headC2")
        s += this.colorLine(sc.bodyC1, sc.bodyC1Active, "bodyC1")
        s += this.colorLine(sc.bodyC2, sc.bodyC2Active, "bodyC2")
        s += this.colorLine(sc.accentC, sc.accentCActive, "accentC")
        s += this.colorLine(sc.eyeC, sc.eyeCActive, "eyeC")
        s += this.colorLine(sc.glowC, sc.glowCActive, "glowC")
        s += this.colorLine(sc.handC, sc.handCActive, "handC")
        s += this.colorLine(sc.particleC, sc.particleCActive, "particleC")
        return s
    }
}
