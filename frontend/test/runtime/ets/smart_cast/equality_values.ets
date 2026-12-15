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

enum Word { Seven = "7" }
enum NumberValue { Seven = 7 }
class Item {}

function check(a: Any, b: Any, loose: boolean, strict: boolean) {
    arktest.assertEQ(a == b, loose);
    arktest.assertEQ(a === b, strict);
}

function main() {
    const item = new Item();
    const groups: Any[][] = [
        [null, undefined], [false], [true],
        [7 as long, 7.0f, 7.0], [c'\u0007'],
        ["7"], [Word.Seven], [NumberValue.Seven], [8.0], [7n], [item, item], [new Item()]
    ];
    const nan: double = 0.0 / 0.0;
    for (let i = 0; i < groups.length; i++) {
        for (const a of groups[i]) {
            for (let j = 0; j < groups.length; j++) {
                for (const b of groups[j]) {
                    const distinctNils = i == 0 && j == 0 && (typeof a != typeof b);
                    check(a, b, i == j, i == j && !distinctNils);
                }
            }
            check(a, nan, false, false);
            check(nan, a, false, false);
        }
    }
    check(nan, nan, false, false);
}
