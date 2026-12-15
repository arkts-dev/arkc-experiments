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

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function direct(x: string | undefined, m: string): int {
    if (m === x) { return select(x); }
    return 0;
}

function earlyReturn(x: string | undefined, m: string): int {
    if (!(m === x)) { return 0; }
    return select(x);
}

function saved(x: string | undefined, m: string): int {
    const matched = m === x;
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue(x: string | undefined, m: string): int {
    if ((m === x) === true) { return select(x); }
    return 0;
}

function conditional(x: string | undefined, m: string, flag: boolean): int {
    if (flag ? (m === x) : (m === x)) { return select(x); }
    return 0;
}

function disjunction(x: string | undefined, m: string, flag: boolean): int {
    if ((flag && (m === x)) || (!flag && (m === x))) { return select(x); }
    return 0;
}

function inLoop(x: string | undefined, m: string): int {
    do {
        if (m === x) { return select(x); }
    } while (false);
    return 0;
}

function joined(x: string | undefined, m: string, flag: boolean): int {
    let matched = false;
    if (flag) { matched = m === x; } else { matched = m === x; }
    if (matched) { return select(x); }
    return 0;
}

function caught(x: string | undefined, m: string): int {
    const error = new Error();
    const matched = m === x;
    try {
        if (matched) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check(x: string | undefined, m: string, flag: boolean, expected: int) {
    arktest.assertEQ(select(x), 2);
    arktest.assertEQ(direct(x, m), expected);
    arktest.assertEQ(earlyReturn(x, m), expected);
    arktest.assertEQ(saved(x, m), expected);
    arktest.assertEQ(comparedToTrue(x, m), expected);
    arktest.assertEQ(conditional(x, m, flag), expected);
    arktest.assertEQ(disjunction(x, m, flag), expected);
    arktest.assertEQ(inLoop(x, m), expected);
    arktest.assertEQ(joined(x, m, flag), expected);
    arktest.assertEQ(caught(x, m), expected);
}

function main() {
    check("a", "a", true, 1);
    check("a", "a", false, 1);
    check("b", "a", true, 0);
    check("b", "a", false, 0);
    check(undefined, "a", true, 0);
}
