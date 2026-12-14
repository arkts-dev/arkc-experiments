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

enum Color { Red, Green }

function choose1(a: long) {}
function choose1(a: int) {}

function choose2(a: double) {}
function choose2(a: long) {}

function choose3(a: double) {}
function choose3(a: int) {}

function choose4(a: double) {}
function choose4(a: float) {}

function choose5(value: int): void {}
function choose5(value: Color): void {}

function choose6(value: Color): void {}
function choose6(value: int): void {}

/* @@? 19:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Int) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Long) => undefined' prevails. */
/* @@? 22:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Long) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Double) => undefined' prevails. */
/* @@? 25:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Int) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Double) => undefined' prevails. */
/* @@? 28:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(a: Float) => undefined' will never be selected for a call, as the preceding entity with the signature '(a: Double) => undefined' prevails. */
/* @@? 31:10 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(value: Color) => undefined' will never be selected for a call, as the preceding entity with the signature '(value: Int) => undefined' prevails. */
