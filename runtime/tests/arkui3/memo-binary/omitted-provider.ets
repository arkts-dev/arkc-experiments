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

module memo_omitted_provider

import { memo, memo_wrap } from 'arkui.incremental.runtime.annotations';

export enum Policy { Stretched, Fixed }

export class Theme {
    readonly value: int;
    constructor(value: int) { this.value = value; }
}

@memo
export function view(value: int, style?: string, @memo content?: () => void): int {
    arktest.assertTrue(style === undefined);
    arktest.assertTrue(content === undefined);
    return value * 10 + 3;
}

@memo
export function column(style: int, policy: Policy, @memo content: () => int): int {
    arktest.assertTrue(policy === Policy.Stretched);
    return 100 * style + content();
}

@memo
export function measured(@memo_wrap theme: Theme, callbacks?: string, @memo content?: () => void): int {
    arktest.assertTrue(callbacks === undefined);
    arktest.assertTrue(content === undefined);
    return theme.value;
}
