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

enum E { One = 1 }
class A {
    f(value: string): int { return value.length; }
    f(value: int): int { return value + 10; }
}
class B {
    f(value: string): int { return value.length + 20; }
    f(value: boolean): int { return value ? 30 : 40; }
}
function both(value: A | B): int { return value.f("ab"); }
class ObjectFirst {
    f(value: Object): int { arktest.assertTrue(value instanceof E); return 50; }
    // @SuppressWarnings("W2323")
    f(value: int): int { return 60; }
}
class ObjectOnly {
    f(value: Object): int { arktest.assertTrue(value instanceof E); return 70; }
}
function ordered(value: ObjectFirst | ObjectOnly): int { return value.f(E.One); }
class Generic<T> {
    f(value: T): int { arktest.assertTrue(value instanceof Int); return 80; }
    f(value: long): int { return 90; }
}
class Integer { f(value: int): int { return value + 100; } }
function instantiated(value: Generic<int> | Integer): int { return value.f(E.One); }
function main(): void {
    arktest.assertEQ(both(new A()), 2); arktest.assertEQ(both(new B()), 22);
    arktest.assertEQ(ordered(new ObjectFirst()), 50); arktest.assertEQ(ordered(new ObjectOnly()), 70);
    arktest.assertEQ(instantiated(new Generic<int>()), 80);
    arktest.assertEQ(instantiated(new Integer()), 101);
}
