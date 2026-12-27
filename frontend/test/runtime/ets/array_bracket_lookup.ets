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

module array_bracket_lookup

namespace Local {
    export class Array<T> {
        mark: int = 17;
    }

    export class ReadonlyArray<T> {
        mark: int = 31;
    }

    export function first(value: int[]): int { return value.mark; }
    export function second(value: readonly int[]): int { return value.mark; }
}

function main(): void {
    arktest.assertEQ(Local.first(new Local.Array<int>()), 17);
    arktest.assertEQ(Local.second(new Local.ReadonlyArray<int>()), 31);
}
