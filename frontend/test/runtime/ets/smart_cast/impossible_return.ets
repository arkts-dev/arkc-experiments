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

class A {}
class B {}

function fromLiteral(x: "a" | "b") {
    if (x === "a" && x === "b") { return new Object(); }
    return "text";
}

function fromClass(x: A | B) {
    if (x instanceof A && x instanceof B) { return new Object(); }
    return "text";
}

function fromLoop<T extends "a" | "b">(x: T) {
    while (x === "a") {
        if (x === "b") { return new Object(); }
        break;
    }
    return "text";
}

function check(value: string) { arktest.assertEQ(value, "text"); }

function main() {
    check(fromLiteral("a"));
    check(fromLiteral("b"));
    check(fromClass(new A()));
    check(fromClass(new B()));
    check(fromLoop<"a" | "b">("a"));
    check(fromLoop<"a" | "b">("b"));
}
