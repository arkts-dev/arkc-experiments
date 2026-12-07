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

let evaluations: int = 0;
let caughtReturns: int = 0;
function original(): int {
    evaluations++;
    return 1;
}
function result() {
    try {
        return original();
    } catch (error) {
        caughtReturns++;
    } finally {
        return "done";
    }
}
function throwing() {
    try {
        return original();
    } catch (error) {
        caughtReturns++;
    } finally {
        throw new Error("done");
    }
}
function breakResult() {
    while (true) {
        try { return original(); }
        catch (error) { caughtReturns++; }
        finally { break; }
    }
    return "done";
}
function conditionalResult() {
    try { return original(); }
    catch (error) { caughtReturns++; }
    finally { if (true) { return "done"; } }
}
let outerFinalizers: int = 0;
function nestedResult() {
    try {
        try { return original(); }
        catch (error) { caughtReturns++; }
        finally { if (true) { return "done"; } }
    } finally { outerFinalizers++; }
}
function replaceOnGuard(replace: boolean) {
    try {
        try {
            if (replace) { return original(); }
            return "kept";
        } finally {
            outerFinalizers++;
        }
    } finally {
        if (replace) { return "cleanup"; }
    }
}
function returnInsteadOfBreak(leave: boolean): string {
    done: while (true) {
        try {
            if (leave) { break done; }
            return "original";
        } finally {
            if (leave) { return "cleanup"; }
        }
    }
}
function resumeOrReplace(replace: boolean): int {
    done: while (true) {
        try {
            if (replace) { return original(); }
            break done;
        } finally {
            if (replace) { return 2; }
        }
    }
    return 3;
}
function main() {
    const text: string = result();
    arktest.assertEQ(text, "done");
    arktest.assertEQ(evaluations, 1);
    const action: () => void = throwing;
    let caught = false;
    try { action(); } catch (error) { caught = true; }
    arktest.assertTrue(caught);
    arktest.assertEQ(evaluations, 2);
    arktest.assertEQ(breakResult(), "done");
    arktest.assertEQ(evaluations, 3);
    arktest.assertEQ(conditionalResult(), "done");
    arktest.assertEQ(nestedResult(), "done");
    arktest.assertEQ(evaluations, 5);
    arktest.assertEQ(outerFinalizers, 1);
    arktest.assertEQ(caughtReturns, 0);
    const cleanup: string = replaceOnGuard(true);
    const kept: string = replaceOnGuard(false);
    arktest.assertEQ(cleanup, "cleanup");
    arktest.assertEQ(kept, "kept");
    arktest.assertEQ(evaluations, 6);
    arktest.assertEQ(outerFinalizers, 3);
    arktest.assertEQ(returnInsteadOfBreak(true), "cleanup");
    arktest.assertEQ(returnInsteadOfBreak(false), "original");
    arktest.assertEQ(resumeOrReplace(true), 2);
    arktest.assertEQ(resumeOrReplace(false), 3);
    arktest.assertEQ(evaluations, 7);
}
