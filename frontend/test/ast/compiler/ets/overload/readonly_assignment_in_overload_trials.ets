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

function firstText(value: string): string { return value; }
function firstText(value: int): string { return value.toString(); }
function firstInt(value: int): string { return value.toString(); }
function firstInt(value: string): string { return value; }
function onlyInt(value: int): string { return value.toString(); }

function check(values: readonly Array<int>): void {
    /* @@ textFirst */firstText(/* @@ textArg */values[0] = 1);
    /* @@ intFirst */firstInt(/* @@ intArg */values[0] = 1);
    /* @@ intOnly */onlyInt(/* @@ onlyArg */values[0] = 1);
}

/* @@@ textFirst Error Semantic error ESE0127: No matching call signature for firstText(...) */
/* @@@ textArg Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
/* @@@ intFirst Error Semantic error ESE0127: No matching call signature for firstInt(...) */
/* @@@ intArg Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
/* @@@ intOnly Error Semantic error ESE0127: No matching call signature for onlyInt(...) */
/* @@@ onlyArg Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
