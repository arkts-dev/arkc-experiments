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

class A { f<T>(value: T, cb: (x: T) => string): int { return cb(value).length; } }
class B { f<U>(value: U, cb: (x: U) => Object): int { return cb(value).toString().length + 10; } }
function inline(value: A | B): int { return value.f("a", x => x + "!"); }
function reversed(value: B | A): int { return value.f("a", x => x + "!"); }
function named(value: A | B): int {
    const cb: (x: string) => string = x => x + "!";
    return value.f("a", cb);
}
function main(): void {
    arktest.assertEQ(inline(new A()), 2); arktest.assertEQ(inline(new B()), 12);
    arktest.assertEQ(reversed(new A()), 2); arktest.assertEQ(reversed(new B()), 12);
    arktest.assertEQ(named(new A()), 2); arktest.assertEQ(named(new B()), 12);
}
