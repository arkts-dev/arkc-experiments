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

class Parent {}
final class Child extends Parent {}

function select(x: Child): int { return 1; }
function select(x: Any): int { return 2; }

function direct(x: Parent): int {
    if (x instanceof Child) { return select(x); }
    return 0;
}

function earlyReturn(x: Parent): int {
    if (!(x instanceof Child)) { return 0; }
    return select(x);
}

function saved(x: Parent): int {
    const matched = x instanceof Child;
    if (matched) { return select(x); }
    return 0;
}

function comparedToTrue(x: Parent): int {
    if ((x instanceof Child) === true) { return select(x); }
    return 0;
}

function conditional(x: Parent, flag: boolean): int {
    if (flag ? (x instanceof Child) : (x instanceof Child)) { return select(x); }
    return 0;
}

function disjunction(x: Parent, flag: boolean): int {
    if ((flag && (x instanceof Child)) || (!flag && (x instanceof Child))) { return select(x); }
    return 0;
}

function inLoop(x: Parent): int {
    do {
        if (x instanceof Child) { return select(x); }
    } while (false);
    return 0;
}

function joined(x: Parent, flag: boolean): int {
    let matched = false;
    if (flag) { matched = x instanceof Child; } else { matched = x instanceof Child; }
    if (matched) { return select(x); }
    return 0;
}

function caught(x: Parent): int {
    const error = new Error();
    const matched = x instanceof Child;
    try {
        if (matched) { throw error; }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function check(x: Parent, flag: boolean, expected: int) {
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
    check(new Child(), true, 1);
    check(new Child(), false, 1);
    check(new Parent(), true, 0);
    check(new Parent(), false, 0);
}
