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

function match(left: "a" | "b", right: "b" | "c"): "b" | undefined {
    if (left === right) {
        const common: "b" = right;
        arktest.assertEQ(left, common);
        return left;
    }
    return undefined;
}

function byElimination<T extends "a" | "b">(value: T | null, marker: "a" | "b"): "b" | undefined {
    if (value !== marker || marker === "a") { return undefined; }
    return value;
}

function main() {
    arktest.assertEQ(match("b", "b"), "b");
    arktest.assertTrue(match("a", "c") === undefined);
    arktest.assertEQ(byElimination<"a" | "b">("b", "b"), "b");
    arktest.assertTrue(byElimination<"a" | "b">(null, "a") === undefined);
}
