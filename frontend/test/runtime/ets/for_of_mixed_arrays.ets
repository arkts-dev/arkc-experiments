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

class Words extends Array<string | undefined> {
    calls: int = 0;
    override $_iterator(): IterableIterator<string | undefined> {
        ++this.calls;
        return ["iterator", undefined].values();
    }
}

class Items {
    $_iterator(): Iterator<string> { return ["structural"].$_iterator(); }
}

type Source = FixedArray<string | undefined> | ValueArray<int> | Words | Items;
let evaluations: int = 0;
function read<T extends Source>(items: T): T { ++evaluations; return items; }
function collect<T extends Source>(items: T): string {
    let result = "";
    outer: for (const item of read(items)) {
        if (item === undefined) { result += "_"; continue outer; }
        result += item.toString();
    }
    return result;
}

interface Lines extends Iterable<string> { $_iterator(): Iterator<string>; }
class TextLines implements Lines { $_iterator(): Iterator<string> { return ["line"].values(); } }

function first(values: FixedArray<int> | Array<int> | Array<string> | Lines): int | string | undefined {
    for (const value of values) { return value; }
    return undefined;
}

function main(): void {
    const fixed: FixedArray<string | undefined> = ["first", undefined];
    const ints: ValueArray<int> = [2, 3];
    const words = new Words();
    words.push("indexed");
    arktest.assertEQ(collect(fixed), "first_");
    arktest.assertEQ(collect(ints), "23");
    arktest.assertEQ(collect(words), "iterator_");
    arktest.assertEQ(collect(new Items()), "structural");
    arktest.assertEQ(words.calls, 1);
    arktest.assertEQ(evaluations, 4);
    arktest.assertEQ(first([3] as FixedArray<int>), 3);
    arktest.assertEQ(first(new Array<string>("yes")), "yes");
    arktest.assertEQ(first(new Array<int>(4, 5)), 4);
    arktest.assertEQ(first(new TextLines()), "line");
}
