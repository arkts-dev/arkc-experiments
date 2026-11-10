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

// The `style` escape hatch. It is a pure function over a Style object, which is
// the only reason it can be tested here at all: the harness never instantiates a
// component, so anything that lived inside a descriptor would be unobservable.

import { Assert, suite, test } from "@koalaui/harness"
import { Color, Style, TextAlignment, TextStyle } from "arktsx.ui"
import { applyBoxStyle, applyTextStyle, hasBoxKeys, hasTextKeys, parseColorOrUndefined,
    parseStyleProp } from "../lib/index"

/** Applies a hatch spec to a fresh box style, the way a descriptor does. */
function boxOf(spec: string): Style {
    const style: Style = {}
    applyBoxStyle(style, parseStyleProp(spec), true)
    return style
}

/** Applies a hatch spec to a fresh text style, with the fill disallowed. */
function textOf(spec: string): TextStyle {
    const style: TextStyle = {}
    applyTextStyle(style, parseStyleProp(spec))
    return style
}

export function main(): void {
    suite("the style escape hatch") {
        test("a spec that is absent, malformed or not an object is ignored") {
            Assert.isTrue(parseStyleProp("") === undefined)
            Assert.isTrue(parseStyleProp("{") === undefined)
            Assert.isTrue(parseStyleProp("42") === undefined)
            Assert.isTrue(parseStyleProp("[]") === undefined)
            Assert.isTrue(parseStyleProp("{\"padding\": 20}") !== undefined)
        }

        test("a box takes a fill, spacing, size, corners and opacity") {
            Assert.equal(boxOf("{\"background\": \"#FF0000\"}").color?.value, Color.parse("#FF0000").value)
            // backgroundColor is the same slot under the framework's other spelling
            Assert.equal(boxOf("{\"backgroundColor\": \"#00FF00\"}").color?.value, Color.parse("#00FF00").value)
            Assert.equal(boxOf("{\"padding\": 20}").padding?.top, 20)
            Assert.equal(boxOf("{\"height\": 120}").height, 120)
            Assert.isTrue(boxOf("{\"corners\": 10}").corners !== undefined)
            Assert.equal(boxOf("{\"opacity\": 0.5}").opacity, 0.5)
        }

        test("opacity is clamped, and a negative size is refused") {
            Assert.equal(boxOf("{\"opacity\": 2}").opacity, 1.0)
            Assert.equal(boxOf("{\"opacity\": -1}").opacity, 0.0)
            Assert.isTrue(boxOf("{\"height\": -10}").height === undefined)
        }

        test("keys that would defeat layout or measurement are not reachable") {
            const style = boxOf("{\"widthSpec\": \"50%\", \"visible\": false, \"x\": 10}")
            Assert.isTrue(style.widthSpec === undefined)
            Assert.isTrue(style.visible === undefined)
            Assert.isTrue(style.x === undefined)
        }

        test("a text takes a colour, size, weight, spacing, alignment and line cap") {
            const colour = textOf("{\"color\": \"#FFFFFF\"}")
            Assert.equal(colour.foreground?.value, Color.parse("#FFFFFF").value)
            Assert.equal(textOf("{\"fontSize\": 20}").fontSize, 20)
            Assert.isTrue(textOf("{\"fontWeight\": 600}").fontStyle !== undefined)
            Assert.equal(textOf("{\"letterSpacing\": 1.5}").letterSpacing, 1.5)
            Assert.equal(textOf("{\"align\": \"center\"}").textAlign, TextAlignment.Center)
            Assert.equal(textOf("{\"align\": \"end\"}").textAlign, TextAlignment.End)
        }

        // On a Text the single colour slot paints the glyphs, so a fill key there
        // would recolour the letters rather than sit behind them.
        test("a text refuses a fill, whichever spelling it uses") {
            Assert.isTrue(textOf("{\"background\": \"#FF0000\"}").color === undefined)
            Assert.isTrue(textOf("{\"backgroundColor\": \"#FF0000\"}").color === undefined)
            // ...and the box path does not, so the rule is the target, not the key
            Assert.isTrue(boxOf("{\"background\": \"#FF0000\"}").color !== undefined)
        }

        test("a line cap carries its overflow mode") {
            const style = textOf("{\"maxLines\": 1}")
            Assert.equal(style.maxLines, 1)
            Assert.isTrue(style.textOverflow !== undefined)
        }

        test("one bad key does not sink the rest") {
            const style = textOf("{\"align\": \"diagonal\", \"fontSize\": 18}")
            Assert.isTrue(style.textAlign === undefined) // the unknown token is ignored
            Assert.equal(style.fontSize, 18)             // its neighbour still applies

            const box = boxOf("{\"padding\": \"big\", \"height\": 40}")
            Assert.isTrue(box.padding === undefined)
            Assert.equal(box.height, 40)
        }

        test("an unknown key is inert") {
            const style = boxOf("{\"nonsense\": 1}")
            Assert.isTrue(style.color === undefined)
            Assert.isTrue(style.padding === undefined)
        }

        test("the key predicates agree with what the appliers act on") {
            Assert.equal(hasBoxKeys(parseStyleProp("{\"padding\": 8}")), true)
            Assert.equal(hasBoxKeys(parseStyleProp("{\"fontSize\": 8}")), false)
            Assert.equal(hasTextKeys(parseStyleProp("{\"fontSize\": 8}")), true)
            Assert.equal(hasTextKeys(parseStyleProp("{\"padding\": 8}")), false)
            Assert.equal(hasBoxKeys(parseStyleProp("")), false)
            Assert.equal(hasTextKeys(undefined), false)
            // `color` is a text key. The renderer applies the hatch only when one
            // of these predicates says it recognises the object, so a predicate
            // that does not know a key silently drops it however well the applier
            // handles it.
            Assert.equal(hasTextKeys(parseStyleProp("{\"color\": \"#FF0000\"}")), true)
        }

        test("a colour spec that is not a colour reads as absent, and stays absent") {
            Assert.isTrue(parseColorOrUndefined("#FF0000") !== undefined)
            Assert.isTrue(parseColorOrUndefined("") === undefined)
            // Asked twice: the second answer comes from the reject cache rather
            // than from another parse-and-warn, which is the point of it.
            Assert.isTrue(parseColorOrUndefined("chartreuse-ish") === undefined)
            Assert.isTrue(parseColorOrUndefined("chartreuse-ish") === undefined)
            Assert.isTrue(parseColorOrUndefined("#FF00") !== undefined)
        }
    }
}
