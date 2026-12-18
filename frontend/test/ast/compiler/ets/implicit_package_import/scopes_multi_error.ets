/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

function main(): void {
    return;
}

function main(i : string[]): void {
    return;
}

function main(i : string[], g : int): void {
    return;
}

export default function TestFunc(): void {}
export default function TestFuncToo(): void {}


/* @@? 20:10 Warning Warning W0373: Overloaded 'main' functions are ambiguous as entry points. */
/* @@? 20:15 Warning Warning W0135: The entry point parameter must have type 'FixedArray<string>'. */
/* @@? 24:10 Warning Warning W0133: An entry point accepts at most one argument. */
/* @@? 24:10 Warning Warning W0373: Overloaded 'main' functions are ambiguous as entry points. */
/* @@? 29:1 Error Semantic error ESE0374: Only one default export is allowed in a module */