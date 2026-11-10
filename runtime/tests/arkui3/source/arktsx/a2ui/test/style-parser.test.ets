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
import { Assert } from "@koalaui/harness"
import { parseStyles, StyleProperties, PerSideLengths, PerCornerRadius, ConstraintSizeProps } from "../lib/styles/styleParser"

function parseStylesJson(jsonStr: string): StyleProperties | undefined {
    return parseStyles(JSON.parseJsonElement(jsonStr))
}

export function testStyleWidth(): void {
    let p = parseStylesJson('{"width": 200}')
    Assert.isDefined(p); Assert.equal(p!.width, 200)

    p = parseStylesJson('{"width": "100vp"}')
    Assert.isDefined(p); Assert.equal(p!.width, "100vp")

    p = parseStylesJson('{"width": "50%"}')
    Assert.isDefined(p); Assert.equal(p!.width, "50%")

    p = parseStylesJson('{"width": "16fp"}')
    Assert.isDefined(p); Assert.equal(p!.width, "16fp")

    p = parseStylesJson('{"width": "matchParent"}')
    Assert.isDefined(p); Assert.equal(p!.width, "matchParent")

    p = parseStylesJson('{"width": "wrapContent"}')
    Assert.isDefined(p); Assert.equal(p!.width, "wrapContent")

    p = parseStylesJson('{"width": -10}')
    Assert.isDefined(p); Assert.isUndefined(p!.width)

    p = parseStylesJson('{"width": "invalid"}')
    Assert.isDefined(p); Assert.isUndefined(p!.width)

    console.log("[TEST] Styles: width/height passed")
}

export function testStyleBackgroundColor(): void {
    let p = parseStylesJson('{"backgroundColor": "#FF0000"}')
    Assert.isDefined(p); Assert.equal(p!.backgroundColor, "#FF0000")

    p = parseStylesJson('{"backgroundColor": "#80FF0000"}')
    Assert.isDefined(p); Assert.equal(p!.backgroundColor, "#80FF0000")

    p = parseStylesJson('{}')
    Assert.isDefined(p); Assert.isUndefined(p!.backgroundColor)

    p = parseStylesJson('{"backgroundColor": "#FFF"}')
    Assert.isDefined(p); Assert.isUndefined(p!.backgroundColor)

    p = parseStylesJson('{"backgroundColor": 123}')
    Assert.isDefined(p); Assert.isUndefined(p!.backgroundColor)

    console.log("[TEST] Styles: backgroundColor passed")
}

export function testStyleMargin(): void {
    let p = parseStylesJson('{"margin": 16}')
    Assert.isDefined(p); Assert.equal(p!.margin, 16)

    p = parseStylesJson('{"margin": {"top": 10, "bottom": 10, "left": 20, "right": 20}}')
    Assert.isDefined(p)
    const m = p!.margin as PerSideLengths
    Assert.equal(m.top, 10); Assert.equal(m.left, 20)

    p = parseStylesJson('{"margin": {"top": 8}}')
    Assert.isDefined(p); Assert.isDefined(p!.margin)

    console.log("[TEST] Styles: margin passed")
}

export function testStylePadding(): void {
    let p = parseStylesJson('{"padding": 12}')
    Assert.isDefined(p); Assert.equal(p!.padding, 12)

    p = parseStylesJson('{}')
    Assert.isDefined(p); Assert.isUndefined(p!.padding)

    console.log("[TEST] Styles: padding passed")
}

export function testStyleBorderRadius(): void {
    let p = parseStylesJson('{"borderRadius": 8}')
    Assert.isDefined(p); Assert.equal(p!.borderRadius, 8)

    p = parseStylesJson('{"borderRadius": {"topLeft": 10, "topRight": 5, "bottomLeft": 5, "bottomRight": 10}}')
    Assert.isDefined(p)
    const br = p!.borderRadius as PerCornerRadius
    Assert.equal(br.topLeft, 10); Assert.equal(br.topRight, 5)

    p = parseStylesJson('{"borderRadius": -5}')
    Assert.isDefined(p); Assert.isUndefined(p!.borderRadius)

    console.log("[TEST] Styles: borderRadius passed")
}

export function testStyleBorderWidth(): void {
    let p = parseStylesJson('{"borderWidth": 2}')
    Assert.isDefined(p); Assert.equal(p!.borderWidth, 2)

    p = parseStylesJson('{"borderWidth": -1}')
    Assert.isDefined(p); Assert.isUndefined(p!.borderWidth)

    console.log("[TEST] Styles: borderWidth passed")
}

export function testStyleBorderColor(): void {
    let p = parseStylesJson('{"borderColor": "#007DFF"}')
    Assert.isDefined(p); Assert.equal(p!.borderColor, "#007DFF")

    p = parseStylesJson('{}')
    Assert.isDefined(p); Assert.isUndefined(p!.borderColor)

    console.log("[TEST] Styles: borderColor passed")
}

export function testStyleLayoutWeight(): void {
    let p = parseStylesJson('{"layoutWeight": 2}')
    Assert.isDefined(p); Assert.equal(p!.layoutWeight, 2)

    p = parseStylesJson('{"layoutWeight": 0}')
    Assert.isDefined(p); Assert.isUndefined(p!.layoutWeight)

    console.log("[TEST] Styles: layoutWeight passed")
}

export function testStyleFlexShrink(): void {
    let p = parseStylesJson('{"flexShrink": 0.5}')
    Assert.isDefined(p); Assert.equal(p!.flexShrink, 0.5)

    p = parseStylesJson('{"flexShrink": -1}')
    Assert.isDefined(p); Assert.equal(p!.flexShrink, 0)

    p = parseStylesJson('{"flexShrink": 5}')
    Assert.isDefined(p); Assert.equal(p!.flexShrink, 1)

    console.log("[TEST] Styles: flexShrink passed")
}

export function testStyleVisibility(): void {
    let p = parseStylesJson('{"visibility": "hidden"}')
    Assert.isDefined(p); Assert.equal(p!.visibility, "hidden")

    p = parseStylesJson('{"visibility": "visible"}')
    Assert.isDefined(p); Assert.equal(p!.visibility, "visible")

    p = parseStylesJson('{"visibility": "none"}')
    Assert.isDefined(p); Assert.equal(p!.visibility, "none")

    p = parseStylesJson('{"visibility": "invalid"}')
    Assert.isDefined(p); Assert.isUndefined(p!.visibility)

    console.log("[TEST] Styles: visibility passed")
}

export function testStyleClip(): void {
    let p = parseStylesJson('{"clip": true}')
    Assert.isDefined(p)
    const clipVal: boolean | undefined = p!.clip
    if (clipVal !== true) throw new Error("clip should be true")

    p = parseStylesJson('{"clip": false}')
    Assert.isDefined(p)
    const clipVal2: boolean | undefined = p!.clip
    if (clipVal2 !== false) throw new Error("clip should be false")

    p = parseStylesJson('{}')
    Assert.isDefined(p); Assert.isUndefined(p!.clip)

    console.log("[TEST] Styles: clip passed")
}

export function testStyleConstraintSize(): void {
    const p = parseStylesJson('{"constraintSize": {"minWidth": 100, "maxWidth": 400, "minHeight": 40}}')
    Assert.isDefined(p)
    const cs = p!.constraintSize as ConstraintSizeProps
    Assert.equal(cs.minWidth, 100); Assert.equal(cs.maxWidth, 400)
    Assert.equal(cs.minHeight, 40); Assert.isUndefined(cs.maxHeight)

    console.log("[TEST] Styles: constraintSize passed")
}

export function testStyleShadow(): void {
    let p = parseStylesJson('{"shadow": {"radius": 16, "color": "#33000000", "offsetX": 0, "offsetY": 4}}')
    Assert.isDefined(p); Assert.isDefined(p!.shadow)

    p = parseStylesJson('{"shadow": "outerFloatingSM"}')
    Assert.isDefined(p); Assert.equal(p!.shadow, "outerFloatingSM")

    console.log("[TEST] Styles: shadow passed")
}

export function testStyleLinearGradient(): void {
    const p = parseStylesJson('{"linearGradient": {"direction": "Right", "colors": [["#667EEA", 0], ["#764BA2", 1]]}}')
    Assert.isDefined(p)
    Assert.isDefined(p!.linearGradient)
    Assert.isDefined(p!.linearGradient!.colors)
    Assert.equal(p!.linearGradient!.colors.length, 2)

    console.log("[TEST] Styles: linearGradient passed")
}

export function testStyleErrorTolerance(): void {
    let p = parseStyles(JSON.parseJsonElement('{"width": true}'))
    Assert.isDefined(p); Assert.isUndefined(p!.width)

    p = parseStyles(JSON.parseJsonElement('{"width": "100px"}'))
    Assert.isDefined(p); Assert.isUndefined(p!.width)

    p = parseStyles(JSON.parseJsonElement('{"backgroundColor": "red"}'))
    Assert.isDefined(p); Assert.isUndefined(p!.backgroundColor)

    p = parseStyles(JSON.parseJsonElement('{}'))
    Assert.isDefined(p)

    console.log("[TEST] Styles: error tolerance passed")
}

export function testStyleComplexFixtures(): void {
    let p = parseStylesJson('{"width": "100%", "padding": 12, "backgroundColor": "#F8FAFC"}')
    Assert.isDefined(p)
    Assert.equal(p!.width, "100%")
    Assert.equal(p!.padding, 12)
    Assert.equal(p!.backgroundColor, "#F8FAFC")

    p = parseStylesJson('{"width": "100%", "height": "wrapContent", "padding": 16, "backgroundColor": "#FFFFFFFF"}')
    Assert.isDefined(p)
    Assert.equal(p!.height, "wrapContent")
    Assert.equal(p!.backgroundColor, "#FFFFFFFF")

    p = parseStyles(undefined)
    Assert.isUndefined(p)

    console.log("[TEST] Styles: complex fixtures passed")
}

export function main(): void {
    testStyleWidth()
    testStyleBackgroundColor()
    testStyleMargin()
    testStylePadding()
    testStyleBorderRadius()
    testStyleBorderWidth()
    testStyleBorderColor()
    testStyleLayoutWeight()
    testStyleFlexShrink()
    testStyleVisibility()
    testStyleClip()
    testStyleConstraintSize()
    testStyleShadow()
    testStyleLinearGradient()
    testStyleComplexFixtures()
    testStyleErrorTolerance()
    console.log("[TEST] All style parser tests completed successfully")
}
