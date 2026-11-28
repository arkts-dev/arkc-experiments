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

function updates<T extends Int>(value: T): void {
    ++/* @@ prefix */value;
    /* @@ postfix */value--;
    /* @@ integral */value <<= 1;
}

function compound<T extends Double>(value: T): void {
    /* @@ addition */value += 0.5;
    /* @@ product */value *= 2.0;
}

function booleanAssignment<T extends Boolean>(value: T): void {
    /* @@ boolean */value &= false;
}

function literal<T extends Double>(): T {
    return /* @@ literal */1.25;
}

function guarded<T>(value: T): void {
    if (value instanceof Double) {
        /* @@ guarded_update */value++;
        /* @@ guarded_assignment */value += 0.5;
    }
}

/* @@@ prefix Error Semantic error ESE0318: Type 'Int' cannot be assigned to type 'T' */
/* @@@ postfix Error Semantic error ESE0318: Type 'Int' cannot be assigned to type 'T' */
/* @@@ integral Error Semantic error ESE0318: Type 'Int' cannot be assigned to type 'T' */
/* @@@ addition Error Semantic error ESE0318: Type 'Double' cannot be assigned to type 'T' */
/* @@@ product Error Semantic error ESE0318: Type 'Double' cannot be assigned to type 'T' */
/* @@@ guarded_update Error Semantic error ESE0318: Type 'Double' cannot be assigned to type '(T & Double)' */
/* @@@ guarded_assignment Error Semantic error ESE0108: Bad operand type, the types of the operands must be numeric type, enum or String. */
/* @@@ boolean Error Semantic error ESE0318: Type 'Boolean' cannot be assigned to type 'T' */
/* @@@ literal Error Semantic error ESE0091: Type 'Double' is not compatible with the enclosing method's return type 'T' */
