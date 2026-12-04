/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
    fld1: Int = 42
    fld2: double = 42.0
    fld3: [string, number] = ["abc", 42.0]
    fld4: [string, string] = ["def", "42.0"]
    fixedTuple: [string, number] = ["abc", 42.0]
    fixedStrings: [string, string] = ["def", "42.0"]
    fld5: string | number = 42.0
    fld6: string | number = 42.0
    fld7: string | number | null = 42.0
    fld8: Map<string, string> = new Map<string, string>()
}

class B {
    fld1: Number = 33.0
    fld2: Double = 33.0
    fld3: string[] = ["ghi", "jkl"]
    fld4: string[] = ["mno", "pqr"]
    fixedTuple: FixedArray<string> = ["ghi", "jkl"]
    fixedStrings: FixedArray<string> = ["mno", "pqr"]
    fld5: string | number | null = 33.0
    fld6: string | number | undefined = 33.0
    fld7: string | number | undefined = 33.0
    fld8: Map<string, number> = new Map<string, number>()
}

function check(u: A | B, fromA: boolean) {
    const value = fromA ? 42.0 : 33.0;
    arktest.assertEQ(u.fld1, value);
    arktest.assertEQ(u.fld2, value);
    arktest.assertEQ(u.fld3[0], fromA ? "abc" : "ghi");
    arktest.assertEQ(u.fld4[0], fromA ? "def" : "mno");
    arktest.assertEQ(u.fixedTuple[0], fromA ? "abc" : "ghi");
    arktest.assertEQ(u.fixedStrings[0], fromA ? "def" : "mno");
    arktest.assertEQ(u.fld5, value);
    arktest.assertEQ(u.fld6, value);
    arktest.assertEQ(u.fld7, value);
    arktest.assertEQ(u.fld8.size, 0);
}

function main() {
    check(new A(), true);
    check(new B(), false);
}
