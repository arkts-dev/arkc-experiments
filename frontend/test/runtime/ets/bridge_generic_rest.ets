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

interface Entry<T> { first(...values: T[]): T }
class Reader implements Entry<int> {
    first(...values: int[]): int { return values[0]; }
}
function read(value: Entry<int>): int { return value.first(7, 8); }

interface PairEntry<T> { first(...values: [T, T]): T }
class PairReader implements PairEntry<int> {
    first(...values: [int, int]): int { return values[0]; }
}
function pair(value: PairEntry<int>): int { return value.first(9, 10); }

interface ResizableEntry<T> { first(...values: Array<T>): T }
class ResizableReader implements ResizableEntry<int> {
    first(...values: Array<int>): int { return values[0]; }
}
function resizable(value: ResizableEntry<int>): int { return value.first(11, 12); }

interface NestedEntry<T> { first(...values: [[T, T], [T, T]]): T }
class NestedReader implements NestedEntry<int> {
    first(...values: [[int, int], [int, int]]): int { return values[1][0]; }
}
function nested(value: NestedEntry<int>): int { return value.first([1, 2], [13, 14]); }

function main() {
    arktest.assertEQ(read(new Reader()), 7);
    arktest.assertEQ(pair(new PairReader()), 9);
    arktest.assertEQ(resizable(new ResizableReader()), 11);
    arktest.assertEQ(nested(new NestedReader()), 13);
}
