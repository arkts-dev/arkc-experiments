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

class A {
    run(f: (value: string) => string): int { return f("a") == "a!" ? 1 : 0; }
}
class B {
    run(f: (value: string) => Object): int { return f("a") == "a!" ? 2 : 0; }
}
function named(x: A | B): int {
    const f: (value: string) => string = (value: string): string => value + "!";
    return x.run(f);
}
function inline(x: A | B): int {
    return x.run((value: string): string => value + "!");
}
function inferred(x: A | B): int {
    return x.run(value => value + "!");
}
function reversed(x: B | A): int {
    return x.run(value => value + "!");
}
interface Data { name: string }
class Objects {
    take(value: Object): int { return 3; }
}
class Records {
    take(value: Data): int { return value.name.length; }
}
class Arrays {
    take(value: Array<string>): int { return value.length; }
}
function objectLiteral(x: Objects | Records): int {
    return x.take({ name: "name" });
}
function arrayLiteral(x: Objects | Arrays): int {
    return x.take([]);
}
function main() {
    arktest.assertEQ(objectLiteral(new Objects()), 3);
    arktest.assertEQ(objectLiteral(new Records()), 4);
    arktest.assertEQ(arrayLiteral(new Objects()), 3);
    arktest.assertEQ(arrayLiteral(new Arrays()), 0);
    arktest.assertEQ(inferred(new A()), 1);
    arktest.assertEQ(inferred(new B()), 2);
    arktest.assertEQ(reversed(new A()), 1);
    arktest.assertEQ(reversed(new B()), 2);
    arktest.assertEQ(named(new A()), 1);
    arktest.assertEQ(named(new B()), 2);
    arktest.assertEQ(inline(new A()), 1);
    arktest.assertEQ(inline(new B()), 2);
}
