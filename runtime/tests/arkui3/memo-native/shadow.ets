/**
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

module arkui.shadow
import * as A from arkui.incremental.runtime.annotations
import * as B from arkui.component.builder
import * as S from arkui.incremental.annotation
import { StateContext } from arkui.incremental.runtime.state

type __memo_id_type = string
class __memo_context_type { name: __memo_id_type = "user" }

@interface Builder {}
@interface memo {}

@Builder
function plain(): int { return 12 }

@memo
function local(): int { return 13 }

@A.custom.memo
function nested(): int { return 17 }

let calls = 0

@A.memo
function tracked(): int { return ++calls }

@B.Builder
function component(): int { return ++calls }

@S.Memo
function sdk(): int { return ++calls }

@A.memo_entry
function run(__memo_context: StateContext, __memo_id: int): int {
    return tracked() + component() + sdk()
}

function main() {
    arktest.assertEQ(new __memo_context_type().name, "user")
    arktest.assertEQ(plain() + local() + nested(), 42)
    const context = new StateContext()
    arktest.assertEQ(run(context, 1), 6)
    arktest.assertEQ(run(context, 1), 6)
    arktest.assertEQ(calls, 3)
}
