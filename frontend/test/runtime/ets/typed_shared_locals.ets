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

module typed_shared_locals
function main(): void {
    let n: int = 1;
    const get = () => n;
    const post = () => n++;
    const set = (next: int) => { n = next; };
    arktest.assertEQ(post(), 1);
    arktest.assertEQ(get(), 2);
    const tuple: [int] = [3];
    [n] = tuple;
    arktest.assertEQ(get(), 3);
    set(4);
    arktest.assertEQ(get(), 4);
    for (n of [5, 6]) { arktest.assertEQ(get(), n); }
    arktest.assertEQ(get(), 6);

    let s: string | undefined = "a";
    const read = () => s;
    const make = () => (() => { s = undefined; });
    arktest.assertEQ(read(), "a");
    const clear = make();
    clear();
    arktest.assertTrue(read() === undefined);
    arktest.assertEQ(parameter(0), 1);
    arktest.assertEQ(uninitialized(), "later");
    arktest.assertEQ(fromCatch(), "replacement");
}

function parameter(n: int): int {
    const read = () => n;
    n += 1;
    return read();
}
function uninitialized(): string {
    let value: string;
    value = "first";
    const read = () => value;
    value = "later";
    return read();
}
function fromCatch(): string {
    try {
        throw new Error("original");
    } catch (e) {
        const read = () => e.message;
        e = new Error("replacement");
        return read();
    }
}
