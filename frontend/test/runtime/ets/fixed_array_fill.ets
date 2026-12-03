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

class FillValue {}

let trace = "";
function size(n: int): int {
    trace += "s";
    return n;
}
function item(): FillValue {
    trace += "v";
    return new FillValue();
}

function main(): void {
    const items = new FixedArray<FillValue>(size(2), item());
    arktest.assertEQ(trace, "sv");
    arktest.assertTrue(items[0] === items[1]);

    trace = "";
    new FixedArray<FillValue>(size(0), item());
    arktest.assertEQ(trace, "sv");

    const functions = new FixedArray<(n: int) => int>(2, n => n + 1);
    arktest.assertTrue(functions[0] === functions[1]);
    arktest.assertEQ(functions[0](3), 4);
}
