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

type Choice = "a" | "b";

function value(x: Choice): int {
    switch (x) {
        case "a": return 1;
        case "b": return 2;
    }
}

function identity<T extends Choice>(x: T): T {
    switch (x) {
        case "a": return x;
        case "b": return x;
    }
}

function initialized(x: Choice): Object {
    let result: Object;
    switch (x) {
        case "a": result = new Object(); break;
        case "b": result = new Object(); break;
    }
    return result;
}

function withDefault(x: Choice): int {
    switch (x) {
        case "a": return 1;
        case "b": return 2;
        default: return 3;
    }
}

function open(x: string): int {
    switch (x) { case "a": return 1; }
    return 3;
}

function extraCase(x: Choice): int {
    switch (x) {
        case "a": return 1;
        case "b": return 2;
        case "other": return 4;
    }
}

function middleDefault(x: "a" | "b" | "c"): string {
    switch (x) {
        case "b": return x;
        default:
            const other: "c" = x;
            return other;
        case "a": return x;
    }
}

function fallthrough(x: Choice): Choice {
    switch (x) {
        case "a":
        case "b": return x;
    }
}

enum Side { LEFT = 1, RIGHT = 1 }

function byMember(x: Side): int {
    switch (x) { case Side.LEFT: return 1; case Side.RIGHT: return 2; }
}

function byBoolean(value: boolean): int {
    switch (value) { case false: return 0; case true: return 1; }
}

function visit(x: Choice): int {
    // @SuppressWarnings("W192773")
    switch (x) { case "a": return 1; }
    return 2;
}

function makeReader(): (x: Choice) => int {
    return (x: Choice): int => {
        switch (x) { case "a": return 1; case "b": return 2; }
    };
}

function lastCaseFallsThrough(x: Choice): int {
    switch (x) { case "a": return 1; case "b": break; }
    return 2;
}

function main() {
    arktest.assertEQ(visit("b"), 2);
    arktest.assertEQ(byBoolean(false), 0);
    arktest.assertEQ(byBoolean(true), 1);
    arktest.assertEQ(byMember(Side.LEFT), 1);
    arktest.assertEQ(byMember(Side.RIGHT), 1);
    arktest.assertEQ(middleDefault("a"), "a");
    arktest.assertEQ(middleDefault("b"), "b");
    arktest.assertEQ(middleDefault("c"), "c");
    arktest.assertEQ(fallthrough("a"), "a");
    arktest.assertEQ(fallthrough("b"), "b");
    arktest.assertEQ(value("a"), 1);
    arktest.assertEQ(value("b"), 2);
    arktest.assertEQ(identity<Choice>("a"), "a");
    arktest.assertEQ(identity<Choice>("b"), "b");
    const external: Any = "other";
    // @SuppressWarnings("W369037")
    const invalid = external as Choice;
    let failures = 0;
    try { identity<Choice>(invalid); } catch (e) { if (e instanceof NeverError) { failures++; } }
    try { initialized(invalid); } catch (e) { if (e instanceof NeverError) { failures++; } }
    try { makeReader()(invalid); } catch (e) { if (e instanceof NeverError) { failures++; } }
    arktest.assertEQ(failures, 3);
    arktest.assertEQ(lastCaseFallsThrough("b"), 2);
    arktest.assertTrue(initialized("b") instanceof Object);
    arktest.assertEQ(withDefault(invalid), 3);
    arktest.assertEQ(extraCase(invalid), 4);
    arktest.assertEQ(open("other"), 3);
}
