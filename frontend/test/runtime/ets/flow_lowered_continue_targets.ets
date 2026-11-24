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

function arrayContinue(): int {
    let values: Array<int> = [1, 2, 3];
    let count = 0;
    loop: for (let value of values) {
        try { count += value; continue loop; } finally { count += 10; }
    }
    return count;
}
function fixedContinue(): int {
    let values: FixedArray<int> = [1, 2, 3];
    let count = 0;
    loop: for (let value of values) {
        try { count += value; continue loop; } finally { count += 10; }
    }
    return count;
}
function valueContinue(): int {
    let values: ValueArray<int> = [1, 2, 3];
    let count = 0;
    loop: for (let value of values) {
        try { count += value; continue loop; } finally { count += 10; }
    }
    return count;
}
function main() {
    arktest.assertEQ(arrayContinue(), 36);
    arktest.assertEQ(fixedContinue(), 36);
    arktest.assertEQ(valueContinue(), 36);
}
