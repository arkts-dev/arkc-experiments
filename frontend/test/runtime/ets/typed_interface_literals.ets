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

module typed_interface_literals

interface Pair<T> {
    readonly first: T;
    second: T;
}

interface Outer {
    readonly pair: Pair<int>;
    title: string;
}

interface Mixed {
    readonly first: int;
    middle: int;
    readonly last: int;
}

let order = 0;
function mark(n: int): int {
    order = order * 10 + n;
    return n;
}

function build(): Outer {
    return { pair: { first: mark(1), second: mark(2) }, title: mark(3).toString() };
}

function text(value: string): Pair<string> {
    return { first: value, second: value };
}

type Transform = (value: string) => string;

interface Options {
    label: string;
    transform: Transform;
}

interface Reader {
    callback(): () => Pair<int>;
}

function makeReader(start: int): () => Reader {
    let value = start;
    return (): Reader => ({
        callback(): () => Pair<int> {
            return (): Pair<int> => ({ first: value, second: ++value });
        }
    });
}

function main() {
    const make = makeReader(7);
    const read = make().callback();
    arktest.assertEQ(read().second, 8);
    arktest.assertEQ(make().callback()().first, 8);
    arktest.assertEQ(read().first, 9);

    const options: Options = { label: "tag", transform: (value: string): string => value + value };
    arktest.assertEQ(options.transform("a"), "aa");

    const outer = build();
    arktest.assertEQ(order, 123);
    arktest.assertEQ(outer.pair.first, 1);
    arktest.assertEQ(outer.pair.second, 2);
    arktest.assertEQ(outer.title, "3");
    order = 0;
    const mixed: Mixed = { last: mark(1), middle: mark(2), first: mark(3) };
    arktest.assertEQ(order, 123);
    arktest.assertEQ(mixed.first, 3);
    arktest.assertEQ(mixed.middle, 2);
    arktest.assertEQ(mixed.last, 1);
    const words = text("one");
    words.second = "two";
    arktest.assertEQ(words.first, "one");
    arktest.assertEQ(words.second, "two");
}
