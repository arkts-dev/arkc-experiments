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

function direct(x: string | int, m: string | boolean): int {
    if (x === m) { return select(x); }
    return 0;
}

function earlyReturn(x: string | int, m: string | boolean): int {
    if (!(x === m)) { return 0; }
    return select(x);
}

function saved(x: string | int, m: string | boolean): int {
    const matched = x === m;
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue(x: string | int, m: string | boolean): int {
    if ((x === m) === true) { return select(x); }
    return 0;
}

function conditional(x: string | int, m: string | boolean, flag: boolean): int {
    if (flag ? (x === m) : (x === m)) { return select(x); }
    return 0;
}

function disjunction(x: string | int, m: string | boolean, flag: boolean): int {
    if ((flag && (x === m)) || (!flag && (x === m))) { return select(x); }
    return 0;
}

function inLoop(x: string | int, m: string | boolean): int {
    do {
        if (x === m) { return select(x); }
    } while (false);
    return 0;
}

function joined(x: string | int, m: string | boolean, flag: boolean): int {
    let matched = false;
    if (flag) { matched = x === m; } else { matched = x === m; }
    if (matched) { return select(x); }
    return 0;
}

function caught(x: string | int, m: string | boolean): int {
    const error = new Error();
    const matched = x === m;
    try {
        if (matched) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check(x: string | int, m: string | boolean, flag: boolean, expected: int) {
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
    check("b", "b", true, 1);
    check("b", "b", false, 1);
    check("a", "b", true, 0);
    check("a", "b", false, 0);
    check(1, true, true, 0);
}
