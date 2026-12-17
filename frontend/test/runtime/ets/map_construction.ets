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

function copy<K, V>(source: Map<K, V>): Map<K, V> {
    return { ...source };
}

function main(): void {
    let count = 0;
    const numbers: Map<number, int> = { 1: ++count, 1: ++count, 1.0: ++count };
    arktest.assertEQ(count, 3);
    arktest.assertEQ(numbers.size, 1);
    arktest.assertEQ(numbers.get(1), 3);

    const words: Map<string, int> = { "a": 1, "a": 2 };
    arktest.assertEQ(words.get("a"), 2);

    const values: Map<Object, int> = { "a": 0, ...words, 1: 3 };
    const result = copy(values);
    values.clear();
    arktest.assertEQ(result.get("a"), 2);
    arktest.assertEQ(result.get(1), 3);
}
