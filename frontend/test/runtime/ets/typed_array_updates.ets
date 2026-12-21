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

module typed_array_updates

let trace = 0

function receiver(xs: ValueArray<int>): ValueArray<int> {
    trace = trace * 10 + 1
    return xs
}

function index(i: int): int {
    trace = trace * 10 + 2
    return i
}

function input(): int {
    trace = trace * 10 + 3
    return 3
}

function add(xs: ValueArray<int>, i: int): int {
    return receiver(xs)[index(i)] += input()
}

function main(): void {
    const xs: ValueArray<int> = [4]
    arktest.assertEQ(add(xs, 0), 7)
    arktest.assertEQ(trace, 123)
    arktest.assertEQ(xs[0]++, 7)
    arktest.assertEQ(++xs[0], 9)

    trace = 0
    let threw = false
    try {
        add(xs, 1)
    } catch (e) {
        threw = true
    }
    arktest.assertTrue(threw)
    arktest.assertEQ(trace, 12)
    arktest.assertEQ(xs[0], 9)
}
