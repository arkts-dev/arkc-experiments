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

function equal(x: long, y: double): boolean { return /* @@ eq */x == y; }
function different(x: Double, y: Long): boolean { return /* @@ strict */x !== y; }
function order(c: char, x: short): boolean { return /* @@ order */c > x; }

function shift(x: float, y: int): int { return /* @@ shift */x << y; }
function mask(x: int): int { return /* @@ mask */x & 1.0; }
function invert(x: double): int { return /* @@ invert */~x; }
function literal(): boolean { return /* @@ literal */9007199254740993 == 9007199254740992.0; }


enum Weight: double { One = 1.0 }
function enumMask(value: Weight): int { return /* @@ enumMask */1 & value; }
function enumInvert(value: Weight): int { return /* @@ enumInvert */~value; }

/* @@@ eq Error Semantic error ESE0105: Operator '==' cannot be applied to types 'Long' and 'Double'. */
/* @@@ strict Error Semantic error ESE0105: Operator '!==' cannot be applied to types 'Double' and 'Long'. */
/* @@@ order Error Semantic error ESE0105: Operator '>' cannot be applied to types 'Char' and 'Short'. */
/* @@@ shift Error Semantic error ESE0105: Operator '<<' cannot be applied to types 'Float' and 'Int'. */
/* @@@ mask Error Semantic error ESE0105: Operator '&' cannot be applied to types 'Int' and 'Double'. */
/* @@@ invert Error Semantic error ESE770590: Operator '~' requires an integer operand. */
/* @@@ literal Error Semantic error ESE0105: Operator '==' cannot be applied to types 'Long' and 'Double'. */
/* @@@ enumMask Error Semantic error ESE0105: Operator '&' cannot be applied to types 'Int' and 'Weight'. */
/* @@@ enumInvert Error Semantic error ESE770590: Operator '~' requires an integer operand. */
