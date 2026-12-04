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

class Base {}
final class Plain extends Base {}
final class Callable extends Base implements Function {
    unsafeCall(...args: FixedArray<Any>): Any { return undefined; }
    get name(): string { return "callable"; }
}

function tag(x: Base): "object" | "function" { return typeof x; }
function direct(x: Callable): "function" { return typeof x; }
function plain(x: Plain): "object" { return typeof x; }
function throughInterface(x: Function): "function" { return typeof x; }

function main() {
    const value = new Callable();
    arktest.assertEQ(tag(value), "function");
    arktest.assertEQ(tag(new Plain()), "object");
    arktest.assertEQ(direct(value), "function");
    arktest.assertEQ(throughInterface(value), "function");
    arktest.assertEQ(plain(new Plain()), "object");
}
