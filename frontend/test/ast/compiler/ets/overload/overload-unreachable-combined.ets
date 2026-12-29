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

function choose1(a: number, b: string, c?: boolean): string { return "a"; }
function choose1(a: number, b: string): number { return 1; }

function choose2(a: number, b: string, c?: boolean): string { return "a"; }
function choose2(a: number, b: string, c: boolean): object { return {}; }

function choose3(a: number, b: string, ...args: boolean[]): string { return "a"; }
function choose3(a: number, b: string, c: boolean): number { return 1; }

function choose4(a: number, b: string, ...args: boolean[]): string { return "a"; }
function choose4(a: number, b: string, c: boolean, d: boolean): object { return {}; }

function choose5(a: number, b: string, ...args: boolean[]): number { return 1; }
function choose5<T extends number>(a: T, b: string, ...args: boolean[]): string { return "a"; }

/* @@? 17:10 Warning Warning W2323: Overload '(a: Double, b: String) => Double' is unreachable. The earlier overload '(a: Double, b: String, c?: Boolean|undefined) => String' accepts every matching call. */
/* @@? 20:10 Warning Warning W2323: Overload '(a: Double, b: String, c: Boolean) => Object' is unreachable. The earlier overload '(a: Double, b: String, c?: Boolean|undefined) => String' accepts every matching call. */
/* @@? 23:10 Warning Warning W2323: Overload '(a: Double, b: String, c: Boolean) => Double' is unreachable. The earlier overload '(a: Double, b: String, ...args: Array<Boolean>) => String' accepts every matching call. */
/* @@? 26:10 Warning Warning W2323: Overload '(a: Double, b: String, c: Boolean, d: Boolean) => Object' is unreachable. The earlier overload '(a: Double, b: String, ...args: Array<Boolean>) => String' accepts every matching call. */
