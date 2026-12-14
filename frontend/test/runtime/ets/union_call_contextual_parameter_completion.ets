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

class A { f<T>(value: T): T { return value; } }
class B { f<U>(value: U): U { return value; } }
function apply<T>(cb: (value: T) => T, value: T): T { return cb(value); }
// The callback is checked provisionally before the second argument determines
// T. Its union-call bindings must be recomputed with the completed parameter.
function text(receiver: A | B): string { return apply(x => receiver.f(x), "a"); }
function numeric(receiver: A | B): int { return apply(x => receiver.f(x), 7); }
function nested(receiver: A | B): string { return apply(x => apply(y => receiver.f(y), x), "b"); }
function main(): void {
    arktest.assertEQ(text(new A()), "a"); arktest.assertEQ(text(new B()), "a");
    arktest.assertEQ(numeric(new A()), 7); arktest.assertEQ(numeric(new B()), 7);
    arktest.assertEQ(nested(new A()), "b"); arktest.assertEQ(nested(new B()), "b");
}
