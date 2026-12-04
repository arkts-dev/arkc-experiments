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

function select(x: "a"): int { return 1; }
function select(x: Any): int { return 2; }

function direct(x: "a" | "b"): int {
    if (x === "a") { return select(x); }
    return 0;
}

function earlyReturn(x: "a" | "b"): int {
    if (!(x === "a")) { return 0; }
    return select(x);
}

function saved(x: "a" | "b"): int {
    const matched = x === "a";
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue(x: "a" | "b"): int {
    if ((x === "a") === true) { return select(x); }
    return 0;
}

function conditional(x: "a" | "b", flag: boolean): int {
    if (flag ? (x === "a") : (x === "a")) { return select(x); }
    return 0;
}

function disjunction(x: "a" | "b", flag: boolean): int {
    if ((flag && (x === "a")) || (!flag && (x === "a"))) { return select(x); }
    return 0;
}

function inLoop(x: "a" | "b"): int {
    do {
        if (x === "a") { return select(x); }
    } while (false);
    return 0;
}

function joined(x: "a" | "b", flag: boolean): int {
    let matched = false;
    if (flag) { matched = x === "a"; } else { matched = x === "a"; }
    if (matched) { return select(x); }
    return 0;
}

function caught(x: "a" | "b"): int {
    const error = new Error();
    const matched = x === "a";
    try {
        if (matched) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check(x: "a" | "b", flag: boolean, expected: int) {
    arktest.assertEQ(select(x), 2);
    arktest.assertEQ(direct(x), expected);
    arktest.assertEQ(earlyReturn(x), expected);
    arktest.assertEQ(saved(x), expected);
    arktest.assertEQ(comparedToTrue(x), expected);
    arktest.assertEQ(conditional(x, flag), expected);
    arktest.assertEQ(disjunction(x, flag), expected);
    arktest.assertEQ(inLoop(x), expected);
    arktest.assertEQ(joined(x, flag), expected);
    arktest.assertEQ(caught(x), expected);
}

function main() {
    check("a", true, 1);
    check("a", false, 1);
    check("b", true, 0);
    check("b", false, 0);
}
