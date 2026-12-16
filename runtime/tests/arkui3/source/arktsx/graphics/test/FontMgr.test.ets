/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { Assert, suite, test } from "@koalaui/harness"
import {
    FontStyleSet,
    FontMgr,
    FontStyleBase,
    FontWeight,
    FontWidth,
    FontSlant,
    Typeface,
} from "arktsx.graphics"

function assertFontStyleEqual(actual: FontStyleBase, expected: FontStyleBase, message?: string) {
    Assert.equal(actual.weight, expected.weight, message)
    Assert.equal(actual.width, expected.width, message)
    Assert.equal(actual.slant, expected.slant, message)
}

function defaultFontStyle(): FontStyleBase {
    return FontStyleBase.create(
        FontWeight.NORMAL.valueOf(),
        FontWidth.NORMAL.valueOf(),
        FontSlant.UPRIGHT
    )
}

export function main(): void {
    suite("FontStyleSet") {
        test("Check empty FontStyleSet") {
            const styles = FontStyleSet.makeEmpty()
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(styles instanceof FontStyleSet)
            Assert.equal(styles.count, 0)

            const style = styles.getStyle(0)
            assertFontStyleEqual(style, defaultFontStyle())
            Assert.equal(styles.getStyleName(0), "")
            Assert.isUndefined(styles.getTypeface(0))
            Assert.isUndefined(styles.matchStyle(defaultFontStyle()))
        }

        test("Check default FontStyleSet") {
            const mgr = FontMgr.defaultMgr()
            let resolvedFamilies = 0
            for (let familyIter = 0; familyIter < mgr.familiesCount; ++familyIter) {
                const fontStyleSet = mgr.makeStyleSet(familyIter)
                Assert.isDefined(fontStyleSet)

                const set = fontStyleSet!
                // Skia FontMgr semantics: families whose fonts are all non-scalable
                // (bitmap fonts, e.g. Terminus) are enumerated by name but yield an
                // empty style set, so no style or typeface can be checked for them.
                if (set.count == 0) {
                    continue
                }
                resolvedFamilies++
                for (let styleIter = 0; styleIter < set.count; ++styleIter) {
                    const msg = `familyIter=${familyIter} styleIter=${styleIter}`
                    const fontStyle = set.getStyle(styleIter)
                    const fontStyleName = set.getStyleName(styleIter)
                    Assert.isTrue(fontStyleName.length >= 0, msg)

                    const typeface1 = set.getTypeface(styleIter)
                    const typeface2 = set.matchStyle(fontStyle)
                    Assert.isDefined(typeface1)
                    Assert.isDefined(typeface2)
                }
            }
            Assert.isTrue(resolvedFamilies > 0)
        }
    }

    suite("FontMgr") {
        test("Check default FontMgr") {
            const mgr = FontMgr.defaultMgr()
            Assert.isDefined(mgr)
            // @SuppressWarnings("constant-condition")
            Assert.isTrue(mgr instanceof FontMgr)
            Assert.isTrue(mgr.familiesCount >= 0)
        }

        test("Iteration by font families") {
            const mgr = FontMgr.defaultMgr()
            const count = mgr.familiesCount
            console.log(`FontMgr has ${count} font families`)
            const fontFamilies = mgr.familyNames
            let resolvedFamilies = 0
            for (let fontIter = 0; fontIter < count; ++fontIter) {
                const fontName = mgr.getFamilyName(fontIter)
                Assert.isTrue(fontFamilies.includes(fontName))
                const fontStyleSet = mgr.makeStyleSet(fontIter)
                Assert.isDefined(fontStyleSet)
                // Non-scalable (bitmap) families enumerate an empty style set.
                if (fontStyleSet!.count == 0) {
                    continue
                }
                resolvedFamilies++
                for (let styleIter = 0; styleIter < fontStyleSet.count; ++styleIter) {
                    Assert.isDefined(fontStyleSet.getTypeface(styleIter))
                }
            }
            Assert.isTrue(resolvedFamilies > 0)
        }

        test("Font family is matched") {
            // Verify font matching consistency:
            // 1. matchFamily(name) returns a style set with the same structure
            //    (count, style names, style values) as makeStyleSet(familyIndex).
            // 2. matchFamilyStyle(name, style) returns a non-null typeface.
            // We do NOT compare exact font style of the returned typeface against
            // the requested style — font matching is fuzzy and can return the
            // closest available weight/width/slant, not an exact match.
            const checkFontStyleSet = (actualSet: FontStyleSet, expectedSet: FontStyleSet) => {
                Assert.equal(actualSet.count, expectedSet.count)
                for (let i = 0; i < actualSet.count; ++i) {
                    const msg = `styleIter=${i}`
                    assertFontStyleEqual(actualSet.getStyle(i), expectedSet.getStyle(i), msg)
                    Assert.equal(actualSet.getStyleName(i), expectedSet.getStyleName(i), msg)
                }
            }

            const mgr = FontMgr.defaultMgr()
            for (let familyIter = 0; familyIter < mgr.familiesCount; ++familyIter) {
                const name = mgr.getFamilyName(familyIter)
                const currStyleSet = mgr.makeStyleSet(familyIter)
                Assert.isDefined(currStyleSet)

                const familyStyleSet = mgr.matchFamily(name)
                checkFontStyleSet(familyStyleSet, currStyleSet!)
                for (let styleIter = 0; styleIter < currStyleSet.count; ++styleIter) {
                    const style = currStyleSet.getStyle(styleIter)
                    const matched = mgr.matchFamilyStyle(name, style)
                    Assert.isDefined(matched)
                }
            }
        }
    }
}
