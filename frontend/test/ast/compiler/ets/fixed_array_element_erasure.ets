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

type Yes = "yes";
function take(xs: FixedArray<Array<int>>): void {}
function literals(): FixedArray<Yes> { return ["yes"]; }
function boxed(): void { /* @@ boxed */new FixedArray<boolean>(1); }
function filled(): void { new FixedArray<string>(3, "a"); }
function generic<T>(): void { /* @@ generic */new FixedArray<T>(1); }
function argument(row: Array<int>): void { take([row]); }
function same(x: Yes): boolean { return x instanceof /* @@ same */Yes; }
function optional(x: Any): boolean { return x instanceof /* @@ optional */("yes" | undefined); }

const asserted = [1, 2, 3] as FixedArray<int>;
const arrow = (): FixedArray<int> => [1, 2, 3];

function fromUnknown(x: Any): FixedArray<long> { return /* @@ anyCast */x as FixedArray<long>; }
function fromSlots(x: FixedArray<long | undefined>): FixedArray<long> { return /* @@ slotCast */x as FixedArray<long>; }
function preserved(x: Any): FixedArray<long | undefined> { return x as FixedArray<long | undefined>; }
/* @@@ boxed Error Semantic error ESE461884: Unfilled FixedArray requires element type 'Boolean|undefined', got 'Boolean'. */
/* @@@ generic Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ same Error Semantic error ESE18871: Cannot check for an instance of erased type '"yes"'. */
/* @@@ optional Error Semantic error ESE18871: Cannot check for an instance of erased type '"yes"|undefined'. */
/* @@@ anyCast Warning Warning W369037: Unchecked cast from 'Any' to 'FixedArray<Long>'. */
/* @@@ slotCast Warning Warning W369037: Unchecked cast from 'FixedArray<(Long|undefined)>' to 'FixedArray<Long>'. */
function testInts(x: Any): boolean { return x instanceof /* @@ testInts */FixedArray<Int>; }
function testSlots(x: Any): boolean { return x instanceof FixedArray<Int | undefined>; }
function castInts(x: Any): FixedArray<Int> { return /* @@ castInts */x as FixedArray<Int>; }
/* @@@ testInts Error Semantic error ESE18871: Cannot check for an instance of erased type 'FixedArray<Int>'. */
/* @@@ castInts Warning Warning W369037: Unchecked cast from 'Any' to 'FixedArray<Int>'. */

const yes = ["yes"] as FixedArray<"yes">;
const rows = [["yes"]] as FixedArray<Array<"yes">>;
function literalsFromAny(x: Any, nested: Any): void {
    /* @@ castLiteral */x as FixedArray<"yes">;
    /* @@ castNested */nested as FixedArray<Array<"yes">>;
}
/* @@@ castLiteral Warning Warning W369037: Unchecked cast from 'Any' to 'FixedArray<"yes">'. */
/* @@@ castNested Warning Warning W369037: Unchecked cast from 'Any' to 'FixedArray<Array<"yes">>'. */

const wrong = [/* @@ wrong */"no"] as FixedArray<"yes">;
const wrongRow = [[/* @@ wrongRow */"no"]] as FixedArray<Array<"yes">>;
/* @@@ wrong Error Semantic error ESE0227: Array element at index 0 with type '"no"' is not compatible with the target array element type '"yes"' */
/* @@@ wrongRow Error Semantic error ESE0227: Array element at index 0 with type '"no"' is not compatible with the target array element type '"yes"' */

type Alias<T> = T;
type Row<T> = Array<T>;
function singleton<T extends Object>(x: T): FixedArray<T> { return /* @@ singleton */[x]; }
function alias<T>(x: T): FixedArray<Alias<T>> { return /* @@ alias */[x]; }
function nested<T>(xs: FixedArray<T>): FixedArray<FixedArray<T>> { return /* @@ nested */[xs]; }
function fill<T>(x: T): FixedArray<T> { return /* @@ fill */new FixedArray<T>(2, x); }
function rowsOf<T extends Object>(x: T): FixedArray<Array<T>> { return [[x]]; }
function rowAlias<T>(x: T): FixedArray<Row<T>> { return [[x]]; }
/* @@@ singleton Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ alias Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ nested Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<FixedArray<T>>'. */
/* @@@ fill Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */

function testArrow(x: () => void): boolean { return x instanceof /* @@ arrowTest */(() => void); }
/* @@@ arrowTest Error Semantic error ESE18871: Cannot check for an instance of erased type '(() => undefined)'. */

function optionalCallback(xs: FixedArray<int | undefined>): void {
    /* @@ callback */forEach(/* @@ input */xs, (n: int | undefined) => {});
}
/* @@@ callback Error Semantic error ESE0127: No matching call signature for forEach(FixedArray<(Int|undefined)>, ((p1: Int|undefined) => undefined)) */
/* @@@ input Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'ValueArray<Char>' at index 1 */

function invalidFill(): void {
    new FixedArray<"yes">(0, /* @@ wrongFill */"no");
}
/* @@@ wrongFill Error Semantic error ESE0318: Type '"no"' cannot be assigned to type '"yes"' */

class Entry {}
function consume(x: FixedArray<Entry>): void {}
function consume(x: Object): void {}
function rejectedArgument(): void { /* @@ badCall */consume(/* @@ unfilledArgument */new FixedArray<Entry>(1)); }
/* @@@ badCall Error Semantic error ESE0127: No matching call signature for consume(...) */
/* @@@ unfilledArgument Error Semantic error ESE461884: Unfilled FixedArray requires element type 'Entry|undefined', got 'Entry'. */

function pack<T extends Object>(...values: FixedArray<T>): FixedArray<T> { return values; }
function packed<T extends Object>(x: T, xs: FixedArray<T>): void {
    /* @@ packed */pack<T>(x);
    /* @@ mixedRest */pack<T>(x, ...xs);
    pack<Array<T>>([x]);
}

class Sink {}
function collect<T extends Object>(this: Sink, ...xs: FixedArray<T>): FixedArray<T> { return xs; }
function relay<T extends Object>(sink: Sink, x: T): FixedArray<T> { return /* @@ extRest */sink.collect<T>(x); }

class RestBox<T> {
    constructor(name: string, ...values: FixedArray<T>) {}
}
function construct<T>(x: T): void { /* @@ ctorRest */new RestBox<T>("box", x); }
class ChildBox<T> extends RestBox<T> {
    constructor(x: T) { /* @@ superRest */super("box", x); }
}

/* @@@ packed Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ mixedRest Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ ctorRest Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ extRest Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ superRest Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */

function emptyRest<T extends Object>(): FixedArray<T> { return /* @@ emptyRest */pack<T>(); }
function noConstructorItems<T>() { /* @@ ctorEmpty */new RestBox<T>("box"); }
class EmptyChildBox<T> extends RestBox<T> {
    constructor() { /* @@ superEmpty */super("box"); }
}

class Collector<T> {
    collect(...xs: FixedArray<T>): FixedArray<T> { return xs; }
}
function restArrow<T>(): (...xs: FixedArray<T>) => FixedArray<T> {
    return /* @@ restArrow */(...xs: FixedArray<T>): FixedArray<T> => xs;
}
function restReference<T extends Object>(): (...xs: FixedArray<T>) => FixedArray<T> {
    return /* @@ restReference */pack<T>;
}
function boundRest<T>(receiver: Collector<T>): (...xs: FixedArray<T>) => FixedArray<T> {
    return /* @@ boundRest */receiver.collect;
}

/* @@@ emptyRest Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ ctorEmpty Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ superEmpty Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ restArrow Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ restReference Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */
/* @@@ boundRest Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<T>'. */

function results<F extends () => Object>(): FixedArray<ReturnType<F>> {
    return /* @@ returnType */[];
}
function awaitedResults<F extends () => Object>(): FixedArray<Awaited<ReturnType<F>>> {
    return /* @@ awaitedReturnType */[];
}
function filtered<T>(): FixedArray<Awaited<NonNullable<Awaited<T>>>> {
    return /* @@ filtered */[];
}
/* @@@ filtered Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<Awaited<NonNullable<Awaited<T>>>>'. */
/* @@@ returnType Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<ReturnType<F>>'. */
/* @@@ awaitedReturnType Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<Awaited<ReturnType<F>>>'. */
