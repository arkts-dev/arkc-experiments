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

function initialized(x: string | undefined): string {
    const y = x;
    if (y !== undefined) { return x; }
    return "absent";
}

function assigned(x: string | undefined): string {
    let y: string | undefined = undefined;
    y = x;
    if (y !== undefined) { return x; }
    return "absent";
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

// Only one of the reaching assignments tested x.
function differentAssignments(x: string | undefined, flag: boolean): int {
    let present = x !== undefined;
    if (flag) { present = true; }
    if (present) { return select(x); }
    return 0;
}

function savedBeforeReplacement(x: string | undefined): int {
    let present = false;
    present = x !== undefined;
    x = undefined;
    if (present) { return select(x); }
    return 0;
}

function previousIteration(values: Array<string | undefined>): int {
    let previous = false;
    for (const x of values) {
        if (previous) { return select(x); }
        previous = x !== undefined;
    }
    return 0;
}

function main() {
    arktest.assertEQ(initialized("v"), "v");
    arktest.assertEQ(assigned("v"), "v");
    arktest.assertEQ(assigned(undefined), "absent");
    arktest.assertEQ(differentAssignments(undefined, true), 2);
    arktest.assertEQ(differentAssignments(undefined, false), 0);
    arktest.assertEQ(differentAssignments("v", true), 2);
    arktest.assertEQ(savedBeforeReplacement("v"), 2);
    arktest.assertEQ(previousIteration(["v", undefined]), 2);
}
