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

class A { f(value?: string, ...rest: []): int { return value == undefined ? 1 : 2; } }
class B { f(value?: string, ...rest: []): int { return value == undefined ? 3 : 4; } }
function call(value: A | B): int { return value.f(); }
class Fixed { f(value?: string, ...rest: FixedArray<int>): int { return rest.length; } }
class Constructed {
    result: int;
    constructor(first?: string, second?: int, ...rest: []) {
        arktest.assertEQ(first, undefined);
        arktest.assertEQ(second, undefined);
        this.result = rest.length;
    }
}
class DifferentA { f(value?: string, ...rest: int[]): int { return value == undefined ? 5 : 6; } }
class DifferentB { f(value?: int, ...rest: int[]): int { return value == undefined ? 7 : 8; } }
function different(value: DifferentA | DifferentB): int { return value.f(); }
function main(): void {
    arktest.assertEQ(new A().f(), 1);
    arktest.assertEQ(call(new A()), 1); arktest.assertEQ(call(new B()), 3);
    arktest.assertEQ(new Fixed().f(), 0);
    arktest.assertEQ(new Constructed().result, 0);
    arktest.assertEQ(different(new DifferentA()), 5);
    arktest.assertEQ(different(new DifferentB()), 7);
}
