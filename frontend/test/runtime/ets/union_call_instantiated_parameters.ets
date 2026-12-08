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

enum E { One = 1 }
class First {
    select<T extends Object>(...values: T[]): T { return values[0]; }
}
class Last {
    select<T extends Object>(...values: T[]): T { return values[values.length - 1]; }
}

function selectFromTuple(receiver: First | Last): string {
    const values: ["first", "last"] = ["first", "last"];
    return receiver.select(...values);
}

class GenericInput<T> { f(value: T): T { return value; } }
class IntegerInput { f(value: int): Any { return value; } }
class NullableInput { f(value: int | undefined): Any { return value; } }
class GenericMethod { f<T>(value: T): T { return value; } }
class IntegerMethod { f<U>(value: int): Any { return value; } }
class InferredInput<T> { f(value: T) { return value; } }
class InferredInteger { f(value: int) { return value; } }
class InferredMethod { f<T>(value: T) { return value; } }
class InferredIntegerMethod { f<U>(value: int) { return value; } }
type Identity<T> = T;
class AliasInput<T> { f(value: Identity<T>): Identity<T> { return value; } }
function classInteger(value: GenericInput<int> | IntegerInput): Any { return value.f(E.One); }
function classNullable(value: GenericInput<int | undefined> | NullableInput): Any { return value.f(E.One); }
function classInferred(value: InferredInput<int> | InferredInteger): Any { return value.f(E.One); }
function methodInteger(value: GenericMethod | IntegerMethod): Any { return value.f<int>(E.One); }
function methodInferred(value: InferredMethod | InferredIntegerMethod): Any { return value.f<int>(E.One); }
function aliasInteger(value: AliasInput<int> | IntegerInput): Any { return value.f(E.One); }
class ArrayInput { f(value: int[]): int[] { return value; } }
class TupleInput { f(value: [int, int]): [int, int] { return value; } }
class TupleMethod { f<U>(value: [int, int]): [int, int] { return value; } }
function arrayInteger(value: GenericInput<int[]> | ArrayInput): int[] { return value.f([E.One]); }
function tupleInteger(value: GenericInput<[int, int]> | TupleInput, input: [int, int]): [int, int] {
    return value.f(input);
}
function tupleMethod(value: GenericMethod | TupleMethod, input: [int, int]): [int, int] {
    return value.f<[int, int]>(input);
}
function classUndefined(value: GenericInput<int | undefined> | NullableInput): Any { return value.f(undefined); }
class AliasMethod { f<U>(value: Identity<U>): Identity<U> { return value; } }
function forwardedClass<T>(receiver: GenericInput<T> | AliasInput<T>, value: T): T {
    return receiver.f(value);
}
function forwardedMethod<T>(receiver: GenericMethod | AliasMethod, value: T): T {
    return receiver.f<T>(value);
}
function integer(value: Any): void {
    arktest.assertTrue(value instanceof Int);
    arktest.assertFalse(value instanceof E);
    arktest.assertEQ(value, 1);
}
function main(): void {
    arktest.assertEQ(selectFromTuple(new First()), "first");
    arktest.assertEQ(selectFromTuple(new Last()), "last");
    integer(classInteger(new GenericInput<int>()));
    integer(classInteger(new IntegerInput()));
    integer(classNullable(new GenericInput<int | undefined>()));
    integer(classNullable(new NullableInput()));
    integer(classInferred(new InferredInput<int>()));
    integer(classInferred(new InferredInteger()));
    integer(methodInteger(new GenericMethod()));
    integer(methodInteger(new IntegerMethod()));
    integer(methodInferred(new InferredMethod()));
    integer(methodInferred(new InferredIntegerMethod()));
    integer(aliasInteger(new AliasInput<int>()));
    integer(aliasInteger(new IntegerInput()));
    integer(forwardedClass<int>(new GenericInput<int>(), 1));
    integer(forwardedClass<int>(new AliasInput<int>(), 1));
    integer(forwardedMethod<int>(new GenericMethod(), 1));
    integer(forwardedMethod<int>(new AliasMethod(), 1));
    arktest.assertTrue(forwardedClass<E>(new AliasInput<E>(), E.One) instanceof E);
    arktest.assertTrue(forwardedMethod<E>(new AliasMethod(), E.One) instanceof E);
    arktest.assertEQ(forwardedClass<undefined>(new GenericInput<undefined>(), undefined), undefined);
    arktest.assertEQ(forwardedMethod<undefined>(new GenericMethod(), undefined), undefined);
    arktest.assertEQ(classUndefined(new GenericInput<int | undefined>()), undefined);
    arktest.assertEQ(classUndefined(new NullableInput()), undefined);
    integer(arrayInteger(new GenericInput<int[]>())[0]);
    integer(arrayInteger(new ArrayInput())[0]);
    const pair: [int, int] = [1, 2];
    arktest.assertEQ(tupleInteger(new GenericInput<[int, int]>(), pair)[1], 2);
    arktest.assertEQ(tupleInteger(new TupleInput(), pair)[1], 2);
    arktest.assertEQ(tupleMethod(new GenericMethod(), pair)[1], 2);
    arktest.assertEQ(tupleMethod(new TupleMethod(), pair)[1], 2);
}
