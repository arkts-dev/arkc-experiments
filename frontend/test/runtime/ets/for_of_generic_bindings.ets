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

function iterable<T extends Iterable<string>>(values: T): int {
    let length = 0;
    for (let value of values) { length += value.length; }
    return length;
}
function array<T extends FixedArray<string | undefined>>(values: T): int {
    let length = 0;
    for (let value of values) { length += value?.length ?? 0; }
    return length;
}
function indexed<T extends FixedArray<string | undefined> | string>(values: T): int {
    let length = 0;
    for (let value of values) { length += value?.length ?? 0; }
    return length;
}
function text<T extends string>(value: T): int {
    let length = 0;
    for (let element of value) { length += element.length; }
    return length;
}
function nullable<T extends Iterable<string> | undefined>(values: T): int {
    if (values == undefined) { return 0; }
    let length = 0;
    for (let value of values) { length += value.length; }
    return length;
}
function main(): void {
    arktest.assertEQ(iterable<Array<string>>(["a", "bc"]), 3);
    const fixed = new FixedArray<string | undefined>(2);
    fixed[0] = "a";
    fixed[1] = "bc";
    arktest.assertEQ(array<FixedArray<string | undefined>>(fixed), 3);
    arktest.assertEQ(text<string>("abc"), 3);
    arktest.assertEQ(indexed<FixedArray<string | undefined>>(fixed), 3);
    arktest.assertEQ(indexed<string>("abc"), 3);
    arktest.assertEQ(nullable<Array<string>>(["a", "bc"]), 3);
    arktest.assertEQ(nullable<undefined>(undefined), 0);
}
