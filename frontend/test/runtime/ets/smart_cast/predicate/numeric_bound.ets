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

function select(x: Double): int { return 1; }
function select(x: Any): int { return 2; }

function direct<T extends long | float>(x: string | double | undefined, n: T): int {
    if (n === x) { return select(x); }
    return 0;
}

function earlyReturn<T extends long | float>(x: string | double | undefined, n: T): int {
    if (!(n === x)) { return 0; }
    return select(x);
}

function saved<T extends long | float>(x: string | double | undefined, n: T): int {
    const matched = n === x;
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue<T extends long | float>(x: string | double | undefined, n: T): int {
    if ((n === x) === true) { return select(x); }
    return 0;
}

function conditional<T extends long | float>(x: string | double | undefined, n: T, flag: boolean): int {
    if (flag ? (n === x) : (n === x)) { return select(x); }
    return 0;
}

function disjunction<T extends long | float>(x: string | double | undefined, n: T, flag: boolean): int {
    if ((flag && (n === x)) || (!flag && (n === x))) { return select(x); }
    return 0;
}

function inLoop<T extends long | float>(x: string | double | undefined, n: T): int {
    do {
        if (n === x) { return select(x); }
    } while (false);
    return 0;
}

function joined<T extends long | float>(x: string | double | undefined, n: T, flag: boolean): int {
    let matched = false;
    if (flag) { matched = n === x; } else { matched = n === x; }
    if (matched) { return select(x); }
    return 0;
}

function caught<T extends long | float>(x: string | double | undefined, n: T): int {
    const error = new Error();
    const matched = n === x;
    try {
        if (matched) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check<T extends long | float>(x: string | double | undefined, n: T, flag: boolean, expected: int) {
    arktest.assertEQ(select(x), 2);
    arktest.assertEQ(direct<T>(x, n), expected);
    arktest.assertEQ(earlyReturn<T>(x, n), expected);
    arktest.assertEQ(saved<T>(x, n), expected);
    arktest.assertEQ(comparedToTrue<T>(x, n), expected);
    arktest.assertEQ(conditional<T>(x, n, flag), expected);
    arktest.assertEQ(disjunction<T>(x, n, flag), expected);
    arktest.assertEQ(inLoop<T>(x, n), expected);
    arktest.assertEQ(joined<T>(x, n, flag), expected);
    arktest.assertEQ(caught<T>(x, n), expected);
}

function main() {
    check<long>(7.0, 7 as long, true, 1);
    check<long>(7.0, 7 as long, false, 1);
    check<long>(8.0, 7 as long, true, 0);
    check<long>(8.0, 7 as long, false, 0);
}
