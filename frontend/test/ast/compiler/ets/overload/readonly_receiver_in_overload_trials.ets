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

class Counter {
    count: int = 0;
    bump(): int { return ++this.count; }
}

function firstText(value: string): string { return value; }
function firstText(value: int): string { return value.toString(); }
function firstInt(value: int): string { return value.toString(); }
function firstInt(value: string): string { return value; }
function onlyInt(value: int): string { return value.toString(); }

function check(counter: Readonly<Counter>): void {
    /* @@ textFirst */firstText(/* @@ textArg */counter.bump());
    /* @@ intFirst */firstInt(/* @@ intArg */counter.bump());
    /* @@ intOnly */onlyInt(/* @@ onlyArg */counter.bump());
}

/* @@@ textFirst Error Semantic error ESE0127: No matching call signature for firstText(Int) */
/* @@@ textArg Error Semantic error ESE0027: Cannot call readonly type methods. */
/* @@@ intFirst Error Semantic error ESE0127: No matching call signature for firstInt(Int) */
/* @@@ intArg Error Semantic error ESE0027: Cannot call readonly type methods. */
/* @@@ intArg Error Semantic error ESE0046: Type 'Int' is not compatible with type 'String' at index 1 */
/* @@@ intOnly Error Semantic error ESE0127: No matching call signature for onlyInt(Int) */
/* @@@ onlyArg Error Semantic error ESE0027: Cannot call readonly type methods. */
