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

/* @@? 19:10 Warning Warning W2323: Overload '(a: Int) => undefined' is unreachable. The earlier overload '(a: Long) => undefined' accepts every matching call. */
/* @@? 22:10 Warning Warning W2323: Overload '(a: Long) => undefined' is unreachable. The earlier overload '(a: Double) => undefined' accepts every matching call. */
/* @@? 25:10 Warning Warning W2323: Overload '(a: Int) => undefined' is unreachable. The earlier overload '(a: Double) => undefined' accepts every matching call. */
/* @@? 28:10 Warning Warning W2323: Overload '(a: Float) => undefined' is unreachable. The earlier overload '(a: Double) => undefined' accepts every matching call. */
/* @@? 31:10 Warning Warning W2323: Overload '(value: Color) => undefined' is unreachable. The earlier overload '(value: Int) => undefined' accepts every matching call. */
