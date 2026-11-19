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

function narrow<U>(value: U | ReadonlyArray<U>): void {
    if (value instanceof ReadonlyArray) {
        // U may itself be an array with a different element type.
        let vv: ReadonlyArray<U> = /* @@ unsafe */value;
    }
}

function distinct(value: ReadonlyArray<Int> | ReadonlyArray<String>): void {
    if (value instanceof ReadonlyArray) {
        let vv: ReadonlyArray<Int> = /* @@ distinct */value;
    }
}

function main(): void {}

/* @@@ unsafe Error Semantic error ESE0318: Type 'Readonly<ReadonlyArray<Any>>' cannot be assigned to type 'Readonly<ReadonlyArray<U>>' */
/* @@@ distinct Error Semantic error ESE0318: Type 'Readonly<ReadonlyArray<Int>>|Readonly<ReadonlyArray<String>>' cannot be assigned to type 'Readonly<ReadonlyArray<Int>>' */
/* @@? 24:9 Warning Warning W1001506: the value of the instanceof expression is known at compile-time as true */
