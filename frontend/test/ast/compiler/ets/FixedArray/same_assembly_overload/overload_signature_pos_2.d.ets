/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

//With rest parameter
export class A<T> {}
export function foo(a:A<number>):void
export function foo(a:A<string>):number
export function foo(a:int, b:int):void
export function foo(a:double):void
export function foo(...args:FixedArray<string>):void
/* @@? 19:1 Error Semantic error ESE0131: Another overload of 'foo' has the same runtime parameter types. */
