/*
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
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

function asNumber<T>(a: T): number { return a as Number as number; }
function asFloat<T>(a: T): float { return a as Float as float; }
function asLong<T>(a: T): long { return a as Long as long; }
function asShort<T>(a: T): short { return a as Short as short; }
function asChar<T>(a: T): char { return a as Char as char; }
function asByte<T>(a: T): byte { return a as Byte as byte; }
function asString<T>(a: T): string { return a as string; }
function asObject<T>(a: T): Object { return a as Object; }

function main(): void {
    arktest.assertEQ(asNumber<Any>(1.5), 1.5);
    arktest.assertEQ(asFloat<Any>(2.5f), 2.5f);
    arktest.assertEQ(asLong<Any>(37 as long), 37);
    arktest.assertEQ(asShort<Any>(42 as short), 42);
    arktest.assertEQ(asChar<Any>(c'x'), c'x');
    arktest.assertEQ(asByte<Any>(5 as byte), 5);
    arktest.assertEQ(asString<Any>("text"), "text");
    const obj = new Object();
    arktest.assertTrue(asObject<Any>(obj) === obj);
    let rejected = false;
    try { asFloat<Any>(1.5); } catch (e) { rejected = e instanceof ClassCastError; }
    arktest.assertTrue(rejected);
}
