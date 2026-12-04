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

type Sequence = double[] | [double, double];

function size(xs: Sequence): int { return xs.length; }
function reversed(xs: [double, double] | double[]): int { return xs.length; }
function values(xs: [double, double, string] | boolean[]): int { return xs.length; }

function main() {
    const named: Sequence = [1, 2, 3];
    arktest.assertEQ(size(named), 3);
    arktest.assertEQ(size([1, 2, 3]), 3);
    arktest.assertEQ(reversed([1, 2, 3]), 3);
    const pair: [double, double] = [1, 2];
    arktest.assertEQ(size([...pair, 3]), 3);
    arktest.assertEQ(values([...pair, "end"]), 3);
}
