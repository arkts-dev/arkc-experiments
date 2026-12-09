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

class Tags {
    tag(value: string): int { return 1; }
    tag(value: Any): int { return 2; }
}

function testedBeforeCopy(x: string | undefined): int {
    const present = x !== undefined;
    const copy = x;
    x = undefined;
    return present ? new Tags().tag(copy) : 0;
}

function testedAfterCopy(x: string | undefined): int {
    const copy = x;
    const present = x !== undefined;
    x = undefined;
    return present ? new Tags().tag(copy) : 0;
}

function replacementBeforeCopy(x: string | undefined, replace: boolean): int {
    const present = x !== undefined;
    if (replace) { x = undefined; }
    const copy = x;
    return present ? new Tags().tag(copy) : 0;
}

function conditionalCopy(x: string | undefined, first: boolean): int {
    const present = x !== undefined;
    const copy = first ? x : x;
    x = undefined;
    return present ? new Tags().tag(copy) : 0;
}

function conditionalReplacement(x: string | undefined, first: boolean): int {
    const present = x !== undefined;
    const copy = first ? x : (x = undefined);
    return present ? new Tags().tag(copy) : 0;
}

function conditionalAlias(x: string | undefined, first: boolean): int {
    const alias = x;
    const present = x !== undefined;
    const copy = first ? x : alias;
    return present ? new Tags().tag(copy) : 0;
}

function assignedCopy(x: string | undefined, first: boolean): int {
    const present = x !== undefined;
    const alias = x;
    let copy: string | undefined;
    if (first) {
        copy = alias;
    } else {
        copy = x;
    }
    x = undefined;
    return present ? new Tags().tag(copy) : 0;
}

function copyFromStableSource(x: string | undefined, first: boolean): int {
    const present = x !== undefined;
    let copy: string | undefined;
    if (first) {
        copy = x;
    } else {
        copy = x;
    }
    return present ? new Tags().tag(copy) : 0;
}

function copyGeneric<T extends string | undefined>(x: T, replacement: T, first: boolean): int {
    const present = x !== undefined;
    let copy: T;
    if (first) {
        copy = x;
    } else {
        copy = x;
    }
    x = replacement;
    return present ? new Tags().tag(copy) : 0;
}

function assignedReplacement(x: string | undefined, first: boolean): int {
    const present = x !== undefined;
    let copy: string | undefined;
    if (first) {
        copy = x;
    } else {
        x = undefined;
        copy = x;
    }
    x = undefined;
    return present ? new Tags().tag(copy) : 0;
}

function chainedCopy(x: string | undefined): int {
    const present = x !== undefined;
    const copy = x;
    const again = copy;
    x = undefined;
    return present ? new Tags().tag(again) : 0;
}

function main() {
    arktest.assertEQ(testedBeforeCopy("a"), 1);
    arktest.assertEQ(testedBeforeCopy(undefined), 0);
    arktest.assertEQ(testedAfterCopy("a"), 1);
    arktest.assertEQ(testedAfterCopy(undefined), 0);
    arktest.assertEQ(replacementBeforeCopy("a", true), 2);
    arktest.assertEQ(conditionalCopy("a", true), 1);
    arktest.assertEQ(conditionalCopy("a", false), 1);
    arktest.assertEQ(conditionalCopy(undefined, false), 0);
    arktest.assertEQ(conditionalReplacement("a", false), 2);
    arktest.assertEQ(conditionalAlias("a", false), 1);
    arktest.assertEQ(assignedCopy("a", true), 1);
    arktest.assertEQ(assignedCopy("a", false), 1);
    arktest.assertEQ(copyFromStableSource("a", true), 1);
    arktest.assertEQ(copyFromStableSource(undefined, false), 0);
    arktest.assertEQ(copyGeneric<string | undefined>("a", undefined, true), 1);
    arktest.assertEQ(copyGeneric<string | undefined>(undefined, "a", false), 0);
    arktest.assertEQ(assignedReplacement("a", false), 2);
    arktest.assertEQ(chainedCopy("a"), 1);
}
