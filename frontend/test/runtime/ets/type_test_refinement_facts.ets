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

interface RefineFirst { first(): int; }
interface RefineSecond { second(): int; }
interface RefineDerived extends RefineFirst { derived(): int; }
class RefineBoth implements RefineFirst, RefineSecond {
    first(): int { return 1; }
    second(): int { return 2; }
}
class RefineOther { third(): int { return 3; } }
function readInterface(value: RefineFirst): int {
    if (value instanceof RefineSecond) { return value.second(); }
    return 0;
}
function readAfterUnionTest(value: RefineFirst): int {
    if (value instanceof (RefineDerived | RefineSecond)) { return value.first(); }
    return 0;
}
function readAfterTwoTests(value: Any): int {
    if (value instanceof RefineFirst && value instanceof RefineSecond) {
        return value.first() + value.second();
    }
    return 0;
}
function retainParameter<T>(value: T): T {
    if (value instanceof RefineBoth) { return value; }
    return value;
}
function retainConjunction<T>(value: T): T {
    if (value instanceof RefineFirst && value instanceof RefineSecond) { return value; }
    return value;
}
function testDisjunction(value: RefineBoth | RefineOther | undefined): int {
    if (value instanceof RefineFirst || value instanceof RefineSecond) { return 1; }
    if (value == undefined) { return 0; }
    return value.third();
}
function readUnconstrained<T>(value: T): int {
    if (value instanceof RefineBoth) { return value.second(); }
    return 0;
}
function nonNullBound<T extends RefineBoth | undefined>(value: T): int {
    if (value != undefined) { return value.second(); }
    return 0;
}
class ReadOnlyBranch { value: int = 1; }
class MutableBranch { value: int = 2; }
function updateMatchingBranch(value: Readonly<ReadOnlyBranch> | MutableBranch): int {
    if (value instanceof MutableBranch) {
        value.value = 3;
        return value.value;
    }
    return value.value;
}
function usesIterable(value: FixedArray<Int> | Iterable<Int>): boolean {
    return value instanceof Iterable;
}
function main(): void {
    let fixed: FixedArray<Int> = [1, 2];
    let iterable: Array<Int> = [1, 2];
    arktest.assertFalse(usesIterable(fixed));
    arktest.assertTrue(usesIterable(iterable));
    arktest.assertEQ(updateMatchingBranch(new ReadOnlyBranch()), 1);
    arktest.assertEQ(updateMatchingBranch(new MutableBranch()), 3);
    arktest.assertEQ(readUnconstrained(new RefineBoth()), 2);
    arktest.assertEQ(nonNullBound(new RefineBoth()), 2);
    let both = new RefineBoth();
    arktest.assertEQ(readInterface(both), 2);
    arktest.assertEQ(readAfterUnionTest(both), 1);
    arktest.assertEQ(readAfterTwoTests(both), 3);
    arktest.assertEQ(readAfterTwoTests(new RefineOther()), 0);
    arktest.assertEQ(retainParameter<RefineBoth>(both), both);
    arktest.assertEQ(retainConjunction<RefineBoth>(both), both);
    arktest.assertEQ(testDisjunction(both), 1);
    arktest.assertEQ(testDisjunction(new RefineOther()), 3);
    arktest.assertEQ(testDisjunction(undefined), 0);
}
