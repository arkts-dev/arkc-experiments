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

enum Code { One = 1 }

function integer(x: Any): int {
    const matched = typeof x === "int";
    if (matched) { return x; }
    return -1;
}

function real(x: Any): double {
    if ("number" == typeof x) { return x; }
    return -1.0;
}

function width(x: Any): int {
    if (typeof x === "byte") {
        const value: byte = x;
        return value + 10;
    }
    if (typeof x === "short") {
        const value: short = x;
        return value + 20;
    }
    if (typeof x === "long") {
        const value: long = x;
        return value.toInt() + 30;
    }
    if (typeof x === "float") {
        const value: float = x;
        return value.toInt() + 40;
    }
    return -1;
}

function main() {
    arktest.assertEQ(width(1 as byte), 11);
    arktest.assertEQ(width(1 as short), 21);
    arktest.assertEQ(width(1 as long), 31);
    arktest.assertEQ(width(1.0f), 41);
    arktest.assertEQ(width(1), -1);
    arktest.assertEQ(width(1.0), -1);
    arktest.assertEQ(integer(1), 1);
    arktest.assertEQ(integer(1.0), -1);
    arktest.assertEQ(integer(Code.One), -1);
    arktest.assertEQ(real(1.0), 1.0);
    arktest.assertEQ(real(1.0f), -1.0);
    arktest.assertEQ(real(1), -1.0);
}
