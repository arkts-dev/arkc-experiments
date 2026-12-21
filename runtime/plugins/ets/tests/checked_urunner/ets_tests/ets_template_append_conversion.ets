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

//! DEFINE_FRONTEND_OPTIONS DEFAULT ARGS
//! RUN_FRONTEND options: "--ets-strings-concat=false"
//! CHECKER append-mode reference and void interpolation
//! RUN entry: "ets_template_append_conversion::main"

module ets_template_append_conversion

let effects = 0;

function noValue(): void { ++effects; }
function erased(value: Any): string { return `<${value}>`; }
function nullable(value: string | null): string { return `<${value}>`; }
function absent(): string { return `<${noValue()}>`; }

function main(): void {
    arktest.assertEQ(erased(undefined), "<undefined>");
    arktest.assertEQ(erased(null), "<null>");
    arktest.assertEQ(erased(42), "<42>");
    arktest.assertEQ(nullable(null), "<null>");
    arktest.assertEQ(nullable("text"), "<text>");
    arktest.assertEQ(absent(), "<undefined>");
    arktest.assertEQ(effects, 1);
}
