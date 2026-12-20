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

module implicit_super_constructor_order

let trace: int = 0;
function mark(step: int): int {
    trace = trace * 10 + step;
    return step;
}

class Base {
    constructor(value: int = mark(2)) {}
    // @SuppressWarnings("unreachable-overload")
    constructor() { mark(9); }
}

class Implicit extends Base {
    field: int = mark(3);
    constructor(value: int = mark(1)) {
        arktest.assertEQ(value, 1);
        mark(4);
    }
}

class Explicit extends Base {
    field: int = mark(3);
    constructor(value: int = mark(1)) {
        super();
        arktest.assertEQ(value, 1);
        mark(4);
    }
}

class ProtectedBase {
    readonly value: int;
    private constructor() {
        this.value = 11;
    }
    protected constructor(value: int = 22) {
        this.value = value;
    }
}
class ProtectedDerived extends ProtectedBase {}

function main(): void {
    arktest.assertEQ(new Implicit().field, 3);
    arktest.assertEQ(trace, 2314);
    trace = 0;
    arktest.assertEQ(new Explicit().field, 3);
    arktest.assertEQ(trace, 1234);
    arktest.assertEQ(new ProtectedDerived().value, 22);
}
