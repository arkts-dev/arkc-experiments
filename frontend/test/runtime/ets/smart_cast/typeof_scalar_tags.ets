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

function flag(x: Any): boolean {
    if (typeof x === "boolean") { return x; }
    return false;
}

function code(x: Any): char {
    const matched = "char" == typeof x;
    return matched ? x : c'-';
}

function large(x: Any): bigint {
    if ("bigint" === typeof x) { return x; }
    return 0n;
}

function absent(x: Any): undefined {
    if (typeof x == "undefined") { return x; }
    throw new Error();
}

function main() {
    arktest.assertTrue(flag(true));
    arktest.assertFalse(flag(1));
    arktest.assertEQ(code(c'a'), c'a');
    arktest.assertEQ(code(97), c'-');
    arktest.assertEQ(large(7n), 7n);
    arktest.assertEQ(large(7), 0n);
    arktest.assertTrue(absent(undefined) === undefined);
}
