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

enum Token { Start = "go" }

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function check(x: Any, replacement: Any, expected: int) {
    const saved = x;
    const matched = x === "go" || "stop" == x;
    x = replacement;
    if (matched) {
        arktest.assertEQ(select(saved), 1);
        arktest.assertEQ(select(x), 2);
    }
    arktest.assertEQ(matched ? 1 : select(saved), expected);
}

function excluded(tag: string, value: Any): int {
    const alias = tag;
    const saved = alias === "go";
    if (tag === "go" || "stop" === tag) { return 0; }
    if (tag === "wait") { return 1; }
    // Both earlier tests are false. Only the comparison on value can succeed.
    if (saved || alias === "stop" || value === "go") {
        return select(value);
    }
    return 3;
}

function reassigned(tag: string, value: Any): int {
    if (tag === "go") { return 0; }
    tag = "go";
    if (tag === "go" || value === "stop") { return select(value); }
    return 3;
}

function merged(tag: string, value: Any, skip: boolean): int {
    if (skip && tag === "go") { return 0; }
    if (tag === "go" || value === "stop") { return select(value); }
    return 3;
}

function main() {
    check("go", 0, 1);
    check("stop", false, 1);
    check("wait", "go", 2);
    check(Token.Start, "go", 2);
    arktest.assertEQ(excluded("go", 0), 0);
    arktest.assertEQ(excluded("other", "go"), 1);
    arktest.assertEQ(excluded("other", false), 3);
    arktest.assertEQ(reassigned("other", 0), 2);
    arktest.assertEQ(merged("go", 0, false), 2);
}
