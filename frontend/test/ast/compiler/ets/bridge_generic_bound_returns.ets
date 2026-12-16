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

interface Base { read<T extends Derived>(): T; }
interface Derived extends Base { read<T extends Base>(): T; }
let entered: int = 0;
class Implementation implements Derived {
    read<T extends Base>(): T { entered++; throw new Error("selected implementation"); }
}
class BaseOnly implements Base {
    read<T extends Derived>(): T { throw new Error("unused"); }
}
function throughBase(value: Base): void {
    try { value.read<Implementation>(); }
    catch (error) {
        arktest.assertEQ((error as Error).message, "selected implementation");
        return;
    }
    arktest.assertTrue(false);
}
function throughDerived(value: Derived): void {
    try { value.read<BaseOnly>(); }
    catch (error) {
        arktest.assertEQ((error as Error).message, "selected implementation");
        return;
    }
    arktest.assertTrue(false);
}
namespace WithValue {
    export interface Base { read<T extends Derived>(value: T): T; }
    export interface Derived extends Base { read<T extends Base>(value: T): T; }
    export class Reader implements Derived {
        read<T extends Base>(value: T): T { return value; }
    }
    export class BaseOnly implements Base {
        read<T extends Derived>(value: T): T { return value; }
    }
    export function base(value: Base, item: Reader): Reader { return value.read<Reader>(item); }
    export function derived(value: Derived, item: BaseOnly): BaseOnly { return value.read<BaseOnly>(item); }
}
function main() {
    const value = new Implementation();
    throughBase(value);
    throughDerived(value);
    arktest.assertEQ(entered, 2);
    const reader = new WithValue.Reader();
    const item = new WithValue.BaseOnly();
    arktest.assertTrue(WithValue.base(reader, reader) === reader);
    arktest.assertTrue(WithValue.derived(reader, item) === item);
}

/* @@? 17:34 Error Semantic error ESE150729: Class member read with type T in Derived cannot override read with type T field from class Base because the overriding type parameter's constraints are not compatible with type parameter constraints of the overridden method. */
/* @@? 19:41 Error Semantic error ESE0190: Implementation is not abstract and does not override abstract method read<T>(): T in Base */
/* @@? 20:9 Error Semantic error ESE150729: Class member read with type T in Implementation cannot override read with type T field from class Base because the overriding type parameter's constraints are not compatible with type parameter constraints of the overridden method. */
/* @@? 43:45 Error Semantic error ESE150729: Class member read with type T in Derived cannot override read with type T field from class Base because the overriding type parameter's constraints are not compatible with type parameter constraints of the overridden method. */
/* @@? 44:44 Error Semantic error ESE0190: Reader is not abstract and does not override abstract method read<T>(value: T): T in Base */
/* @@? 45:13 Error Semantic error ESE150729: Class member read with type T in Reader cannot override read with type T field from class Base because the overriding type parameter's constraints are not compatible with type parameter constraints of the overridden method. */
