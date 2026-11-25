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

enum E { One = 1 }
class GenericInput<T> { f(value: T): Any { return value; } }
class IntegerInput { f(value: int): Any { return value; } }
class GenericMethod { f<T>(value: T): Any { return value; } }
class IntegerMethod { f<U>(value: int): Any { return value; } }

// Populate the same declaration's relation/call caches with an int application.
function validBefore(value: GenericInput<int> | IntegerInput): Any { return value.f(E.One); }
// The applied enum parameter preserves E. The integer parameter extracts its payload.
function classEnum(value: GenericInput<E> | IntegerInput): Any {
    return /* @@ classEnum */value.f(E.One);
}
function methodEnum(value: GenericMethod | IntegerMethod): Any {
    return /* @@ methodEnum */value.f<E>(E.One);
}
// An unbounded T remains an unknown write target.
function unknown<T>(value: GenericInput<T>): Any {
    return /* @@ unknownCall */value.f(/* @@ unknown */E.One);
}

function validAfter(value: GenericMethod | IntegerMethod): Any { return value.f<int>(E.One); }

/* @@@ classEnum Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ methodEnum Error Semantic error ESE0244: Member type must be the same for all union objects. */
/* @@@ unknownCall Error Semantic error ESE0127: No matching call signature for f(E) */
/* @@@ unknown Error Semantic error ESE0046: Type 'E' is not compatible with type 'T' at index 1 */
