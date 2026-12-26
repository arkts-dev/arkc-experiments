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

module memo_dispatch

import { memo } from 'arkui.incremental.runtime.annotations';

export interface Mapper<T> {
    @memo map(value: T): T;
}

export class Increment implements Mapper<int> {
    @memo map(value: int): int { return value + 1; }
}

export class Base<T> {
    @memo transform(value: T): T { return value; }
}

export type Handler<T> = (x: T) => T;

export class Property {
    @memo private callback: Handler<int> = (x: int): int => x;

    @memo get action(): (x: int) => int { return this.callback; }
    @memo set action(value: Handler<int>) { this.callback = value; }
}

// Both callback values erase to Function2. Only one enclosing method
// receives implicit inputs, so its physical entry is still distinct.
@memo
export function select(@memo callback: () => int): int { return callback(); }
export function select(callback: (x: int, y: int) => int): int { return callback(10, 11); }

export final class Left {
    @memo render(@memo apply: Handler<int>): int { return apply(19); }
}

export final class Right {
    @memo render(@memo apply: Handler<int>): int { return apply(21); }
}

export class BaseAction {
    @memo action(): int { return 41; }
}
