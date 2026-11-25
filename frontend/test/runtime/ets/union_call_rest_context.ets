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

class A { f<T>(...values: T[]): T { return values[0]; } }
class B { f<U>(...values: U[]): U { return values[0]; } }
function inferred(value: A | B): string { return value.f("a", "b"); }
function explicit(value: A | B): string { return value.f<string>("a", "b"); }
function spread(value: A | B, input: string[]): string { return value.f<string>(...input); }
class TupleA { f(...values: [int, string]): string { return values[1]; } }
class TupleB { f(...values: [int, string]): string { return values[1]; } }
function tuple(value: TupleA | TupleB): string { return value.f(7, "a"); }
enum E { One = 1 }
function converted(value: A | B): int { return value.f<int>(E.One); }
function forwarded<T>(receiver: A | B, value: T): T { return receiver.f(value); }
function main(): void {
    arktest.assertEQ(inferred(new A()), "a"); arktest.assertEQ(inferred(new B()), "a");
    arktest.assertEQ(explicit(new A()), "a"); arktest.assertEQ(explicit(new B()), "a");
    arktest.assertEQ(spread(new A(), ["a"]), "a"); arktest.assertEQ(spread(new B(), ["a"]), "a");
    arktest.assertEQ(tuple(new TupleA()), "a"); arktest.assertEQ(tuple(new TupleB()), "a");
    arktest.assertEQ(converted(new A()), 1); arktest.assertEQ(converted(new B()), 1);
    arktest.assertEQ(forwarded<string>(new A(), "a"), "a");
    arktest.assertEQ(forwarded<string>(new B(), "a"), "a");
    arktest.assertTrue(forwarded<E>(new A(), E.One) instanceof E);
    arktest.assertTrue(forwarded<E>(new B(), E.One) instanceof E);
}
