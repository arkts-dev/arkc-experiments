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

final class Numbers { $_get(i: int): int { return i + 1; } }
final class Words { $_get(i: int): string { return "word"; } }

function named(x: Numbers | Words): int | string { return x.$_get(0); }
function indexed(x: Numbers | Words): int | string { return x[0]; }

enum Index { Zero = 0 }

final class Lookup<K> {
    $_get(key: K): string { return "generic"; }
}

function mixed(xs: FixedArray<int> | Words, index: Index): int | string { return xs[index]; }

function generic(xs: FixedArray<int> | Lookup<int>, index: Index): int | string { return xs[index]; }

function evaluatedOnce(xs: Numbers | Words, count: int[]): int | string {
    return xs[count[0]++];
}

function main() {
    arktest.assertEQ(named(new Numbers()), 1);
    arktest.assertEQ(indexed(new Numbers()), 1);
    arktest.assertEQ(named(new Words()), "word");
    arktest.assertEQ(indexed(new Words()), "word");
    const xs: FixedArray<int> = [17];
    arktest.assertEQ(mixed(xs, Index.Zero), 17);
    arktest.assertEQ(mixed(new Words(), Index.Zero), "word");
    arktest.assertEQ(generic(xs, Index.Zero), 17);
    arktest.assertEQ(generic(new Lookup<int>(), Index.Zero), "generic");
    const count: int[] = [0];
    arktest.assertEQ(evaluatedOnce(new Numbers(), count), 1);
    arktest.assertEQ(evaluatedOnce(new Words(), count), "word");
    arktest.assertEQ(count[0], 2);
}
