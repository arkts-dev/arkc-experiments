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

type bar = () => number;
function bar(): string { return "result"; }

function reversed(): string { return "result"; }
type reversed = () => number;

namespace Nested {
    export type collision = () => number;
    export function collision(): string { return "result"; }
}

function main(): void {
    let result = bar();
    let result2: bar = () => 123;
    console.log(result, result2());
}

/* @@? 17:10 Error Semantic error ESE0351: The name 'bar' is already declared in this scope. */
/* @@? 19:10 Error Semantic error ESE0351: The name 'reversed' is already declared in this scope. */
/* @@? 23:17 Error Semantic error ESE0351: The name 'collision' is already declared in this scope. */
