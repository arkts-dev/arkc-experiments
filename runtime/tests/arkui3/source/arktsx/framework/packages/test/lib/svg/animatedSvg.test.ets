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

import { Assert } from "@koalaui/harness"
import {
    EasingKind,
    PropertyAnimation,
    SvgAnimProperty,
    SvgNodeKind,
    buildSvgDocument,
    parseAnimationShorthand,
    parseCss,
    parseSvgColor,
    parseSvgTransform,
    sampleDashOffset,
    sampleOpacity,
    SvgPaintKind,
    SvgTransformKind,
} from "../../../../lib/graphics/svg"
import { parseXml, XmlElement } from "arktsx.xml"

/**
 * A diagram as the geometry plugin's `svg-animate.ts` emits it, verbatim from a
 * two-element figure. The two halves of the feature meet here: that pass owns
 * `class='gd-N'` and the stylesheet, this renderer owns what they mean, and the
 * fixture is copied rather than written so a change to one shows up as a failure
 * in the other.
 *
 * What the pass does to `asy`'s output beyond animating it: the `<svg>` root is
 * re-anchored to a viewBox at the origin, with dvisvgm's page offset moved onto
 * the root's `transform`. That is not cosmetic here — see the viewBox asserts.
 *
 * The label is the interesting part. `asy` draws each glyph once in `<defs>` and
 * places letters with `<use xlink:href='#glyph' x= y=>`, and `<use>` falls
 * through to an empty group here — so the plugin expands the reference into the
 * glyph path with the placement as its `transform`, and the glyph inherits the
 * sentinel fill of the `<g>` that used to hold the `<use>`.
 */
const GEOMETRY_DRAW_ON_SVG = "<svg version='1.1' xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink'" +
    " width='53.7152pt' height='53.7152pt' viewBox='0 0 53.7152 53.7152'>" +
    '<style>@keyframes gd-draw{from{stroke-dashoffset:10000}to{stroke-dashoffset:0}}' +
    '@keyframes gd-fade-0{from{opacity:0}to{opacity:1}}' +
    '.gd-0{stroke-dasharray:10000;animation:gd-draw 600ms linear 0ms}' +
    '.gd-1{animation:gd-fade-0 260ms linear 110ms}' +
    '.gd-2{animation:gd-fade-0 260ms linear 220ms}</style>' +
    '<defs>\n\n</defs>' +
    "<g transform='translate(-68.008898,-229.162421)'>" +
    "<g transform='matrix(1 0 0 1 5 45)'>" +
    "<path class='gd-0' d='M0 0L20 0L20-30Z' fill='none' stroke='#ff0001' stroke-linecap='round'/></g>" +
    "<g transform='matrix(1 0 0 1 5 45)'>" +
    "<circle class='gd-1' cx='20' cy='-30' fill='#ff0001' r='1.5'/></g>" +
    "<g fill='#ff0001'>" +
    "<path class='gd-2' d='M4.112726-7.570907H3.152726L.305454 0H1.112727L1.952727-2.225454H5.127271L5.956362 0H6.959998L4.112726-7.570907Z'" +
    " transform='translate(21,-28)'/></g></g></svg>"

const ANIMATED_SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 100 100">' +
    '<defs><linearGradient id="g1" gradientUnits="objectBoundingBox" x1="0" y1="0" x2="1" y2="1">' +
    '<stop offset="0%" stop-color="hsl(189, 50%, 50%)"/><stop offset="100%" stop-color="hsl(189, 50%, 30%)"/></linearGradient></defs>' +
    '<style>@keyframes pulse{0%,100%{opacity:1}50%{opacity:0.6}} .dot{animation:pulse 3s ease-in-out infinite}</style>' +
    '<rect width="100" height="100" fill="url(#g1)"/>' +
    '<circle class="dot" cx="50" cy="50" r="20" fill="red"/></svg>'

export async function testAnimatedSvg(): Promise<void> {
    testParser()
    testCss()
    testAnimationShorthand()
    testTransforms()
    testScene()
    testSampling()
    testGeometryDrawOn()
    console.log("[TEST] Animated SVG tests completed successfully")
}

function testParser(): void {
    const root = parseXml(ANIMATED_SVG)
    // @SuppressWarnings("constant-condition")
    Assert.isTrue(root !== undefined, "root element should parse")
    // @SuppressWarnings("constant-condition")
    if (root === undefined) return
    Assert.equal(root.name, "svg", "root tag")
    Assert.equal(root.attribute("viewBox"), "0 0 100 100", "viewBox attribute")
    // style element captured as raw text, not parsed as children
    const styles = root.descendants("style")
    Assert.isTrue(styles.length > 0, "style element present")
    Assert.isTrue(styles[0].textContent().indexOf("@keyframes") >= 0, "style text has keyframes")
}

function testCss(): void {
    const sheet = parseCss("@keyframes pulse{0%,100%{opacity:1}50%{opacity:0.6}} .dot{animation:pulse 3s ease-in-out infinite}")
    Assert.isTrue(sheet.keyframes.has("pulse"), "keyframes registered")
    const kf = sheet.keyframes.get("pulse")
    Assert.isTrue(kf !== undefined, "keyframes found")
    Assert.equal(kf!.stops.length, 3, "three stops (0%,100%,50%)")
    Assert.equal(sheet.rules.length, 1, "one rule")
    Assert.equal(sheet.rules[0].selector, ".dot", "rule selector")
}

function testAnimationShorthand(): void {
    const spec = parseAnimationShorthand("pulse 3s ease-in-out infinite")
    Assert.isTrue(spec !== undefined, "shorthand parsed")
    Assert.equal(spec!.name, "pulse", "animation name")
    Assert.equal(spec.durationMs, 3000f, "duration 3000ms")
    Assert.equal(spec.easing, EasingKind.EaseInOut, "easing")
    Assert.equal(spec.iterations, -1f, "infinite iterations")

    const delayed = parseAnimationShorthand("drift 4s ease-in-out 1s infinite")
    Assert.equal(delayed!.delayMs, 1000f, "delay 1000ms")
    const reversed = parseAnimationShorthand("drift 4s ease-in-out infinite reverse")
    Assert.isTrue(reversed!.reverse, "reverse direction")
}

function testTransforms(): void {
    const t = parseSvgTransform("translate(5,5) rotate(360deg) scale(1.1)")
    Assert.equal(t.length, 3, "three transforms")
    Assert.equal(t[0].kind, SvgTransformKind.Translate, "translate kind")
    Assert.equal(t[0].e, 5f, "translate x")
    Assert.equal(t[1].kind, SvgTransformKind.Rotate, "rotate kind")
    Assert.equal(t[1].a, 360f, "rotate degrees")
    Assert.equal(t[2].kind, SvgTransformKind.Scale, "scale kind")

    const y = parseSvgTransform("translateY(-3px)")
    Assert.equal(y.length, 1, "translateY single")
    Assert.equal(y[0].f, -3f, "translateY value")
}

function testScene(): void {
    const root = parseXml(ANIMATED_SVG)
    // @SuppressWarnings("constant-condition")
    Assert.isTrue(root !== undefined, "root parsed")
    // @SuppressWarnings("constant-condition")
    if (root === undefined) return
    const doc = buildSvgDocument(root, parseCss(collectStyle(root)))
    Assert.isTrue(doc.root !== undefined, "document root")
    Assert.isTrue(doc.hasAnimation, "document has animation")
    Assert.isTrue(doc.infinite, "document animation is infinite")
    Assert.isTrue(doc.gradients.has("g1"), "gradient registered")
    const rect = doc.root!.children[0]
    Assert.equal(rect.kind, SvgNodeKind.Rect, "first child is rect")
    const circle = doc.root!.children[1]
    Assert.equal(circle.kind, SvgNodeKind.Circle, "second child is circle")
    Assert.isTrue(circle.animations.length > 0, "circle has animation")
    Assert.equal(circle.animations[0].property, SvgAnimProperty.Opacity, "animated opacity")
}

function testSampling(): void {
    const kf = parseCss("@keyframes fade{0%{opacity:1}100%{opacity:0}}").keyframes.get("fade")
    Assert.isTrue(kf !== undefined, "keyframes found")
    const spec = parseAnimationShorthand("fade 1000ms linear infinite")
    Assert.isTrue(spec !== undefined, "spec found")
    const anim = new PropertyAnimation(SvgAnimProperty.Opacity, kf!, spec!)
    const at0 = sampleOpacity(anim, 0, 1)
    const at500 = sampleOpacity(anim, 500, 1)
    Assert.equal(at0, 1f, "opacity at t=0")
    Assert.isTrue(at500 > 0.49 && at500 < 0.51, "opacity at t=500ms is ~0.5")

    // Grouped offsets (`0%,100%` before `50%`) must still bracket correctly.
    const grouped = parseCss("@keyframes pulse{0%,100%{opacity:1}50%{opacity:0.3}}").keyframes.get("pulse")
    Assert.isTrue(grouped !== undefined, "grouped keyframes found")
    Assert.equal(grouped!.stops[0].offset, 0f, "stops sorted ascending")
    Assert.equal(grouped.stops[1].offset, 0.5f, "middle stop in order")
    Assert.equal(grouped.stops[2].offset, 1f, "last stop in order")
    const pulseSpec = parseAnimationShorthand("pulse 2000ms linear infinite")
    const pulse = new PropertyAnimation(SvgAnimProperty.Opacity, grouped, pulseSpec!)
    // progress 0.25 sits between 0% (1.0) and 50% (0.3) => lerp 1->0.3 at t=0.5 = 0.65
    const mid = sampleOpacity(pulse, 500, 1)
    Assert.isTrue(mid > 0.64 && mid < 0.66, "grouped keyframe midpoint interpolates to ~0.65")

    // `animation-direction: reverse` plays keyframes backwards (100% → 0%).
    const reverseSpec = parseAnimationShorthand("fade 1000ms linear infinite reverse")
    Assert.isTrue(reverseSpec !== undefined, "reverse spec found")
    const reverseAnim = new PropertyAnimation(SvgAnimProperty.Opacity, kf, reverseSpec!)
    Assert.equal(sampleOpacity(reverseAnim, 0, 1), 0f, "reverse starts at the 100% value")
    Assert.equal(sampleOpacity(reverseAnim, 250, 1), 0.25f, "reverse inverts the progress (t=250ms -> opacity 0.25)")
}

function testGeometryDrawOn(): void {
    const root = parseXml(GEOMETRY_DRAW_ON_SVG)
    // @SuppressWarnings("constant-condition")
    Assert.isTrue(root !== undefined, "geometry root parses")
    // @SuppressWarnings("constant-condition")
    if (root === undefined) return
    const doc = buildSvgDocument(root, parseCss(collectStyle(root)))

    // Finite, so the frame clock freezes when the cascade is over: a diagram is
    // not a loop, and a clock that never stops repaints the surface forever.
    Assert.isTrue(doc.hasAnimation, "geometry document animates")
    Assert.isTrue(!doc.infinite, "geometry cascade is finite")
    Assert.equal(doc.maxEnd, 600f, "the clock runs to the longest element, not the last")

    // The figure is laid out against a viewBox whose origin is zero, with the
    // shift dvisvgm's page offset used to be carried by the viewBox alone.
    // `intrinsicWidth` reads those four numbers as two corners, so a non-zero
    // origin gives it a canvas of negative height to draw the figure into.
    Assert.equal(doc.viewBox.length, 4, "viewBox parsed")
    Assert.equal(doc.viewBox[0], 0f, "viewBox origin x")
    Assert.equal(doc.viewBox[1], 0f, "viewBox origin y")
    Assert.equal(doc.viewBox[2], 53.7152f, "viewBox width")
    Assert.equal(doc.viewBox[3], 53.7152f, "viewBox height")
    // The whole figure sits inside one group carrying that shift, so it is the
    // only child of the root and everything below is one level deeper.
    const figure = doc.root!.children[0]
    Assert.equal(figure.kind, SvgNodeKind.Group, "the figure is one group")
    Assert.equal(figure.transform.length, 1, "group carries the page shift")
    Assert.equal(figure.transform[0].kind, SvgTransformKind.Translate, "shift is a translate")
    Assert.equal(figure.transform[0].e, -68.008898f, "shift x")
    Assert.equal(figure.transform[0].f, -229.162421f, "shift y")

    const outline = figure.children[0].children[0]
    Assert.equal(outline.kind, SvgNodeKind.Path, "outline is a path")
    // The dash arrives through the class, never as an attribute: it exists only
    // to give `stroke-dashoffset` something to be offset against, which is why
    // a renderer without CSS shows an undashed figure rather than none.
    Assert.equal(outline.strokeDashArray.length, 1, "outline is dashed by the stylesheet")
    Assert.equal(outline.strokeDashArray[0], 10000f, "the dash covers any path")
    Assert.isTrue(outline.animations.length > 0, "outline has an animation")
    const draw = outline.animations[0]
    Assert.equal(draw.property, SvgAnimProperty.StrokeDashOffset, "outline animates the dash offset")
    // Undrawn for the length of its own delay, drawn at the end of it.
    Assert.equal(sampleDashOffset(draw, 0, outline.strokeDashOffset), 10000f, "path starts undrawn")
    Assert.equal(sampleDashOffset(draw, 600, outline.strokeDashOffset), 0f, "path ends drawn")
    const midway = sampleDashOffset(draw, 300, outline.strokeDashOffset)
    Assert.isTrue(midway > 4999f && midway < 5001f, "path draws through halfway")

    const label = figure.children[2].children[0]
    Assert.equal(label.kind, SvgNodeKind.Path, "label is the inlined glyph, not a <use>")
    Assert.equal(label.transform.length, 1, "label placement is a single transform")
    Assert.equal(label.transform[0].kind, SvgTransformKind.Translate, "placement is a translate")
    Assert.equal(label.transform[0].e, 21f, "label x")
    Assert.equal(label.transform[0].f, -28f, "label y")
    // The fill is what the client substitutes a themed colour for. A label that
    // lost it is still drawn — just in whatever the renderer defaults to.
    Assert.equal(label.fill.kind, SvgPaintKind.Color, "label fill is a colour")
    Assert.equal(label.fill.color.value, parseSvgColor("#ff0001")!.value, "label keeps the sentinel fill")
}

function collectStyle(root: XmlElement): string {
    let result = ""
    const styles = root.descendants("style")
    for (let i = 0; i < styles.length; i++) {
        result = result + styles[i].textContent()
    }
    return result
}
