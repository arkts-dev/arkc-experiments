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
    firstText(/* @@ textArg */values[0] = 1);
    firstInt(/* @@ intArg */values[0] = 1);
    onlyInt(/* @@ onlyArg */values[0] = 1);
}

/* @@@ textArg Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
/* @@@ intArg Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
/* @@@ onlyArg Error Semantic error ESE0058: Cannot modify an array or tuple content that has the readonly parameter */
