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

module typed_union_calls

class A {
    call(x: string, y: Object): int { return 1 }
    self(): this { return this }
}

class B {
    call(x: Object, y: string): int { return 2 }
    self(): this { return this }
}

let trace = 0

function receiver(value: A | B): A | B {
    trace = trace * 10 + 1
    return value
}

function argument(position: int): string {
    trace = trace * 10 + position
    return "argument"
}

function dispatch(value: A | B): int {
    // @SuppressWarnings("union-call")
    return receiver(value).call(argument(2), argument(3))
}

function self(value: A | B): A | B {
    // @SuppressWarnings("union-call")
    return value.self()
}

function main(): void {
    const a = new A()
    const b = new B()
    arktest.assertTrue(self(a) === a)
    arktest.assertTrue(self(b) === b)
    arktest.assertEQ(dispatch(a), 1)
    arktest.assertEQ(trace, 123)
    trace = 0
    arktest.assertEQ(dispatch(b), 2)
    arktest.assertEQ(trace, 123)
}
