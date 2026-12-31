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

module literal_class_inputs

literal class Options {
    readonly label?: string
    get computed(): int { return 0 }
    set computed(value: int) {}
}

let a: Options = { /* @@ setter */computed: 1 }
let b: Options = { label: "hello", /* @@ duplicate */label: "again" }
let c: Options = { label: "hello" }
function update(): void { /* @@ readonly */c.label = "again" }

/* @@@ setter Error Semantic error ESE0409: Cannot initialize accessor 'computed' in a literal of type 'Options'. */
/* @@@ duplicate Error Semantic error ESE0100: An object literal cannot have multiple properties with the same name. */
/* @@@ readonly Error Semantic error ESE4002: Cannot assign to readonly field 'label'. */
