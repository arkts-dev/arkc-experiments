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

module typed_constructors
let trace = 0;
function mark(n: int): int {
    trace = 10 * trace + n;
    return n;
}
class Parent {
    constructor(n: int = mark(2)) { mark(3); }
}
class Child extends Parent {
    x: int = mark(4);
    description: string | undefined;
    constructor(value: int) {
        mark(1);
        super();
        this.x = value;
        mark(5);
    }
    constructor() {
        this(7);
        mark(6);
    }
}
class Plain extends Parent {
    x: int = mark(4);
    constructor() { mark(5); }
}
function main(): void {
    const child = new Child();
    arktest.assertEQ(trace, 123456);
    arktest.assertEQ(child.x, 7);
    arktest.assertEQ(child.description, undefined);
    trace = 0;
    new Plain();
    arktest.assertEQ(trace, 2345);
}
