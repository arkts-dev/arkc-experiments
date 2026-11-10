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

import { Assert, suite, test } from '@koalaui/harness';
import { Font, TextBlob, Data, TextBlobIter, Typeface } from 'arktsx.graphics';

export function main(): void {
    suite('TextBlob') {
        test('Create TextBlob from string') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const str2: string = 'Hello World Hello World Hello World Hello World';

            // from string
            const blob = TextBlob.makeFromString(str, f);
            const blob2 = TextBlob.makeFromString(str2, f);

            Assert.isDefined(blob);
            Assert.isDefined(blob2);

            Assert.isTrue(blob2.uniqueId > blob.uniqueId);
        }

        test('Serialize TextBlob to data and deserialize') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const blob = TextBlob.makeFromString(str, f);

            // from data
            const data = blob.serializeToData();
            Assert.isDefined(data);

            const blobFromData = TextBlob.makeFromData(data);
            Assert.isDefined(blobFromData);

            // Verify the deserialized blob has glyphs
            Assert.equal(blob.glyphsLength, blobFromData.glyphsLength);
        }

        test('Get bounds, glyphs, positions') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const blob = TextBlob.makeFromString(str, f);

            f.size = 14;
            const blobMini = TextBlob.makeFromString(str, f);

            // bounds
            const rect = blob.bounds;
            const rectMini = blobMini.bounds;
            Assert.isTrue(rect.right - rect.left > rectMini.right - rectMini.left);

            // glyphs
            const glyphsLength = blob.glyphsLength;
            Assert.equal(str.length, glyphsLength);

            Assert.equal(glyphsLength, blobMini.glyphsLength);

            // positions
            const positionsLength = blob.positionsLength;
            Assert.equal(str.length * 2, positionsLength);
        }

        test('Create TextBlob from positions and glyphs') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const blob = TextBlob.makeFromString(str, f);

            // from positions and glyphs
            const blobFromPos = TextBlob.makeFromPos(blob.glyphs, blob.positions, f);
            Assert.isDefined(blobFromPos);

            Assert.equal(blobFromPos.glyphsLength, blob.glyphsLength);
            Assert.equal(blobFromPos.positionsLength, blob.positionsLength);
            Assert.isTrue(blobFromPos.uniqueId > blob.uniqueId);
        }

        test('Create TextBlob from positions (X coords) and glyphs') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const blob = TextBlob.makeFromString(str, f);

            // Create positions array with just X coordinates
            const positions = blob.positions;
            const xposArray = new Float32Array(str.length);
            let posArray = new Float32Array(positions);
            for (let i = 0; i < str.length; i++) {
                xposArray[i] = posArray[i * 2]; // Extract X coordinate
            }

            const blobFromPosH = TextBlob.makeFromPosH(blob.glyphs, xposArray.buffer, 0, f);
            Assert.isDefined(blobFromPosH);

            Assert.equal(blob.glyphsLength, blobFromPosH.glyphsLength);
            Assert.isTrue(blobFromPosH.uniqueId > blob.uniqueId);
        }

        test('Get tight bounds') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const str2: string = 'Hello World Hello World Hello World Hello World';

            const textBlob = TextBlob.makeFromString(str, f);
            const textBlob2 = TextBlob.makeFromString(str2, f);

            const tightBounds1 = textBlob.getTightBounds();
            const bounds1 = textBlob.bounds;
            Assert.isTrue((tightBounds1.right - tightBounds1.left) <= (bounds1.right - bounds1.left));

            const tightBounds2 = textBlob2.getTightBounds();
            const bounds2 = textBlob2.bounds;
            Assert.isTrue((tightBounds2.right - tightBounds2.left) <= (bounds2.right - bounds2.left));
        }

        test('Get first and last baselines') {
            const f = Font.makeDefault();
            f.size = 24;
            const str: string = 'Hello World';
            const str2: string = 'Hello World Hello World Hello World Hello World';

            const blob = TextBlob.makeFromString(str, f);
            const blob2 = TextBlob.makeFromString(str2, f);

            const firstBaseline = blob.getFirstBaseline();
            const lastBaseline = blob.getLastBaseline();
            Assert.isDefined(firstBaseline);
            Assert.isDefined(lastBaseline);

            Assert.equal(blob.getFirstBaseline(), blob2.getFirstBaseline());
            Assert.equal(blob.getLastBaseline(), blob2.getLastBaseline());
        }

        test('Create and use TextBlob.Iter') {
            const f = Font.makeTypeface(Typeface.makeDefault());
            f.size = 24;
            const str: string = 'Hello World';
            const str2: string = 'Hello World Hello World Hello World Hello World';

            const textBlob = TextBlob.makeFromString(str, f);
            const textBlob2 = TextBlob.makeFromString(str2, f);

            const textBlobIter = TextBlobIter.create(textBlob);
            Assert.isDefined(textBlobIter);

            // glyphs
            Assert.equal(textBlobIter.glyphCount, str.length);
            Assert.equal(textBlob.glyphsLength, textBlobIter.glyphCount);

            // textBlob2 has more glyphs
            Assert.isTrue(textBlob2.glyphsLength > textBlobIter.glyphCount);

            // typeface
            Assert.isDefined(textBlobIter.typeface);
        }
    }
}
