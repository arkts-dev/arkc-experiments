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

class Values extends Array<int> {
    visits: int = 0;
    override forEach(visit: (value: int, index: int, array: Array<int>) => void): void {
        this.visits++;
        visit(10, 4, this);
    }
}
function readonlyView(xs: ReadonlyArray<int>): int {
    let n: int = 0;
    xs.forEach((value) => { n += value; });
    return n;
}
function mutableView(xs: Array<int>): int {
    let n: int = 0;
    xs.forEach((value, index) => { n += value + index; });
    return n;
}
function doubleValue(value: int): int { return 2 * value; }
function plus(value: int, index: int): int { return value + index; }
function positive(value: int): boolean { return value > 0; }
function checkValue(value: int): void { arktest.assertEQ(value, 10); }
function uppercase(match: string): string { return match.toUpperCase(); }

function readNumber(x: number): number { return x * 2; }
function makeValue(): int { return 7; }

function main(): void {
    const xs = new Values();
    arktest.assertEQ(readonlyView(xs), 10);
    arktest.assertEQ(mutableView(xs), 14);
    xs.forEach((value) => { arktest.assertEQ(value, 10); });
    xs.forEach(checkValue);
    arktest.assertEQ(xs.visits, 4);

    const fixed: FixedArray<int> = [2, 3];
    const raw: ValueArray<int> = [2, 3];
    arktest.assertEQ(map(fixed, doubleValue)[1], 6);
    arktest.assertEQ(map(raw, plus)[1], 4);
    arktest.assertEQ(filter(fixed, positive).length, 2);
    arktest.assertEQ(filter(raw, positive).length, 2);
    arktest.assertEQ(reduce(fixed, plus), 5);
    arktest.assertEQ(reduceRight(raw, plus), 5);
    arktest.assertEQ(Array.from<int, int>(fixed, makeValue)[1], 7);
    arktest.assertEQ(new Array<int>(2, makeValue)[1], 7);
    const typed = new Int32Array(2);
    typed[1] = 3;
    arktest.assertEQ(typed.map(readNumber)[1], 6);
    arktest.assertEQ(new RegExp("a").replace("ab", uppercase), "Ab");
    arktest.assertEQ("ab".replace("a", uppercase), "Ab");
    arktest.assertEQ("aba".replaceAll("a", uppercase), "AbA");
}
