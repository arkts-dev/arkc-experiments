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

module arkui.incremental.runtime.memo.entry
import { StateContext } from 'arkui.incremental.runtime.state';
import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
@memo_entry
export function memoEntry1<T, R>(__memo_context: StateContext, __memo_id: int, @memo fn: (x: T) => R, x: T): R {
    return fn(x);
}
@memo_entry
export function memoEntry<T>(__memo_context: StateContext, __memo_id: int, @memo fn: () => T): T { return fn(); }
@memo_entry
export function memoEntry2<T, S, R>(__memo_context: StateContext, __memo_id: int, @memo fn: (x: T, y: S) => R, x: T, y: S): R { return fn(x, y); }
