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


enum Color { RED = "red" }

class A {
    read<T extends Object, U extends T = T>(color: string, value: T, alternate?: U): T {
        return color == "red" ? value : alternate!;
    }
}

class B {
    read<T extends Object, U extends T = T>(color: string, value: T, alternate?: U): T {
        return color == "blue" ? value : alternate!;
    }
    read(color: Object, value: Object): Object { return "selected the later overload"; }
}

function direct(value: A, flag: boolean): string {
    return value.read(flag ? Color.RED : "blue", "direct");
}

function indirect(value: A | B, flag: boolean): string {
    return value.read(flag ? Color.RED : "blue", "union");
}

function explicit(value: A | B, flag: boolean): string {
    return value.read<string>(flag ? Color.RED : "blue", "explicit", "alternate");
}

function main(): void {
    arktest.assertEQ(direct(new A(), true), "direct");
    arktest.assertEQ(indirect(new A(), true), "union");
    arktest.assertEQ(indirect(new B(), false), "union");
    arktest.assertEQ(explicit(new A(), false), "alternate");
    arktest.assertEQ(explicit(new B(), false), "explicit");
}
