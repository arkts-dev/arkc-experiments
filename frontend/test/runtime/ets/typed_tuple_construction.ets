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

module typed_tuple_construction

let trace: int = 0;
function mark(step: int): int {
    trace = trace * 10 + step;
    return trace;
}

function pair(value: string): [int, string] { return [mark(1), value]; }
function nested(value: string): [[int, string], int] { return [pair(value), mark(2)]; }
function replace(): [int, int] {
    const value: [int, int] = [mark(3), mark(4)];
    value[0] = mark(5);
    return value;
}

function main(): void {
    const value = nested("name");
    arktest.assertEQ(value[0][0], 1);
    arktest.assertEQ(value[0][1], "name");
    arktest.assertEQ(value[1], 12);
    const changed = replace();
    arktest.assertEQ(changed[0], 12345);
    arktest.assertEQ(changed[1], 1234);
}
