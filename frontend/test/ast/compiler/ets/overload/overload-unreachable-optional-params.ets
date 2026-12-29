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

function choose1(a: number, b?: number) {}
function choose1(a: number) {}

function choose2(a: number, b?: number) {}
function choose2(a: number, b: number) {}

function choose3(a: number, b?: number, c?: number) {}
function choose3(a: number, b: number) {}

function choose4(a: number, b?: number, c?: number) {}
function choose4(a: number, b: number, c: number) {}

/* @@? 17:10 Warning Warning W2323: Overload '(a: Double) => undefined' is unreachable. The earlier overload '(a: Double, b?: Double|undefined) => undefined' accepts every matching call. */
/* @@? 20:10 Warning Warning W2323: Overload '(a: Double, b: Double) => undefined' is unreachable. The earlier overload '(a: Double, b?: Double|undefined) => undefined' accepts every matching call. */
/* @@? 23:10 Warning Warning W2323: Overload '(a: Double, b: Double) => undefined' is unreachable. The earlier overload '(a: Double, b?: Double|undefined, c?: Double|undefined) => undefined' accepts every matching call. */
/* @@? 26:10 Warning Warning W2323: Overload '(a: Double, b: Double, c: Double) => undefined' is unreachable. The earlier overload '(a: Double, b?: Double|undefined, c?: Double|undefined) => undefined' accepts every matching call. */
