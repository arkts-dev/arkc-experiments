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

function pack<T>(...xs: FixedArray<T>): FixedArray<T> { return xs; }

function emptyRows<T>(): FixedArray<Array<T>> { return pack<Array<T>>(); }

function rowArrow<T>(): (...xs: FixedArray<Array<T>>) => FixedArray<Array<T>> {
    return (...xs: FixedArray<Array<T>>): FixedArray<Array<T>> => xs;
}

function rowRef<T>(): (...xs: FixedArray<Array<T>>) => FixedArray<Array<T>> {
    return pack<Array<T>>;
}

class Sink<T> {
    collect(...xs: FixedArray<T>): FixedArray<T> { return xs; }
}

function callStrings(f: (...xs: FixedArray<string>) => void) { f("value"); }

interface Reader<T> {
    collect(...xs: FixedArray<T>): FixedArray<T>;
}

function reader<T>(): Reader<T> {
    return { collect(...xs: FixedArray<T>): FixedArray<T> { return xs; } };
}

function main() {
    arktest.assertEQ(reader<string>().collect("ok")[0], "ok");
    arktest.assertEQ(pack<string>().length, 0);
    arktest.assertEQ(emptyRows<string>().length, 0);
    arktest.assertEQ(rowArrow<string>()(["a"])[0][0], "a");
    arktest.assertEQ(rowRef<string>()(["b"])[0][0], "b");
    const sink = new Sink<string>();
    const bound = sink.collect;
    arktest.assertEQ(bound("c")[0], "c");
    callStrings((...xs: FixedArray<Object>): void => { xs[0] = new Object(); });
}
