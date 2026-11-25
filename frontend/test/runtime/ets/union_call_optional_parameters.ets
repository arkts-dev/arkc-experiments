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

class A { f(value?: string): int { return value == undefined ? 1 : value.length; } }
class B { f(value: string): int { return value.length + 10; } }
function supplied(value: A | B): int { return value.f("ab"); }
class CallbackA { f(cb?: (x: string) => string): int { return cb == undefined ? 3 : cb("a").length; } }
class CallbackB { f(cb?: (x: string) => Object): int { return cb == undefined ? 4 : cb("a").toString().length + 10; } }
function omitted(value: CallbackA | CallbackB): int { return value.f(); }
function callback(value: CallbackA | CallbackB): int { return value.f(x => x + "!"); }
function main(): void {
    arktest.assertEQ(supplied(new A()), 2); arktest.assertEQ(supplied(new B()), 12);
    arktest.assertEQ(omitted(new CallbackA()), 3); arktest.assertEQ(omitted(new CallbackB()), 4);
    arktest.assertEQ(callback(new CallbackA()), 2); arktest.assertEQ(callback(new CallbackB()), 12);
}
