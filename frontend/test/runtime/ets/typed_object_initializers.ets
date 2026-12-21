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

module typed_object_initializers

let order = 0;
function mark(n: int): string {
    order = order * 10 + n;
    return n.toString();
}

class Parent<T> {
    field: T | undefined;
    copy: T | undefined;
    constructor() { mark(1); }
    set item(value: T) {
        this.copy = this.field;
        mark(4);
        this.field = value;
    }
}

class Child extends Parent<string> {
    last: string = "";
}

function next(fail: boolean): string {
    const value = mark(3);
    if (fail) { throw new Error(); }
    return value;
}

function create(fail: boolean): Child {
    return { field: mark(2), item: next(fail), last: mark(5) };
}

function main() {
    const value = create(false);
    arktest.assertEQ(order, 12345);
    arktest.assertEQ(value.copy, "2");
    arktest.assertEQ(value.field, "3");
    arktest.assertEQ(value.last, "5");
    order = 0;
    arktest.expectThrow(() => { create(true); }, (e) => e instanceof Error);
    arktest.assertEQ(order, 123);
}
