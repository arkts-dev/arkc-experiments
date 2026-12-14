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

class AssertionBox<T> {}
type AssertionLiteral = "yes";
type AssertionLiteralUnion = "yes" | "ok";
function erasedString(value: string): AssertionLiteral { return /* @@ literal */value as AssertionLiteral; }
function erasedUnion(value: string): AssertionLiteralUnion { return /* @@ union */value as AssertionLiteralUnion; }
function erasedParameter<T>(value: Object): T { return /* @@ parameter */value as T; }
function erasedArgument(value: Object): AssertionBox<string> { return /* @@ generic */value as AssertionBox<string>; }
function erasedArrow(value: Object): (arg: int) => string { return /* @@ arrow */value as (arg: int) => string; }
function checkedClass(value: Object): boolean { return value instanceof AssertionBox; }
function sameString(value: string): string { return value as string; }
function impossible(): bigint { return "a" as bigint; }
function literals(): boolean { return "a" == "b"; }
/* @@@ literal Warning Warning W369037: Unchecked cast from 'String' to '"yes"'. */
/* @@@ union Warning Warning W369037: Unchecked cast from 'String' to '"yes"|"ok"'. */
/* @@@ parameter Warning Warning W369037: Unchecked cast from 'Object' to 'T'. */
/* @@@ generic Warning Warning W369037: Unchecked cast from 'Object' to 'AssertionBox<String>'. */
/* @@@ arrow Warning Warning W369037: Unchecked cast from 'Object' to '((p1: Int) => String)'. */
/* @@? 26:40 Warning Warning W682544: Cast from '"a"' to 'BigInt' always fails. */
/* @@? 27:39 Warning Warning W378312: This test is always false. */
/* @@? 25:53 Warning Warning W816719: This cast has no effect. */
