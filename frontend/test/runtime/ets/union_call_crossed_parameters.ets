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

let trace: string = "";
class A {
    f(x: string, y: Object): int {
        arktest.assertEQ(x, "a"); arktest.assertEQ(y, "b");
        trace += "A"; return 1;
    }
}
class B {
    f(x: Object, y: string): int {
        arktest.assertEQ(x, "a"); arktest.assertEQ(y, "b");
        trace += "B"; return 2;
    }
}
function receiver(first: boolean): A | B { trace += "r"; return first ? new A() : new B(); }
function first(): string { trace += "x"; return "a"; }
function second(): string { trace += "y"; return "b"; }
function call(firstReceiver: boolean): int { return receiver(firstReceiver).f(first(), second()); }
function literal(value: A | B): int { return value.f("a", "b"); }
class GenericA { f<T>(x: T, y: Object): int { return 3; } }
class GenericB { f<U>(x: Object, y: U): int { return 4; } }
function generic(value: GenericA | GenericB): int { return value.f("a", "b"); }

enum E { One = 1 }
class CallbackA { f(x: int, cb: () => string): int { return x + cb().length + 10; } }
class CallbackB { f(x: int, cb: () => Object): int { return x + cb().toString().length + 20; } }
function converted(value: CallbackA | CallbackB): int { return value.f(E.One, (): string => "x"); }
function main(): void {
    arktest.assertEQ(call(true), 1); arktest.assertEQ(trace, "rxyA");
    trace = "";
    arktest.assertEQ(call(false), 2); arktest.assertEQ(trace, "rxyB");
    arktest.assertEQ(literal(new A()), 1); arktest.assertEQ(literal(new B()), 2);
    arktest.assertEQ(generic(new GenericA()), 3); arktest.assertEQ(generic(new GenericB()), 4);
    arktest.assertEQ(converted(new CallbackA()), 12);
    arktest.assertEQ(converted(new CallbackB()), 22);
}
