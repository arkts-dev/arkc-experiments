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

module memo_computed_provider

import { memo, memo_wrap } from 'arkui.incremental.runtime.annotations';

export interface TextStyle {
    readonly value: int;
    readonly format: (offset: int) => int;
}

export class Style {
    readonly value: int;
    constructor(value: int) { this.value = value; }
}

@memo
export function draw(before: int, @memo_wrap style: TextStyle, after: int, @memo_wrap margin: Style): int {
    return before * 10000 + style.value * 100 + style.format(after) + margin.value;
}
