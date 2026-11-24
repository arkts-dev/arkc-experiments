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

function switchMiss(tag: string): int {
    let x: string | null = "before";
    switch (tag) { case ((x = null) ?? "hit"): return 2; }
    arktest.assertEQ(x, null);
    return 1;
}
function middleDefault(tag: string): int {
    let x: string | null = "before";
    switch (tag) {
        default: return x === null ? 1 : 0;
        case ((x = null) ?? "hit"): return 2;
    }
}
function fallthrough(tag: string): int {
    let x: string | null = "before";
    switch (tag) {
        case "first": x = null;
        case (x = "second"): return x === null ? 0 : x.length;
    }
    return -1;
}
function tryNormal(): int {
    let x: string | null = null;
    try { x = "try"; } catch (e) { x = "catch"; } finally {}
    return x.length;
}
function catchNormal(): int {
    let x: string | null = null;
    try { throw new Error("e"); } catch (e) { x = "caught"; } finally {}
    return x.length;
}
function finallyStore(): int {
    let x: string | null = null;
    try { x = "try"; } finally { x = "after"; }
    return x.length;
}
function nestedBreak(flag: boolean): int {
    let x: string | null = "before";
    try {
        while (flag) { break; }
        return x.length;
    } finally { x = null; }
}
function finalizerRunsOnReturn(flag: boolean): int {
    let x: string | null = "before";
    try { throw new Error("e"); }
    catch (e) { if (flag) { x = null; return 0; } x = "safe"; }
    finally { arktest.assertEQ(x === null, flag); }
    return 1;
}
function throwingArm(flag: boolean, error: Error): int {
    let x: string | null = null;
    if (flag) { try { throw error; } finally {} } else { x = "set"; }
    return x.length;
}
function finalizerGuard(x: string | null, error: Error): int {
    try {} finally { if (x === null) throw error; }
    return x.length;
}
function fail(error: Error): never { throw error; }
function replacedBreak(tag: int, error: Error): int {
    let text: string | null = null;
    switch (tag) {
        case 0: try { break; } finally { throw error; }
        default: text = "safe";
    }
    return text.length;
}
function switchNonreturningTest(tag: int, error: Error): int {
    switch (tag) {
        case 1:
        case fail(error): return 1;
    }
}
function generatedLoopJump(items: Iterable<string>): int {
    let count = 0;
    for (let item of items) {
        try { if (item === "stop") break; count = count + 1; }
        finally { count = count + 1; }
    }
    return count;
}
class Holder { key: int; constructor(key: int) { this.key = key; } }
function searchInitializesOnMiss(tag: int): int {
    let x: Holder;
    switch (tag) { case ((x = new Holder(2)).key + 0): return 0; }
    return x.key;
}
function initializedFallthroughPastNever(tag: int, error: Error): int {
    let x: Holder;
    switch (tag) {
        case 1: x = new Holder(2);
        case fail(error): return x.key;
    }
}
function skippedCoalesceRead(text: string): string {
    let x: Holder;
    // @SuppressWarnings("W971874")
    return text ?? x.key.toString();
}
class ReadonlySwitch {
    readonly h: Holder;
    constructor(tag: int, flag: boolean) {
        switch (tag) {
            case 1: this.h = new Holder(1); if (flag) break;
            case ((this.h = new Holder(2)).key + 0): break;
            default: break;
        }
    }
}
function fixedIteration(items: FixedArray<Int>): int {
    let total = 0;
    for (let item of items) {
        try {
            if (item == 1) { continue; }
            if (item == 3) { break; }
            total += item;
        } finally {
            total += 10;
        }
    }
    return total;
}

function iterableIteration(items: Iterable<Int>): int {
    let total = 0;
    nextItem: for (let item of items) {
        try {
            if (item == 1) { continue nextItem; }
            if (item == 3) { break nextItem; }
            total += item;
        } finally {
            total += 10;
        }
    }
    return total;
}

function main(): void {
    arktest.assertEQ(fixedIteration([1, 2, 3, 4]), 32);
    arktest.assertEQ(iterableIteration(new Array<Int>(1, 2, 3, 4)), 32);
    arktest.assertEQ(searchInitializesOnMiss(0), 2);
    arktest.assertEQ(skippedCoalesceRead("ok"), "ok");
    arktest.assertEQ(new ReadonlySwitch(1, true).h.key, 1);
    arktest.assertEQ(new ReadonlySwitch(1, false).h.key, 1);
    arktest.assertEQ(new ReadonlySwitch(2, true).h.key, 2);
    arktest.assertEQ(new ReadonlySwitch(3, false).h.key, 2);
    const error = new Error("expected");
    arktest.assertEQ(replacedBreak(1, error), 4);
    try { replacedBreak(0, error); arktest.assertTrue(false); }
    catch (e) { arktest.assertTrue(e === error); }
    arktest.assertEQ(initializedFallthroughPastNever(1, error), 2);
    arktest.assertEQ(throwingArm(false, error), 3);
    try { throwingArm(true, error); arktest.assertTrue(false); }
    catch (e) { arktest.assertTrue(e === error); }
    arktest.assertEQ(finalizerGuard("ok", error), 2);
    try { finalizerGuard(null, error); arktest.assertTrue(false); }
    catch (e) { arktest.assertTrue(e === error); }
    arktest.assertEQ(switchNonreturningTest(1, error), 1);
    try { switchNonreturningTest(0, error); arktest.assertTrue(false); }
    catch (e) { arktest.assertTrue(e === error); }
    arktest.assertEQ(generatedLoopJump(["a", "stop"]), 3);
    arktest.assertEQ(switchMiss("miss"), 1);
    arktest.assertEQ(switchMiss("hit"), 2);
    arktest.assertEQ(middleDefault("miss"), 1);
    arktest.assertEQ(middleDefault("hit"), 2);
    arktest.assertEQ(fallthrough("first"), 0);
    arktest.assertEQ(fallthrough("second"), 6);
    arktest.assertEQ(tryNormal(), 3);
    arktest.assertEQ(catchNormal(), 6);
    arktest.assertEQ(finallyStore(), 5);
    arktest.assertEQ(nestedBreak(true), 6);
    arktest.assertEQ(nestedBreak(false), 6);
    arktest.assertEQ(finalizerRunsOnReturn(true), 0);
    arktest.assertEQ(finalizerRunsOnReturn(false), 1);
}
