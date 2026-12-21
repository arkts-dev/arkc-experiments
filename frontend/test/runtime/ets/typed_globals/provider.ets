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

/*---
tags: [not-a-test]
---*/

module typed_global_provider

let initializations = 0;
let reads = 0;

function initialize(): int {
    ++initializations;
    return 17;
}

const hidden = initialize();
export const value: int = initialize();
export const missing: undefined = undefined;

export get current(): int {
    ++reads;
    return hidden + reads;
}

export function initializationCount(): int { return initializations; }
export function getterCount(): int { return reads; }

let assigned = 0;
get selected(): int { return assigned; }
set selected(value: int) { assigned = value; }

export class Registry {
    static get last(): int { return selected; }
    static set last(value: int) { selected = value; }
    static get snapshot(): int { return current; }
}
