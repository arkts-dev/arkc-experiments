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
    FontStyleBase,
    FontMgr,
    FontWeight,
    FontWidth,
    FontSlant,
    Typeface,
} from "arktsx.graphics"

function defaultFontStyle(): FontStyleBase {
    return FontStyleBase.create(
        FontWeight.NORMAL.valueOf(),
        FontWidth.NORMAL.valueOf(),
        FontSlant.UPRIGHT
    )
}

export function main(): void {
    suite("Typeface") {
        test("Make default") {
            const typeface = Typeface.makeDefault()
            Assert.isTrue(typeface.equals(Typeface.makeDefault()))
            Assert.equal(typeface.uniqueId, Typeface.makeDefault().uniqueId)
        }

        test("Make from name") {
            const fontMgr = FontMgr.defaultMgr()
            const fontFamilies = fontMgr.familyNames
            for (let i = 0; i < fontMgr.familiesCount; i++) {
                const name = fontMgr.getFamilyName(i)
                const typeface1 = Typeface.makeFromName(name, defaultFontStyle())
                const typeface2 = Typeface.makeFromName(name, defaultFontStyle())
                Assert.isTrue(typeface1.equals(typeface2))
                Assert.equal(typeface1.uniqueId, typeface2.uniqueId)
                Assert.equal(typeface1.familyName, typeface2.familyName)
                Assert.isTrue(fontFamilies.includes(typeface1.familyName!))
            }
        }

        test("Make clone") {
            const typeface = Typeface.makeDefault()
            const clone1 = Typeface.makeClone(typeface, [], 0)
            const clone2 = Typeface.makeClone(typeface, [], 0)
            Assert.isTrue(clone1.uniqueId != clone2.uniqueId)
            Assert.isTrue(!clone1.equals(clone2))
        }

        test("Can get glyph IDs with default typeface") {
            const typeface = Typeface.makeDefault()
            const koalaStr = "Koala"
            const koalaUTF32 = new Int32Array([75, 111, 97, 108, 97])

            const ids = new Uint16Array(typeface.getUTF32Glyphs(koalaUTF32.buffer))
            const idsStr = new Uint16Array(typeface.getStringGlyphs(koalaStr))

            Assert.equal(ids.length, koalaUTF32.length)
            Assert.equal(idsStr.length, koalaStr.length)
            for (let i = 0; i < ids.length; i++) {
                Assert.isTrue(ids[i] > 0)
            }
            Assert.equal(ids[2], ids[4])
            Assert.deepEqual(Array.from(ids), Array.from(idsStr))

            for (let i = 0; i < koalaUTF32.length; i++) {
                const id = typeface.getUTF32Glyph(koalaUTF32[i].toInt())
                Assert.isTrue(id > 0)
            }
            Assert.equal(typeface.getUTF32Glyph(koalaUTF32[2].toInt()), typeface.getUTF32Glyph(koalaUTF32[4].toInt()))

            Assert.isTrue(typeface.glyphsCount > 0)
        }

        test("Can get table info with default typeface") {
            const typeface = Typeface.makeDefault()
            const tableCnt = typeface.tablesCount
            const tagsCnt = typeface.tableTagsCount
            Assert.isTrue(tableCnt > 0)
            Assert.isTrue(tagsCnt > 0)

            const tags = new Int32Array(typeface.getTableTags())
            Assert.equal(tags.length, tagsCnt)

            for (let i = 0; i < tags.length; i++) {
                const size = typeface.getTableSize(tags[i].toInt())
                const data = typeface.getTableData(tags[i].toInt())
                Assert.isDefined(data)
                Assert.equal(size, data!.size)
            }

            const upm = typeface.unitsPerEm
            Assert.isTrue(upm > 0)
        }

        test("Can get family name") {
            const typeface = Typeface.makeDefault()
            const familyName = typeface.familyName
            Assert.isDefined(familyName)
            const fontFamilies = typeface.fontFamilies
            Assert.isTrue(fontFamilies.length > 0)
            Assert.isTrue(fontFamilies.includes(familyName!))
        }

        test("Can get bounds") {
            const typeface = Typeface.makeDefault()
            const bounds1 = typeface.bounds
            const bounds2 = typeface.bounds
            Assert.equal(bounds1.left, bounds2.left)
            Assert.equal(bounds1.top, bounds2.top)
            Assert.equal(bounds1.right, bounds2.right)
            Assert.equal(bounds1.bottom, bounds2.bottom)
        }

        test("Can get unitsPerEm") {
            const typeface = Typeface.makeDefault()
            const upm = typeface.unitsPerEm
            Assert.isTrue(upm > 0)
        }

        test("Can get table tags") {
            const typeface = Typeface.makeDefault()
            const tags = typeface.getTableTags()
            Assert.isDefined(tags)
            Assert.isTrue(typeface.tableTagsCount > 0)
        }

        test("Can get table data") {
            const typeface = Typeface.makeDefault()
            const tags = new Int32Array(typeface.getTableTags())
            if (tags.length > 0) {
                const size = typeface.getTableSize(tags[0].toInt())
                Assert.isTrue(size > 0)
                const data = typeface.getTableData(tags[0].toInt())
                Assert.isDefined(data)
                Assert.equal(data!.size, size)
            }
        }
    }
}
