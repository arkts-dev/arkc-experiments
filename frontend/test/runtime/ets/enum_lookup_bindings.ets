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

module enum_lookup_bindings;

enum name { A = 10, B = A + 1 }
enum value { A = 20, B = A + 1 }
enum i { A = 30, B = A + 1 }
enum Same { Same = 40, Next = Same + 1 }

namespace Local {
    export class Enum {}
    export class Error {}
    export class IllegalArgumentError {}
    export enum State { Ready, Running }
}

function main(): void {
    arktest.assertTrue(Local.State.valueOf("Ready") === Local.State.Ready);
    arktest.expectThrow(() => { Local.State.valueOf("missing"); }, e => e instanceof IllegalArgumentError);
    arktest.expectThrow(() => { Local.State.fromValue(99); }, e => e instanceof Error);
    arktest.assertTrue(name.valueOf("B") === name.B);
    arktest.assertTrue(value.fromValue(21) === value.B);
    arktest.assertTrue(i.valueOf("B") === i.B);
    arktest.assertTrue(i.fromValue(31) === i.B);
    arktest.assertTrue(Same.fromValue(41) === Same.Next);
    arktest.assertTrue(Same.valueOf("Same") === Same.Same);
}
