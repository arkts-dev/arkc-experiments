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

function concrete(value: Int | ReadonlyArray<Int>): int {
    if (value instanceof ReadonlyArray) {
        let array: ReadonlyArray<Int> = value;
        return array[0];
    }
    return value;
}

function main(): void {
    arktest.assertEQ(concrete(7), 7);
    arktest.assertEQ(concrete(new Array<Int>(11, 13)), 11);
    let input: Array<int> = [1, 2];
    let flattened = input.flatMap<int>((value: int): int | ReadonlyArray<int> => {
        if (value == 1) {
            return value;
        }
        return new Array<int>(value, value + 1);
    });
    arktest.assertEQ(flattened.length, 3);
    arktest.assertEQ(flattened[0], 1);
    arktest.assertEQ(flattened[1], 2);
    arktest.assertEQ(flattened[2], 3);
}
