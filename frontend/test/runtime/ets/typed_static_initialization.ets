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

module typed_static_initialization

let trace: int = 0;
function mark(n: int): int {
    trace = trace * 10 + n;
    return trace;
}
const before = mark(1);

class Fields {
    static readonly first: int = mark(2);
    static readonly middle: int;
    static {
        Fields.middle = mark(3);
    }
    static readonly last: int = mark(4);
}

const after = mark(5);

function main(): void {
    arktest.assertEQ(before, 1);
    arktest.assertEQ(after, 15);
    arktest.assertEQ(Fields.first, 152);
    arktest.assertEQ(Fields.middle, 1523);
    arktest.assertEQ(Fields.last, 15234);
    arktest.assertEQ(trace, 15234);
    arktest.assertEQ(Fields.first, 152);
    arktest.assertEQ(trace, 15234);
}
