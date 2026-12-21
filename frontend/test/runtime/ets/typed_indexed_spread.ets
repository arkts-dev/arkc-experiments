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

module typed_indexed_spread

let evaluated = 0

function input(values: ValueArray<int>): ValueArray<int> {
    ++evaluated
    return values
}

function wide(...values: ValueArray<double>): ValueArray<double> { return values }

class Copy {
    values: ValueArray<double>
    constructor(...items: ValueArray<double>) {
        this.values = items
    }
}

function repack(values: ValueArray<int>): ValueArray<double> {
    return wide(...input(values))
}

function construct(values: ValueArray<int>): Copy {
    return new Copy(...input(values))
}

class Observed extends Array<string> {
    reads: int = 0

    override get length(): int {
        ++this.reads
        return super.length
    }
}

function collect(...values: FixedArray<string>): FixedArray<string> { return values }

function fromArray(source: Array<string>): FixedArray<string> {
    return collect(...source)
}

function fromText(source: string): FixedArray<string> {
    return [...source]
}

function modify(source: Array<string>): string {
    source[0] = "changed"
    return "middle"
}

function fromTwoArrays(first: Array<string>, second: FixedArray<string>): FixedArray<string> {
    if (first.length > 0) {
        return [...first, modify(first), ...second]
    }
    return []
}

function main(): void {
    const source: ValueArray<int> = [2, 5]
    const first = repack(source)
    const second = construct(source).values
    arktest.assertEQ(first[0], 2.0)
    arktest.assertEQ(second[1], 5.0)
    first[0] = 8.0
    second[1] = 9.0
    arktest.assertEQ(source[0], 2)
    arktest.assertEQ(source[1], 5)
    arktest.assertEQ(evaluated, 2)

    const observed = new Observed()
    observed.push("item")
    observed.reads = 0
    const copy = fromArray(observed)
    arktest.assertEQ(copy[0], "item")
    arktest.assertEQ(observed.reads, 3)
    const chars = fromText("ab")
    arktest.assertEQ(chars[0], "a")
    arktest.assertEQ(chars[1], "b")

    observed.reads = 0
    const tail: FixedArray<string> = ["tail"]
    const both = fromTwoArrays(observed, tail)
    arktest.assertEQ(both[0], "item")
    arktest.assertEQ(both[1], "middle")
    arktest.assertEQ(both[2], "tail")
    arktest.assertEQ(observed[0], "changed")
    both[2] = "changed tail"
    arktest.assertEQ(tail[0], "tail")
}
