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

type Maybe = string | int | null | undefined;
type Present<T> = NonNullable<T>;

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function direct<T extends Maybe>(x: Present<T>): int {
    if (x === "a") { return select(x); }
    return 0;
}

function earlyReturn<T extends Maybe>(x: Present<T>): int {
    if (!(x === "a")) { return 0; }
    return select(x);
}

function saved<T extends Maybe>(x: Present<T>): int {
    const matched = x === "a";
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue<T extends Maybe>(x: Present<T>): int {
    if ((x === "a") === true) { return select(x); }
    return 0;
}

function conditional<T extends Maybe>(x: Present<T>, flag: boolean): int {
    if (flag ? (x === "a") : (x === "a")) { return select(x); }
    return 0;
}

function disjunction<T extends Maybe>(x: Present<T>, flag: boolean): int {
    if ((flag && (x === "a")) || (!flag && (x === "a"))) { return select(x); }
    return 0;
}

function inLoop<T extends Maybe>(x: Present<T>): int {
    do {
        if (x === "a") { return select(x); }
    } while (false);
    return 0;
}

function joined<T extends Maybe>(x: Present<T>, flag: boolean): int {
    let matched = false;
    if (flag) { matched = x === "a"; } else { matched = x === "a"; }
    if (matched) { return select(x); }
    return 0;
}

function caught<T extends Maybe>(x: Present<T>): int {
    const error = new Error();
    const matched = x === "a";
    try {
        if (matched) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check<T extends Maybe>(x: Present<T>, flag: boolean, expected: int) {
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
    check<Maybe>("a", true, 1);
    check<Maybe>("a", false, 1);
    check<Maybe>("b", true, 0);
    check<Maybe>("b", false, 0);
    check<Maybe>(1, true, 0);
}
