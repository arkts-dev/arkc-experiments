/**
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

module string_spread_code_points

function mixed(value: string): string | string[] { return value; }

function main(): void {
    const text = "😀";
    const directly: string[] = [...text];
    const throughUnion: string[] = [...mixed(text)];
    let iterated = 0;
    for (const point of text) {
        arktest.assertEQ(point, text);
        iterated++;
    }

    arktest.assertEQ(iterated, 1);
    arktest.assertEQ(throughUnion.length, iterated);
    arktest.assertEQ(throughUnion[0], text);
    arktest.assertEQ(directly.length, iterated);
    arktest.assertEQ(directly[0], text);
}
