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

class Item { read(): int { return 7; } }
function broken(value: Item | undefined): int {
    done: while (true) {
        try { break done; } finally { value = new Item(); }
    }
    return value.read();
}
function selective(value: Item | undefined, replace: boolean): int {
    done: while (true) {
        try { break done; } finally {
            if (replace) { value = undefined; return 0; }
            value = new Item();
        }
    }
    return value.read();
}
function separateCompletions(leave: boolean): string {
    let value: string | undefined = undefined;
    done: while (true) {
        try {
            if (leave) {
                value = "break";
                break done;
            }
            return "return";
        } finally {
            if (!leave) { value = undefined; }
        }
    }
    return value;
}
function nested(value: Item | undefined): int {
    done: while (true) {
        try {
            try { break done; } finally { value = undefined; }
        } finally { value = new Item(); }
    }
    return value.read();
}
function scopedFinalizer(): int {
    let result: Item | undefined = undefined;
    done: while (true) {
        let local: Item | undefined = new Item();
        try { break done; } finally { result = local; }
    }
    return result.read();
}
function checkedCase(value: string): string {
    try {
        arktest.assertTrue(true);
    } finally {
        switch (value) {
            case "a": break;
            default: throw new Error("not a");
        }
    }
    return value;
}
function firstLabel(): string { return "a"; }
function checkedDefault(value: string): string {
    try {
        arktest.assertTrue(true);
    } finally {
        switch (value) {
            case firstLabel(): throw new Error("a");
            default: break;
            case "b": throw new Error("b");
        }
    }
    return value;
}
function changedDuringCase(value: string): string {
    try {
        arktest.assertTrue(true);
    } finally {
        switch (value) {
            case ((value = "b") === "b" ? "a" : "b"): break;
            default: throw new Error("no match");
        }
    }
    return value;
}
type FinalizerChoice = string;
function retainsPendingValue(stop: boolean, value: FinalizerChoice): string {
    while (true) {
        try {
            if (stop) {
                value = "a";
                break;
            }
            value = "b";
            return "a";
        } finally {
            if (value === "c") {
                throw new Error("unexpected");
            }
        }
    }
    return value;
}
function afterEitherGuard(value: FinalizerChoice, first: boolean): string {
    try {
        arktest.assertTrue(true);
    } finally {
        if (first) {
            if (value !== "a") { throw new Error("a required"); }
        } else {
            if (value !== "b") { throw new Error("b required"); }
        }
    }
    return value;
}
function afterStore(value: FinalizerChoice): string {
    try {
        value = "a";
        arktest.assertTrue(true);
    } finally {
        value = "b";
        if (value === "c") { throw new Error("unexpected"); }
    }
    return value;
}
function stop(): never { throw new Error("unreachable test"); }
function replaced(): int {
    done: do {
        try { continue done; } finally { break done; }
    } while (stop());
    return 9;
}
function cancelInnerReturn(early: boolean, cancel: boolean): int {
    try {
        if (early) { return 7; }
    } finally {
        while (true) {
            try { return 9; }
            finally { if (cancel) { break; } }
        }
    }
    return 11;
}
function narrowedSwitchExit(value: string): string {
    done: while (true) {
        try {
            switch (value) {
                case "a": break done;
                case "b": break done;
                default: return "a";
            }
        } finally {
            if (value === "b") { return "a"; }
        }
    }
    return value;
}
type Choice = string;

function explicitDefault(value: Choice, a: string, b: string): int {
    switch (value) {
        case a: return 1;
        case b: return 2;
        default: return value.length;
    }
}

function main() {
    arktest.assertEQ(explicitDefault("a", "a", "b"), 1);
    arktest.assertEQ(explicitDefault("other" as Choice, "a", "b"), 5);
    arktest.assertEQ(narrowedSwitchExit("a"), "a");
    arktest.assertEQ(narrowedSwitchExit("b"), "a");
    arktest.assertEQ(narrowedSwitchExit("c"), "a");
    arktest.assertEQ(cancelInnerReturn(true, true), 7);
    arktest.assertEQ(cancelInnerReturn(false, true), 11);
    arktest.assertEQ(cancelInnerReturn(true, false), 9);
    arktest.assertEQ(cancelInnerReturn(false, false), 9);
    arktest.assertEQ(broken(undefined), 7);
    arktest.assertEQ(replaced(), 9);
    arktest.assertEQ(selective(undefined, true), 0);
    arktest.assertEQ(selective(undefined, false), 7);
    arktest.assertEQ(nested(undefined), 7);
    arktest.assertEQ(separateCompletions(true), "break");
    arktest.assertEQ(separateCompletions(false), "return");
    arktest.assertEQ(scopedFinalizer(), 7);
    arktest.assertEQ(checkedCase("a"), "a");
    arktest.assertEQ(checkedDefault("c"), "c");
    arktest.assertEQ(changedDuringCase("a"), "b");
    arktest.assertEQ(retainsPendingValue(true, "c"), "a");
    arktest.assertEQ(retainsPendingValue(false, "c"), "a");
    arktest.assertEQ(afterEitherGuard("a", true), "a");
    arktest.assertEQ(afterEitherGuard("b", false), "b");
    arktest.assertEQ(afterStore("c"), "b");
    let threw = false;
    try { checkedCase("b"); } catch (error) { threw = true; }
    arktest.assertTrue(threw);
}
