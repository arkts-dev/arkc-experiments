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

import { Easing, EasingCurve } from 'arkui.incremental.runtime'
import { XmlElement } from 'arktsx.xml'

/**
 * Minimal CSS engine for the animated-card corpus: `@keyframes`, `animation`
 * shorthand, `transform` / `transform-origin`, and the four animated
 * properties the cards actually use (opacity, transform, stroke-dashoffset,
 * filter:brightness). Full CSS cascade, `@media`, and `steps()` are out of
 * scope; this parses exactly what the generated SVGs emit.
 */

// --- transforms -----------------------------------------------------------------

export enum SvgTransformKind {
    Translate = 0,
    Scale = 1,
    Rotate = 2,
    Matrix = 3,
}

/** A 2D affine transform op. Coeff layout is Skia's: a=scaleX, c=skewX, e=transX; b=skewY, d=scaleY, f=transY. */
export class SvgTransform {
    readonly kind: SvgTransformKind
    a: float = 1
    b: float = 0
    c: float = 0
    d: float = 1
    e: float = 0
    f: float = 0

    private constructor(kind: SvgTransformKind) {
        this.kind = kind
    }

    static translate(tx: float, ty: float): SvgTransform {
        const t = new SvgTransform(SvgTransformKind.Translate)
        t.e = tx
        t.f = ty
        return t
    }

    static scale(sx: float, sy: float): SvgTransform {
        const t = new SvgTransform(SvgTransformKind.Scale)
        t.a = sx
        t.d = sy
        return t
    }

    static rotate(degrees: float): SvgTransform {
        const t = new SvgTransform(SvgTransformKind.Rotate)
        t.a = degrees
        return t
    }

    static matrix(a: float, b: float, c: float, d: float, e: float, f: float): SvgTransform {
        const t = new SvgTransform(SvgTransformKind.Matrix)
        t.a = a
        t.b = b
        t.c = c
        t.d = d
        t.e = e
        t.f = f
        return t
    }
}

/** Parses an SVG `transform` attribute or a CSS `transform` declaration value. */
export function parseSvgTransform(text: string | undefined): SvgTransform[] {
    const result: SvgTransform[] = []
    if (text === undefined) return result
    const s = text.trim()
    if (s.length === 0) return result
    let i = 0
    while (i < s.length) {
        const open = s.indexOf("(", i)
        if (open < 0) break
        let nameStart = open - 1
        while (nameStart >= 0 && isTransformNameCode(s.charCodeAt(nameStart))) nameStart--
        const name = s.substring(nameStart + 1, open).trim().toLowerCase()
        const close = s.indexOf(")", open)
        if (close < 0) break
        const args = s.substring(open + 1, close)
        const values = parseNumberList(args)
        if (name === "translate") {
            result.push(SvgTransform.translate(values.length > 0 ? values[0] : 0, values.length > 1 ? values[1] : 0))
        } else if (name === "translatex") {
            result.push(SvgTransform.translate(values.length > 0 ? values[0] : 0, 0))
        } else if (name === "translatey") {
            result.push(SvgTransform.translate(0, values.length > 0 ? values[0] : 0))
        } else if (name === "scale") {
            const sx = values.length > 0 ? values[0] : 1.0f
            const sy = values.length > 1 ? values[1] : sx
            result.push(SvgTransform.scale(sx, sy))
        } else if (name === "rotate") {
            result.push(SvgTransform.rotate(values.length > 0 ? values[0] : 0))
        } else if (name === "matrix" && values.length >= 6) {
            result.push(SvgTransform.matrix(values[0], values[1], values[2], values[3], values[4], values[5]))
        }
        i = close + 1
    }
    return result
}

// --- CSS model ----------------------------------------------------------------

export class CssKeyframes {
    readonly stops: CssKeyframeStop[] = []
}

export class CssKeyframeStop {
    readonly offset: float // 0..1
    readonly declarations: Map<string, string>
    /** Lazily-parsed `transform` value (cached to avoid per-frame re-parsing). */
    parsedTransforms: SvgTransform[] | undefined = undefined
    private readonly parsedNumeric: Map<string, float> = new Map<string, float>()

    constructor(offset: float, declarations: Map<string, string>) {
        this.offset = offset
        this.declarations = declarations
    }

    /** Lazily parses and caches a numeric declaration (`filter` unpacks brightness). */
    numeric(propName: string, base: float): float {
        const raw = this.declarations.get(propName)
        if (raw === undefined) return base
        const cached = this.parsedNumeric.get(propName)
        if (cached !== undefined) return cached
        const value = propName === "filter" ? brightnessFactor(raw, base) : parseFloatValue(raw)
        this.parsedNumeric.set(propName, value)
        return value
    }
}

export class CssRule {
    readonly selector: string
    readonly declarations: Map<string, string>
    constructor(selector: string, declarations: Map<string, string>) {
        this.selector = selector
        this.declarations = declarations
    }
}

export class CssStyleSheet {
    readonly keyframes: Map<string, CssKeyframes> = new Map<string, CssKeyframes>()
    readonly rules: CssRule[] = []
}

export enum EasingKind {
    Linear = 0,
    Ease = 1,
    EaseIn = 2,
    EaseOut = 3,
    EaseInOut = 4,
}

export class CssAnimationSpec {
    name: string = ""
    durationMs: float = 0
    delayMs: float = 0
    easing: EasingKind = EasingKind.Linear
    iterations: float = 1 // -1 = infinite
    reverse: boolean = false
}

/** A single animated property bound to an element. */
export class PropertyAnimation {
    readonly property: SvgAnimProperty
    readonly keyframes: CssKeyframes
    readonly spec: CssAnimationSpec
    constructor(property: SvgAnimProperty, keyframes: CssKeyframes, spec: CssAnimationSpec) {
        this.property = property
        this.keyframes = keyframes
        this.spec = spec
    }
}

export enum SvgAnimProperty {
    Opacity = 0,
    Transform = 1,
    StrokeDashOffset = 2,
    Brightness = 3,
}

// --- parsing ------------------------------------------------------------------

export function parseCss(text: string): CssStyleSheet {
    const sheet = new CssStyleSheet()
    let i = 0
    const s = text
    while (i < s.length) {
        while (i < s.length && isCssWhitespace(s.charCodeAt(i))) i++
        if (i >= s.length) break
        if (s.startsWith("@keyframes", i)) {
            i += "@keyframes".length
            while (i < s.length && isCssWhitespace(s.charCodeAt(i))) i++
            const nameStart = i
            while (i < s.length && s.charCodeAt(i) !== 123 && !isCssWhitespace(s.charCodeAt(i))) i++
            const name = s.substring(nameStart, i).trim()
            while (i < s.length && s.charCodeAt(i) !== 123) i++
            if (i >= s.length) break
            const block = readBlock(s, i)
            i = block.next
            sheet.keyframes.set(name, parseKeyframes(block.content))
        } else if (s.charCodeAt(i) === 125) {
            i++
        } else {
            const selectorStart = i
            while (i < s.length && s.charCodeAt(i) !== 123 && s.charCodeAt(i) !== 125) i++
            const selector = s.substring(selectorStart, i).trim()
            if (i < s.length && s.charCodeAt(i) === 123) {
                const block = readBlock(s, i)
                i = block.next
                if (selector.length > 0) {
                    sheet.rules.push(new CssRule(selector, parseDeclarations(block.content)))
                }
            } else if (i < s.length) {
                i++
            }
        }
    }
    return sheet
}

function parseKeyframes(body: string): CssKeyframes {
    const keyframes = new CssKeyframes()
    let i = 0
    const s = body
    while (i < s.length) {
        while (i < s.length && isCssWhitespace(s.charCodeAt(i))) i++
        if (i >= s.length) break
        const offsetsStart = i
        while (i < s.length && s.charCodeAt(i) !== 123) i++
        const offsetsText = s.substring(offsetsStart, i).trim()
        if (i >= s.length) break
        const block = readBlock(s, i)
        i = block.next
        const declarations = parseDeclarations(block.content)
        const offsets = parseOffsets(offsetsText)
        for (let k = 0; k < offsets.length; k++) {
            keyframes.stops.push(new CssKeyframeStop(offsets[k], declarations))
        }
    }
    // `@keyframes` may group offsets (e.g. `0%,100%{...}50%{...}`), producing
    // stops out of offset order; the sampler assumes ascending offsets.
    keyframes.stops.sort((a: CssKeyframeStop, b: CssKeyframeStop) =>
        a.offset < b.offset ? -1 : (a.offset > b.offset ? 1 : 0))
    return keyframes
}

function parseOffsets(text: string): float[] {
    const result: float[] = []
    const parts = text.split(",")
    for (let i = 0; i < parts.length; i++) {
        const t = parts[i].trim()
        if (t.length === 0) continue
        if (t === "from") {
            result.push(0)
        } else if (t === "to") {
            result.push(1)
        } else {
            result.push(parseFloatValue(t) / 100f)
        }
    }
    return result
}

export function parseDeclarations(body: string): Map<string, string> {
    const result = new Map<string, string>()
    const parts = body.split(";")
    for (let i = 0; i < parts.length; i++) {
        const decl = parts[i].trim()
        if (decl.length === 0) continue
        const colon = decl.indexOf(":")
        if (colon < 0) continue
        const name = decl.substring(0, colon).trim().toLowerCase()
        const value = decl.substring(colon + 1).trim()
        if (name.length > 0) result.set(name, value)
    }
    return result
}

/** Parses the `animation` shorthand into a {@link CssAnimationSpec}. */
export function parseAnimationShorthand(text: string): CssAnimationSpec | undefined {
    const spec = new CssAnimationSpec()
    const tokens = text.split(" ")
    let nameFound = false
    let durationFound = false
    for (let i = 0; i < tokens.length; i++) {
        const t = tokens[i].trim()
        if (t.length === 0) continue
        if (t === "infinite") {
            spec.iterations = -1
        } else if (t === "reverse" || t === "alternate-reverse") {
            spec.reverse = true
        } else if (isEasingKeyword(t)) {
            spec.easing = parseEasingKind(t)
        } else if (isTimeToken(t)) {
            if (!durationFound) {
                spec.durationMs = timeToMs(t)
                durationFound = true
            } else {
                spec.delayMs = timeToMs(t)
            }
        } else if (!nameFound) {
            spec.name = t
            nameFound = true
        }
        // Numeric iteration counts other than "infinite" are rare in the corpus; ignore.
    }
    if (!nameFound) return undefined
    return spec
}

function isEasingKeyword(t: string): boolean {
    return t === "linear" || t === "ease" || t === "ease-in" || t === "ease-out" || t === "ease-in-out"
}

function parseEasingKind(t: string): EasingKind {
    if (t === "ease-in") return EasingKind.EaseIn
    if (t === "ease-out") return EasingKind.EaseOut
    if (t === "ease-in-out") return EasingKind.EaseInOut
    if (t === "ease") return EasingKind.Ease
    return EasingKind.Linear
}

function isTimeToken(t: string): boolean {
    if (t.endsWith("ms") || t.endsWith("s")) {
        const num = t.substring(0, t.length - (t.endsWith("ms") ? 2 : 1))
        return !isNaN(parseFloatValue(num))
    }
    return false
}

function timeToMs(t: string): float {
    if (t.endsWith("ms")) return parseFloatValue(t.substring(0, t.length - 2))
    return parseFloatValue(t.substring(0, t.length - 1)) * 1000f
}

// --- selector matching ---------------------------------------------------------

export function resolveElementDeclarations(element: XmlElement, sheet: CssStyleSheet): Map<string, string> {
    const matched: CssRule[] = []
    for (let i = 0; i < sheet.rules.length; i++) {
        if (matchesSelector(sheet.rules[i].selector, element)) matched.push(sheet.rules[i])
    }
    // Sort ascending by specificity so higher-specificity rules apply last.
    matched.sort((a: CssRule, b: CssRule) => specificity(a.selector) - specificity(b.selector))
    const result = new Map<string, string>()
    for (let i = 0; i < matched.length; i++) {
        mergeInto(result, matched[i].declarations)
    }
    const inline = element.attribute("style")
    if (inline !== undefined) mergeInto(result, parseDeclarations(inline))
    return result
}

function mergeInto(target: Map<string, string>, source: Map<string, string>): void {
    source.forEach((value: string, key: string) => { target.set(key, value) })
}

function matchesSelector(selector: string, element: XmlElement): boolean {
    const sel = selector.trim()
    if (sel.startsWith(".")) return hasClass(element, sel.substring(1))
    if (sel.startsWith("#")) return element.attribute("id") === sel.substring(1)
    const dot = sel.indexOf(".")
    if (dot < 0) return element.name.toLowerCase() === sel.toLowerCase()
    // tag.class — split on '.' and check tag + class.
    const tag = sel.substring(0, dot).toLowerCase()
    const cls = sel.substring(dot + 1)
    return element.name.toLowerCase() === tag && hasClass(element, cls)
}

function hasClass(element: XmlElement, cls: string): boolean {
    const classAttr = element.attribute("class")
    if (classAttr === undefined) return false
    const parts = classAttr.split(" ")
    for (let i = 0; i < parts.length; i++) {
        if (parts[i] === cls) return true
    }
    return false
}

function specificity(selector: string): int {
    let score = 0
    if (selector.indexOf("#") >= 0) score += 100
    if (selector.indexOf(".") >= 0) score += 10
    // tag selector contributes 1; rough but adequate for the corpus.
    const tagPart = selector.split(".")[0].split("#")[0].trim()
    if (tagPart.length > 0 && tagPart !== "*") score += 1
    return score
}

// --- animation sampling ---------------------------------------------------------

/**
 * Computes the animation's normalized progress (0..1) at `elapsed` ms,
 * honoring delay, duration, iteration count and direction. Returns a value
 * `>= 1` once a finite animation has completed (so `fill` is effectively
 * "hold the last keyframe").
 */
export function animationProgress(spec: CssAnimationSpec, elapsed: float): float {
    if (spec.durationMs <= 0) return spec.reverse ? 0 : 1
    const active = elapsed - spec.delayMs
    // `animation-direction: reverse` plays the keyframes backwards (100% → 0%).
    if (active < 0) return spec.reverse ? 1 : 0
    if (spec.iterations < 0) {
        // infinite: wrap
        const wrapped = active % spec.durationMs
        const progress = wrapped / spec.durationMs
        return spec.reverse ? 1 - progress : progress
    }
    const total = spec.durationMs * spec.iterations
    if (active >= total) return spec.reverse ? 0 : 1
    const local = active % spec.durationMs
    const progress = local / spec.durationMs
    return spec.reverse ? 1 - progress : progress
}

function applyEasing(kind: EasingKind, t: float): float {
    const curve = easingCurve(kind)
    return curve(t).toFloat()
}

function easingCurve(kind: EasingKind): EasingCurve {
    switch (kind) {
        case EasingKind.Ease: return Easing.Ease
        case EasingKind.EaseIn: return Easing.EaseIn
        case EasingKind.EaseOut: return Easing.EaseOut
        case EasingKind.EaseInOut: return Easing.EaseInOut
        default: return Easing.Linear
    }
}

/** Samples an `opacity` animation at `elapsed`; `base` is the static attribute value. */
export function sampleOpacity(anim: PropertyAnimation, elapsed: float, base: float): float {
    return sampleNumeric(anim.keyframes, "opacity", elapsed, base, anim.spec)
}

/** Samples a `stroke-dashoffset` animation. */
export function sampleDashOffset(anim: PropertyAnimation, elapsed: float, base: float): float {
    return sampleNumeric(anim.keyframes, "stroke-dashoffset", elapsed, base, anim.spec)
}

/** Samples a `filter:brightness(...)` animation; returns the brightness factor (1 = identity). */
export function sampleBrightness(anim: PropertyAnimation, elapsed: float, base: float): float {
    return sampleNumeric(anim.keyframes, "filter", elapsed, base, anim.spec)
}

/** Samples a `transform` animation; `base` is the parsed static transform list. */
export function sampleTransform(anim: PropertyAnimation, elapsed: float, base: SvgTransform[]): SvgTransform[] {
    const progress = animationProgress(anim.spec, elapsed)
    const stops = anim.keyframes.stops
    if (stops.length === 0) return base
    const from = findStop(stops, progress, true)
    const to = findStop(stops, progress, false)
    const fromTransforms = parsedTransforms(from)
    const toTransforms = parsedTransforms(to)
    let t: float = 0f
    if (to.offset > from.offset) t = (progress - from.offset) / (to.offset - from.offset)
    t = applyEasing(anim.spec.easing, t)
    const interpolated = interpolateTransformLists(fromTransforms, toTransforms, t)
    return interpolated.length > 0 ? interpolated : base
}

function sampleNumeric(keyframes: CssKeyframes, propName: string, elapsed: float, base: float, spec: CssAnimationSpec): float {
    const progress = animationProgress(spec, elapsed)
    const stops = keyframes.stops
    if (stops.length === 0) return base
    const from = findStop(stops, progress, true)
    const to = findStop(stops, progress, false)
    const fromValue = from.numeric(propName, base)
    const toValue = to.numeric(propName, base)
    let t: float = 0f
    if (to.offset > from.offset) t = (progress - from.offset) / (to.offset - from.offset)
    t = applyEasing(spec.easing, t)
    return lerpF(fromValue, toValue, t)
}

function findStop(stops: CssKeyframeStop[], progress: float, wantFrom: boolean): CssKeyframeStop {
    // Stops are emitted in ascending offset order; locate the surrounding bracket.
    let from = stops[0]
    let to = stops[stops.length - 1]
    for (let i = 0; i < stops.length; i++) {
        if (stops[i].offset <= progress) from = stops[i]
    }
    for (let i = 0; i < stops.length; i++) {
        if (stops[i].offset >= progress) {
            to = stops[i]
            break
        }
    }
    return wantFrom ? from : to
}

/** Lazily parses a keyframe stop's `transform` declaration. */
function parsedTransforms(stop: CssKeyframeStop): SvgTransform[] {
    let result = stop.parsedTransforms
    if (result === undefined) {
        result = parseSvgTransform(stop.declarations.get("transform"))
        stop.parsedTransforms = result
    }
    return result
}

function brightnessFactor(filterText: string, base: float): float {
    const open = filterText.indexOf("brightness(")
    if (open < 0) return base
    const close = filterText.indexOf(")", open)
    if (close < 0) return base
    return parseFloatValue(filterText.substring(open + "brightness(".length, close))
}

// --- transform interpolation ------------------------------------------------------

export function interpolateTransformLists(from: SvgTransform[], to: SvgTransform[], t: float): SvgTransform[] {
    if (from.length === 0) return to
    if (to.length === 0) return from
    const count = Math.max(from.length, to.length)
    const result: SvgTransform[] = []
    for (let i = 0; i < count; i++) {
        const a = i < from.length ? from[i] : from[from.length - 1]
        const b = i < to.length ? to[i] : to[to.length - 1]
        result.push(interpolateTransform(a, b, t))
    }
    return result
}

function interpolateTransform(a: SvgTransform, b: SvgTransform, t: float): SvgTransform {
    if (a.kind !== b.kind) return t < 0.5 ? a : b
    if (a.kind === SvgTransformKind.Translate) return SvgTransform.translate(lerpF(a.e, b.e, t), lerpF(a.f, b.f, t))
    if (a.kind === SvgTransformKind.Scale) return SvgTransform.scale(lerpF(a.a, b.a, t), lerpF(a.d, b.d, t))
    if (a.kind === SvgTransformKind.Rotate) return SvgTransform.rotate(lerpF(a.a, b.a, t))
    return SvgTransform.matrix(
        lerpF(a.a, b.a, t), lerpF(a.b, b.b, t), lerpF(a.c, b.c, t),
        lerpF(a.d, b.d, t), lerpF(a.e, b.e, t), lerpF(a.f, b.f, t))
}

// --- numeric helpers ----------------------------------------------------------------

export function lerpF(from: float, to: float, t: float): float {
    return from + (to - from) * t
}

export function clampF(value: float, min: float, max: float): float {
    if (value < min) return min
    if (value > max) return max
    return value
}

/** Strips trailing CSS units (`px`, `%`, `deg`, `ms`, `s`) and parses a float. */
export function parseFloatValue(token: string): float {
    let t = token.trim()
    let end = t.length
    while (end > 0 && isUnitCode(t.charCodeAt(end - 1))) end--
    if (end <= 0) return 0
    return parseFloat(t.substring(0, end)).toFloat()
}

function isUnitCode(code: number): boolean {
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || code === 37 /* % */
}

function parseNumberList(args: string): float[] {
    const result: float[] = []
    let i = 0
    const s = args
    while (i < s.length) {
        while (i < s.length && (isCssWhitespace(s.charCodeAt(i)) || s.charCodeAt(i) === 44)) i++
        const start = i
        while (i < s.length && !isCssWhitespace(s.charCodeAt(i)) && s.charCodeAt(i) !== 44) i++
        if (i > start) result.push(parseFloatValue(s.substring(start, i)))
    }
    return result
}

function isTransformNameCode(code: number): boolean {
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122)
}

function isCssWhitespace(code: number): boolean {
    return code === 32 || code === 9 || code === 10 || code === 13
}

/** Reads a `{ ... }` block starting at `openBraceIdx` (pointing at `{`). */
class CssBlock {
    readonly content: string
    readonly next: int
    constructor(content: string, next: int) {
        this.content = content
        this.next = next
    }
}

function readBlock(s: string, openBraceIdx: int): CssBlock {
    let depth = 0
    let i = openBraceIdx
    const start = openBraceIdx + 1
    while (i < s.length) {
        const c = s.charCodeAt(i)
        if (c === 123) depth++
        else if (c === 125) {
            depth--
            if (depth === 0) return new CssBlock(s.substring(start, i), i + 1)
        }
        i++
    }
    return new CssBlock(s.substring(start), s.length)
}
