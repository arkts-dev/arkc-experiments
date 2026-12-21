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

module readonly_array_spread

function size(...items: readonly int[]): int {
    return items.length;
}

function main(): void {
    const source: readonly int[] = [1, 2];
    arktest.assertEQ(size(...source), 2);

    const copy: int[] = [...source];
    copy[0] = 9;
    arktest.assertEQ(source[0], 1);

    const joined: readonly int[] = [0, ...source, 3];
    arktest.assertEQ(joined.length, 4);
    arktest.assertEQ(joined[2], 2);
}
