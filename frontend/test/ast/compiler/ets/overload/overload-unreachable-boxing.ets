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

function foo1(a: Double) {}
function foo1(a: double) {}
function foo2(a: Int) {}
function foo2(a: int) {}
function foo3(a: Boolean) {}
function foo3(a: boolean) {}

/* @@? 17:1 Error Semantic error ESE0130: Function foo1 is already declared. */
/* @@? 17:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Double) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Double) => undefined' prevails. */
/* @@? 19:1 Error Semantic error ESE0130: Function foo2 is already declared. */
/* @@? 19:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Int) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Int) => undefined' prevails. */
/* @@? 21:1 Error Semantic error ESE0130: Function foo3 is already declared. */
/* @@? 21:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Boolean) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Boolean) => undefined' prevails. */
