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

import { Assert, suite, test } from '@koalaui/harness'
import { TextBlob, TextBlobBuilder, Font, Rect, TextBlobIter } from 'arktsx.graphics'
import {
    RectExt,
    assertBuffersEqual,
} from './test-utils'

export function main(): void {
    suite('TextBlobBuilder') {
        test('Create TextBlob using TextBlobBuilder appendRun') {
            const f = Font.makeDefault()
            const blobBuilder = TextBlobBuilder.make()

            // 1st run
            const glyphs = new Uint16Array(4)
            glyphs.set([20, 21, 21, 23])
            f.size = 24
            blobBuilder.appendRun(f, glyphs.buffer, 0, 0, undefined)

            // 2nd run
            const glyphs2 = new Uint16Array(4)
            glyphs2.set([24, 25, 26, 27])
            f.size = 40
            blobBuilder.appendRun(f, glyphs2.buffer, 0, 25, undefined)

            // create and check TextBlob
            const blob = blobBuilder.build()
            Assert.isDefined(blob)
            Assert.isFalse(RectExt.isEmpty(blob!.bounds))

            // check TextBlob glyphs
            const allGlyphs = new Uint16Array(blob!.glyphs)
            const expectedGlyphs = new Uint16Array(8)
            expectedGlyphs.set(glyphs)
            expectedGlyphs.set(glyphs2, 4)
            assertBuffersEqual(allGlyphs.buffer, expectedGlyphs.buffer)

            const blobIter = TextBlobIter.create(blob!)
            Assert.equal(blobIter.glyphCount, 4)
            const retrievedGlyphs = new Uint16Array(blobIter.getGlyphs(4))
            assertBuffersEqual(glyphs.buffer, retrievedGlyphs.buffer)

            blobIter.fetch()

            const retrievedGlyphs2 = new Uint16Array(blobIter.getGlyphs(4))
            assertBuffersEqual(glyphs2.buffer, retrievedGlyphs2.buffer)

            blobIter.fetch()

            Assert.isFalse(blobIter.hasNext())
        }

        test('Create TextBlob using TextBlobBuilder appendRun with bounds') {
            const f = Font.makeDefault()
            const blobBuilder = TextBlobBuilder.make()

            const rectFloats = new Float32Array(4)
            rectFloats.set([0, 0, 106, 57])
            const bounds = Rect.empty()
            bounds.left = 0
            bounds.top = 0
            bounds.right = 106
            bounds.bottom = 57

            // 1st run
            const glyphs = new Uint16Array(4)
            glyphs.set([20, 21, 21, 23])
            blobBuilder.appendRun(f, glyphs.buffer, 0, 0, bounds)
            // 2nd run
            blobBuilder.appendRun(f, glyphs.buffer, 0, 25, bounds)

            // create and check TextBlob
            const blob = blobBuilder.build()
            Assert.isDefined(blob)
            Assert.equal(blob!.bounds.left, bounds.left)
            Assert.equal(blob!.bounds.right, bounds.right)
        }

        test('Create empty TextBlob') {
            const blobBuilder = TextBlobBuilder.make()
            const blob = blobBuilder.build()
            Assert.isUndefined(blob)
        }

        test('Create TextBlob using TextBlobBuilder appendRunPosH') {
            const f = Font.makeDefault()
            const blobBuilder = TextBlobBuilder.make()

            // 1st run
            const glyphs = new Uint16Array(4)
            glyphs.set([20, 21, 21, 23])

            const xArr = new Float32Array(4)
            xArr.set([0, 10, 20, 30])
            blobBuilder.appendRunPosH(f, glyphs.buffer, xArr.buffer, 10, undefined)

            // 2nd run
            const glyphs2 = new Uint16Array(4)
            glyphs2.set([24, 25, 26, 27])

            const xArr2 = new Float32Array(4)
            xArr2.set([20, 40, 60, 80])
            blobBuilder.appendRunPosH(f, glyphs2.buffer, xArr2.buffer, 40, undefined)

            // create and check TextBlob
            const blob = blobBuilder.build()
            Assert.isDefined(blob)
            Assert.isFalse(RectExt.isEmpty(blob!.bounds))

            // check TextBlob positions
            const positions = new Float32Array(blob!.positions)
            const expectedPositions = new Float32Array(8)
            expectedPositions.set(xArr, 0)
            expectedPositions.set(xArr2, 4)
            assertBuffersEqual(positions.buffer, expectedPositions.buffer)

            // check TextBlob glyphs
            const blobIter = TextBlobIter.create(blob!)
            Assert.equal(blobIter.glyphCount, 4)
            const retrievedGlyphs = new Uint16Array(blobIter.getGlyphs(4))
            assertBuffersEqual(glyphs.buffer, retrievedGlyphs.buffer)
            blobIter.fetch()
            const retrievedGlyphs2 = new Uint16Array(blobIter.getGlyphs(4))
            assertBuffersEqual(glyphs2.buffer, retrievedGlyphs2.buffer)
            blobIter.fetch()
            Assert.isFalse(blobIter.hasNext())
        }

        test('Create TextBlob using TextBlobBuilder appendRunPos') {
            const f = Font.makeDefault()
            const blobBuilder = TextBlobBuilder.make()

            // 1st run
            const glyphs = new Uint16Array(4)
            glyphs.set([20, 21, 21, 23])

            const posArr = new Float32Array(8)
            posArr.set([0, 5, 0, 10, 0, 20, 0, 30])
            blobBuilder.appendRunPos(f, glyphs.buffer, posArr.buffer, undefined)

            // 2nd run
            const glyphs2 = new Uint16Array(4)
            glyphs2.set([24, 25, 26, 27])

            const posArr2 = new Float32Array(8)
            posArr2.set([0, 10, 0, 20, 0, 40, 0, 60])
            f.size = 50
            blobBuilder.appendRunPos(f, glyphs2.buffer, posArr2.buffer, undefined)

            // create and check TextBlob
            const blob = blobBuilder.build()
            Assert.isDefined(blob)
            Assert.isFalse(RectExt.isEmpty(blob!.bounds))

            // check positions
            const positions = new Float32Array(blob!.positions)
            const expectedPositions = new Float32Array(16)
            expectedPositions.set(posArr, 0)
            expectedPositions.set(posArr2, 8)
            assertBuffersEqual(positions.buffer, expectedPositions.buffer)

            // check glyphs
            const allGlyphs = new Uint16Array(blob!.glyphs)
            const expectedGlyphs = new Uint16Array(8)
            expectedGlyphs.set(glyphs)
            expectedGlyphs.set(glyphs2, 4)
            assertBuffersEqual(allGlyphs.buffer, expectedGlyphs.buffer)

            // check iterator
            const blobIter = TextBlobIter.create(blob!)
            Assert.equal(blobIter.glyphCount, 4)
            const retrievedGlyphs = new Uint16Array(blobIter.getGlyphs(4))
            assertBuffersEqual(glyphs.buffer, retrievedGlyphs.buffer)
            blobIter.fetch()
            const retrievedGlyphs2 = new Uint16Array(blobIter.getGlyphs(4))
            assertBuffersEqual(glyphs2.buffer, retrievedGlyphs2.buffer)
            blobIter.fetch()
            Assert.isFalse(blobIter.hasNext())

            // check baseline
            const firstBaseline = blob!.getFirstBaseline()
            const lastBaseline = blob!.getLastBaseline()
            Assert.isDefined(firstBaseline)
            Assert.isDefined(lastBaseline)
            Assert.notEqual(firstBaseline, lastBaseline)
        }
    }
}
