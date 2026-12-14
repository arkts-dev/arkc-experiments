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

class CountingArray extends Array<int> {
    override pushOne(value: int): int { return 1; }
    override pushArray(...values: int[]): int { return values.length + 2; }
}

function check(values: Array<int>): void {
    arktest.assertEQ(values.push(), 2);
    arktest.assertEQ(values.push(7), 1);
    arktest.assertEQ(values.push(7, 8), 4);
    const items: int[] = [7];
    arktest.assertEQ(values.push(...items), 3);
}

function main(): void {
    check(new CountingArray());
    const arrays = new Array<Array<int>>();
    const item: int[] = [7];
    arktest.assertEQ(arrays.push(item), 1);
    arktest.assertTrue(arrays[0] === item);
}
