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

class Sequence implements ArrayLike<int> {
    private readonly size: int;
    constructor(size: int) { this.size = size; }
    get length(): int { return this.size; }
    $_get(index: int): int { return 8 + index; }
}

function main(): void {
    const pair = new Sequence(2);
    const arr: ReadonlyArray<int> = [7];
    arktest.assertEQ(arr.at(0), 7);
    arktest.assertEQ(arr.concat(pair).join(","), "7,8,9");
    const fixed: FixedArray<int> = [7];
    const primitive: ValueArray<int> = [7];
    arktest.assertEQ(concat(fixed, pair)[2], 9);
    arktest.assertEQ(concat(primitive, pair)[2], 9);
    arktest.expectThrow(() => { arr.concat(new Sequence(-1)); }, e => e instanceof RangeError);
    arktest.expectThrow(() => { concat(fixed, new Sequence(Int.MAX_VALUE)); }, e => e instanceof RangeError);
    const sparse = new SparseArray<int>();
    arktest.assertEQ(sparse.concat(pair)[1], 9);
}
