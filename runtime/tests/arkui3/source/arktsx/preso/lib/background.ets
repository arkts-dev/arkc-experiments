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

import { memo } from "arkui.incremental.runtime.annotations"
import { remember } from "arkui.incremental.runtime"
import {
    Color,
    Container,
    ImageFit,
    lerpRGB,
    linearGradientByDirection,
    ShaderEffect,
    ShaderSurface,
    SizePolicy,
    UniformDecl,
    UNIFORM_STATIC_FLOAT,
    ZStack,
} from "arktsx.ui"
import { currentSlideTheme, SlideTheme } from "./theme"
import { SlideImage } from "./media"

// Full-bleed backdrops painted behind slide content. Three families:
//  - gradient backgrounds are the themed option (accent → accentAlt) and replay
//    as a vector gradient in PDF export;
//  - shader backgrounds are self-contained animated SKSL, layered *under* the
//    content via ZStack so the slide stays legible; they don't vectorize into PDF;
//  - image backgrounds are a raster asset (cover art, brand marks) fitted into
//    the frame under the content — `Contain` by default so art is never cropped.

/** The backdrop kinds a slide (or the whole deck) can request by name. */
export enum PresoBackgroundKind {
    None = 0,
    Gradient = 1,
    Aurora = 2,
    Fluid = 3,
    Image = 4,
}

/** Maps a [PresoBackgroundKind] to its wire name (empty string for [PresoBackgroundKind.None]). */
export function backgroundKindToString(kind: PresoBackgroundKind): string {
    switch (kind) {
        case PresoBackgroundKind.Gradient: return "gradient"
        case PresoBackgroundKind.Aurora: return "aurora"
        case PresoBackgroundKind.Fluid: return "fluid"
        default: return ""
    }
}

/** Parses a background name; throws on an unknown value (the agent-facing boundary). */
export function parseBackgroundKind(value: string): PresoBackgroundKind {
    switch (value) {
        case "gradient": return PresoBackgroundKind.Gradient
        case "aurora": return PresoBackgroundKind.Aurora
        case "fluid": return PresoBackgroundKind.Fluid
        case "image": return PresoBackgroundKind.Image
        case "none": return PresoBackgroundKind.None
        default: throw new Error(`unknown background "${value}" (expected none, gradient, aurora, fluid, or image)`)
    }
}

/** Themed diagonal gradient behind `content`. */
@memo
export function GradientBackground(colors: Array<Color>, angle: double, @memo content: () => void): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        // The ground under the gradient is the page, not a literal white -- a
        // literal shows through wherever a stop has alpha.
        color: theme.background,
        gradient: linearGradientByDirection(angle, colors),
    }) {
        content()
    }
}

/**
 * A raster backdrop behind `content` — cover art, brand marks, photos. The
 * image is fitted with [ImageFit.Contain] over the theme background by default
 * (art bands letterbox rather than crop); pass [ImageFit.Cover] for full-bleed
 * photos. Like the shader kinds it layers *under* the content via ZStack.
 */
@memo
export function ImageBackground(url: string, @memo content: () => void, fit: ImageFit = ImageFit.Contain): void {
    const theme = currentSlideTheme()
    ZStack({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: theme.background,
        }) {}
        SlideImage(url, 0, 0, 0, fit)
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            content()
        }
    }
}

/**
 * A colour as three scalar uniforms, `<prefix>R`/`<prefix>G`/`<prefix>B`.
 *
 * SKSL colours reach the shader one float at a time: the effect layer binds
 * scalar and vec2 uniforms and nothing wider, so a colour crosses as its three
 * channels rather than as a `float3`. Written out rather than looped because the
 * channel names have to be literal for the effect to find them.
 */
function colorUniforms(prefix: string, color: Color): Array<UniformDecl> {
    const out: Array<UniformDecl> = []
    const r = new UniformDecl(UNIFORM_STATIC_FLOAT, `${prefix}R`)
    r.value = color.red.toDouble() / 255.0
    const g = new UniformDecl(UNIFORM_STATIC_FLOAT, `${prefix}G`)
    g.value = color.green.toDouble() / 255.0
    const b = new UniformDecl(UNIFORM_STATIC_FLOAT, `${prefix}B`)
    b.value = color.blue.toDouble() / 255.0
    out.push(r); out.push(g); out.push(b)
    return out
}

/** The minimum contrast a backdrop must leave for the text written on it. */
export const BACKDROP_MIN_CONTRAST: double = 4.5

/** The peak the shader multiplies a glow by — kept in step with `BACKGROUND_*`. */
export const BACKDROP_GLOW_PEAK: double = 0.70

/**
 * How far a glow may be mixed from the ground toward an accent family.
 *
 * Solved rather than chosen. A backdrop is a large area and it sits *behind*
 * the text, so the only thing that matters about its brightest point is how
 * much contrast it leaves for that text. Picking a mix by eye got this wrong
 * twice: the first version used the accent families at full strength (a
 * hardcoded violet wash that fought a red deck's accent), and the second used
 * half-way, which for a blue seed produced a mid-blue field under pale blue
 * numerals — measured 2.6:1, under the 3:1 large-text floor.
 *
 * So the weight is the largest one in [0, 0.45] whose glow still leaves
 * [BACKDROP_MIN_CONTRAST] against the text tone, at the shader's peak. It comes
 * out small for a bright accent on a dark page and smaller still for a light
 * theme, which is the point: the backdrop gives up as much as the text needs.
 */
export function glowMixWeight(ground: Color, family: Color, text: Color): double {
    let best: double = 0.0
    let w: double = 0.45
    while (w > 0.0) {
        // The shader adds `glow * BACKDROP_GLOW_PEAK` to the ground at the glow's centre,
        // so the worst pixel is the ground moved most of the way to the glow.
        // Modelling it as a plain mix under-states the peak slightly (the shader
        // adds rather than interpolates), which errs on the safe side.
        const glow = lerpRGB(w, ground, family)
        const atPeak = lerpRGB(BACKDROP_GLOW_PEAK, ground, glow)
        if (atPeak.contrastWith(text) >= BACKDROP_MIN_CONTRAST) {
            best = w
            break
        }
        w -= 0.05
    }
    return best
}

/**
 * The backdrop shader's colours, taken from the theme rather than from the
 * shader source.
 *
 * The ground is the page; the three drifting glows are the three accent hue
 * families mixed into it by as much as [glowMixWeight] allows. A glow is a
 * large area, so it takes the surface side of the palette rather than a content
 * role — and how far it may go is a contrast question, not a taste one.
 */
function shaderBackdropUniforms(theme: SlideTheme): Array<UniformDecl> {
    const out: Array<UniformDecl> = []
    const ground = theme.background
    const text = theme.textPrimary
    const w1 = glowMixWeight(ground, theme.primary, text)
    const w2 = glowMixWeight(ground, theme.tertiary, text)
    const w3 = glowMixWeight(ground, theme.secondary, text)
    for (const c of colorUniforms('uBase', ground)) out.push(c)
    for (const c of colorUniforms('uGlow1', lerpRGB(w1, ground, theme.primary))) out.push(c)
    for (const c of colorUniforms('uGlow2', lerpRGB(w2, ground, theme.tertiary))) out.push(c)
    for (const c of colorUniforms('uGlow3', lerpRGB(w3, ground, theme.secondary))) out.push(c)
    return out
}

/**
 * Animated SKSL shader behind `content`. The shader is layered *under* the
 * content in a ZStack — `ShaderSurface` draws its source through the effect, so
 * an opaque shader would otherwise replace the slide's text.
 */
@memo
export function ShaderBackground(sksl: string, uniforms: Array<UniformDecl>, @memo content: () => void): void {
    const effect = remember(() => ShaderEffect.createShaderEffect(sksl, uniforms))
    ZStack({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        ShaderSurface(effect, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            color: Color.Black,
        }) {
            Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched, backgroundColor: Color.Black }) {}
        }
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            content()
        }
    }
}

/**
 * Paints the requested backdrop behind `content`. Every kind derives its colours
 * from the active slide theme — the shaders take theirs as uniforms (see
 * [shaderBackdropUniforms]), so a deck's backdrops and its accents agree. The
 * [PresoBackgroundKind.Image] kind is NOT handled here — a backdrop URL cannot
 * ride the kind enum, so scaffolds call [ImageBackground] directly for it.
 */
@memo
export function SlideBackground(kind: PresoBackgroundKind, @memo content: () => void): void {
    // The no-backdrop case returns before the theme is read. Reading it here for
    // every kind — as an earlier version did — made `None`, which paints nothing,
    // require a theme scope: a bare slide used to render anywhere and then threw.
    if (kind == PresoBackgroundKind.None) {
        content()
        return
    }
    // Read once for the kinds that need it: a gradient resolves into the page,
    // and a shader builds its whole uniform set from the palette.
    const theme = currentSlideTheme()
    switch (kind) {
        case PresoBackgroundKind.Gradient: {
            // Two rules, and this got both wrong before.
            //
            // It may not be a *content* role. The gradient was `primary` ->
            // `primaryDim`, and `primary` is the colour of text and small fills.
            // In a dark scheme `primary` is a pale tone by construction — it has
            // to be, to read against a dark page — so painting a full-bleed
            // backdrop with it turned the board *light* while every text role
            // stayed light, and the slide came out white-on-pale-blue. A backdrop
            // is a large area, so it takes large-area roles.
            //
            // And it may not cross hue families. `primary` -> `tertiary` blends
            // through the mud between them; the reference's answer is that a
            // gradient moves through *tone* within one family.
            //
            // So: the primary tonal container at the top resolving into the page
            // ground. Both are the same hue family, one is a fill tone and the
            // other the surface the slide is read against, and the text roles sit
            // correctly on either end of it.
            GradientBackground([theme.primaryContainer, theme.background], 135.0, content)
            break
        }
        case PresoBackgroundKind.Aurora:
            ShaderBackground(BACKGROUND_AURORA, shaderBackdropUniforms(theme), content)
            break
        case PresoBackgroundKind.Fluid:
            ShaderBackground(BACKGROUND_FLUID, shaderBackdropUniforms(theme), content)
            break
        default:
            content()
            break
    }
}

// Self-contained opaque shaders (return half4(col, 1.0)) — an ambient mesh
// gradient of drifting color glows over a dark base. The iBackground uniform is
// declared but unused so the filter's child name still binds; ShaderSurface
// drives iTime each frame.
const BACKGROUND_AURORA: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;
uniform float uBaseR;
uniform float uBaseG;
uniform float uBaseB;
uniform float uGlow1R;
uniform float uGlow1G;
uniform float uGlow1B;
uniform float uGlow2R;
uniform float uGlow2G;
uniform float uGlow2B;
uniform float uGlow3R;
uniform float uGlow3G;
uniform float uGlow3B;

// The three drifting glows, each one accent hue family mixed into the page.
// The peak factor stays above 1 on purpose so a glow reads as light rather
// than as paint, and the result is clamped so it cannot blow out to white and
// take the text with it.
float3 glowAt(float r, float g, float b, float2 p, float2 center) {
    float d = length(p - center);
    return float3(r, g, b) * (0.35 / (d * 3.0 + 0.50));
}

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float2 p = uv - 0.5;
    p.x *= iResolution.x / iResolution.y;
    float t = iTime * 0.25;

    float3 col = float3(uBaseR, uBaseG, uBaseB);

    col += glowAt(uGlow1R, uGlow1G, uGlow1B, p, float2(0.50 + 0.15 * sin(t), 0.32 + 0.15 * cos(t * 1.3)));
    col += glowAt(uGlow2R, uGlow2G, uGlow2B, p, float2(-0.55 + 0.15 * cos(t * 0.9), -0.35 + 0.15 * sin(t * 1.1)));
    col += glowAt(uGlow3R, uGlow3G, uGlow3B, p, float2(0.05, 0.52 + 0.20 * sin(t * 0.7)));

    float vignette = 1.0 - 0.45 * length(p * 1.25);
    return half4(clamp(col * vignette, 0.0, 1.0), 1.0);
}`

const BACKGROUND_FLUID: string = `\
uniform shader iBackground;
uniform float iTime;
uniform float2 iResolution;
uniform float2 iMouse;
uniform float uBaseR;
uniform float uBaseG;
uniform float uBaseB;
uniform float uGlow1R;
uniform float uGlow1G;
uniform float uGlow1B;
uniform float uGlow2R;
uniform float uGlow2G;
uniform float uGlow2B;
uniform float uGlow3R;
uniform float uGlow3G;
uniform float uGlow3B;

// The three drifting glows, each one accent hue family mixed into the page.
// The peak factor stays above 1 on purpose so a glow reads as light rather
// than as paint, and the result is clamped so it cannot blow out to white and
// take the text with it.
float3 glowAt(float r, float g, float b, float2 p, float2 center) {
    float d = length(p - center);
    return float3(r, g, b) * (0.35 / (d * 3.0 + 0.50));
}

half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float2 p = uv - 0.5;
    p.x *= iResolution.x / iResolution.y;
    float t = iTime * 0.3;

    float3 col = float3(uBaseR, uBaseG, uBaseB);

    col += glowAt(uGlow1R, uGlow1G, uGlow1B, p, float2(0.45 + 0.20 * sin(t), 0.30 + 0.18 * cos(t * 0.8)));
    col += glowAt(uGlow2R, uGlow2G, uGlow2B, p, float2(-0.50 + 0.20 * cos(t * 0.7), -0.30 + 0.20 * sin(t * 0.9)));
    col += glowAt(uGlow3R, uGlow3G, uGlow3B, p, float2(0.02, 0.55 + 0.22 * sin(t * 1.1)));

    float vignette = 1.0 - 0.45 * length(p * 1.25);
    return half4(clamp(col * vignette, 0.0, 1.0), 1.0);
}`
