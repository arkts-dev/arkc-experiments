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

function direct<T extends string | null>(x: T): int {
    if (x !== null) { return select(x); }
    return 0;
}

function earlyReturn<T extends string | null>(x: T): int {
    if (!(x !== null)) { return 0; }
    return select(x);
}

function saved<T extends string | null>(x: T): int {
    const matched = x !== null;
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue<T extends string | null>(x: T): int {
    if ((x !== null) === true) { return select(x); }
    return 0;
}

function conditional<T extends string | null>(x: T, flag: boolean): int {
    if (flag ? (x !== null) : (x !== null)) { return select(x); }
    return 0;
}

function disjunction<T extends string | null>(x: T, flag: boolean): int {
    if ((flag && (x !== null)) || (!flag && (x !== null))) { return select(x); }
    return 0;
}

function inLoop<T extends string | null>(x: T): int {
    do {
        if (x !== null) { return select(x); }
    } while (false);
    return 0;
}

function joined<T extends string | null>(x: T, flag: boolean): int {
    let matched = false;
    if (flag) { matched = x !== null; } else { matched = x !== null; }
    if (matched) { return select(x); }
    return 0;
}

function caught<T extends string | null>(x: T): int {
    const error = new Error();
    try {
        if (x !== null) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check<T extends string | null>(x: T, flag: boolean, expected: int) {
    arktest.assertEQ(select(x), 2);
    arktest.assertEQ(direct<T>(x), expected);
    arktest.assertEQ(earlyReturn<T>(x), expected);
    arktest.assertEQ(saved<T>(x), expected);
    arktest.assertEQ(comparedToTrue<T>(x), expected);
    arktest.assertEQ(conditional<T>(x, flag), expected);
    arktest.assertEQ(disjunction<T>(x, flag), expected);
    arktest.assertEQ(inLoop<T>(x), expected);
    arktest.assertEQ(joined<T>(x, flag), expected);
    arktest.assertEQ(caught<T>(x), expected);
}

function main() {
    check<string | null>("v", true, 1);
    check<string | null>("v", false, 1);
    check<string | null>(null, true, 0);
    check<string | null>(null, false, 0);
}
