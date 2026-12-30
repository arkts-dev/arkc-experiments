/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

type Quoted = /* @@ quoted */"yes";
type Multiline = /* @@ multiline */`yes
no`;
type Nested = Array</* @@ nested */"no">;

function target(value: string): boolean {
    return value instanceof /* @@ target */"yes";
}

function pass<T>(value: T): T { return value; }

function maps(value: Map<string, int>): void {
    pass<Map</* @@ key1 */"a" | /* @@ key2 */"b", int>>(value);
}

/* @@@ key1 Error Syntax error ESY0138: Expected a type. */
/* @@@ key2 Error Syntax error ESY0138: Expected a type. */
/* @@@ quoted Error Syntax error ESY0138: Expected a type. */
/* @@@ multiline Error Syntax error ESY0138: Expected a type. */
/* @@@ nested Error Syntax error ESY0138: Expected a type. */
/* @@@ target Error Syntax error ESY0138: Expected a type. */
