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

module memo_callable_provider

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';

let runs = 0;
export function callbackRuns(): int { return runs; }

function append(value: string, suffix: string): string {
    ++runs;
    return value + suffix;
}

@memo
export function apply(value: string, @memo content: (value: string) => string): string {
    return content(value);
}

@memo
function applyTracked(@memo action: (value: string) => string, value: string): string {
    return action(value);
}

function makeSuffix(): string { return "!"; }

@memo
function draw(value: string): string {
    const suffix = makeSuffix();
    const first = apply(value, (text: string): string => { return append(text, suffix); });
    return applyTracked((text: string): string => { return append(text, suffix); }, first);
}

@memo_entry
export function render(__memo_context: StateContext, __memo_id: int, value: string): string {
    return draw(value);
}
