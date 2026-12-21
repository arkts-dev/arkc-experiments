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

module tuple_index_projection

type SingleNumber = [double];
type NumberAndString = [double, string];
type NumberView = SingleNumber | NumberAndString;

let trace = "";
function source(value: NumberView): NumberView { trace += "r"; return value; }
function right(): int { trace += "v"; return 7; }

function writeOne(value: SingleNumber): Object { return value[0] = right(); }
function writeEither(value: NumberView): Object { return source(value)[0] = right(); }
function captured(value: [int]): [int] { trace += "c"; return value; }
function store(value: [int], n: int): void { value[0] = n; }
function increment(value: [int]): int { return captured(value)[0] += right(); }
function readEither(value: [int] | [string, int]): Any { return value[0]; }
function discardEither(value: [int] | [string, int]): void { value[0]; }
function discardOne(value: [int]): void { value[0]; }
function readTupleOrArray(value: [string, int] | FixedArray<string>): string { return value[0]; }
function bound<T extends readonly [int, string]>(value: T): string { return value[1]; }

function main(): void {
    const shorter: SingleNumber = [0.0];
    const longer: NumberAndString = [0.0, "tail"];
    arktest.assertTrue(writeOne(shorter) instanceof double);
    arktest.assertTrue(writeEither(shorter) instanceof double);
    arktest.assertTrue(writeEither(longer) instanceof double);
    const counter: [int] = [0];
    store(counter, 3);
    arktest.assertEQ(increment(counter), 10);
    arktest.assertEQ(counter[0], 10);
    arktest.assertEQ(trace, "vrvrvcv");
    arktest.assertEQ(shorter[0], 7.0);
    arktest.assertEQ(longer[0], 7.0);
    arktest.assertEQ(longer[1], "tail");

    const good: [string, int] = ["ok", 1];
    const array: FixedArray<string> = ["array"];
    arktest.assertEQ(readEither(good), "ok");
    arktest.assertEQ(readTupleOrArray(good), "ok");
    arktest.assertEQ(readTupleOrArray(array), "array");
    const readOnly: readonly [int, string] = [1, "bound"];
    arktest.assertEQ(bound(readOnly), "bound");

    const poisoned: [string] = ["bad"];
    const erased = poisoned as Object as [int];
    arktest.expectThrow(() => { discardOne(erased); }, (error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { discardEither(erased); }, (error) => error instanceof ClassCastError);
}
