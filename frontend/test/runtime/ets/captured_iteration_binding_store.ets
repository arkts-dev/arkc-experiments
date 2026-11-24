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

function overwrite<T>(initial: T, items: Iterable<T>): T {
    let result = initial;
    const update = (): void => { for (result of items) {} };
    update();
    return result;
}
function iterationBindings(): void {
    let callbacks: Array<() => string> = [];
    for (let item of ["first", "second"]) { callbacks.push((): string => item); }
    arktest.assertEQ(callbacks[0](), "first");
    arktest.assertEQ(callbacks[1](), "second");
}
function mutatedIterationBindings(): void {
    let callbacks: Array<() => string> = [];
    for (let item of ["first", "second"]) {
        const read = (): string => item;
        item = item + "!";
        callbacks.push(read);
    }
    arktest.assertEQ(callbacks[0](), "first!");
    arktest.assertEQ(callbacks[1](), "second!");
}
function main(): void {
    mutatedIterationBindings();
    arktest.assertEQ(overwrite<string>("before", ["after"]), "after");
    arktest.assertEQ(overwrite<int>(1, [2, 3]), 3);
    arktest.assertEQ(overwrite<string>("before", new Array<string>()), "before");
    let last = "before";
    const updateString = (): void => { for (last of "abc") {} };
    updateString();
    arktest.assertEQ(last, "c");
    iterationBindings();
}
