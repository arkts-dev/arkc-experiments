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

class Item {
    constructor(fail: boolean = false) { if (fail) { throw new Error("expected"); } }
    read(): int { return 17; }
}
function copiedBeforeThrow(value: Item | undefined, candidate: Item, error: Error): int {
    try {
        value = candidate;
        throw error;
    } catch (caught) {
        return value.read();
    }
}
function alternativeStores(value: Item | undefined, first: Item, second: Item, error: Error, choose: boolean): int {
    try {
        if (choose) { value = first; } else { value = second; }
        throw error;
    } catch (caught) {
        return value.read();
    }
}
function earlierValueSurvives(value: Item | undefined, fail: boolean): int {
    if (value == undefined) { return 0; }
    try {
        value = new Item(fail);
    } catch (caught) {
        return value.read();
    }
    return value.read();
}
function assertedStore(value: string | undefined): undefined {
    try {
        (value = undefined)!;
    } catch (caught) {
        if (!(caught instanceof NullPointerError)) { throw caught; }
        return value;
    }
}
function crossedFinalizer(value: Item | undefined, candidate: Item, error: Error): int {
    try {
        try { throw error; } finally { value = candidate; }
    } catch (caught) {
        return value.read();
    }
}
function diagnosticSubtree(value: Item | undefined, candidate: Item, error: Error): int {
    try {
        if (false) { let unused: Item | undefined; }
        value = candidate;
        throw error;
    } catch (caught) {
        return value.read();
    }
}
function recurrentStores(value: Item | undefined, candidate: Item, error: Error, count: int): int {
    try {
        value = candidate;
        while (count > 0) {
            value = candidate;
            count--;
        }
        throw error;
    } catch (caught) {
        return value.read();
    }
}
function genericStore<T>(value: T, candidate: T, error: Error): T {
    try { value = candidate; throw error; } catch (caught) { return value; }
}
function unreachableCatch() {
    try {} catch (caught) { return "unreachable"; }
    return 17;
}
function scalarReturn(): int {
    try { return 0; } catch (caught) {
        if (caught instanceof ArithmeticError) {
        } else if (caught instanceof ClassCastError) {
            return 2;
        }
    }
}
function numberOnly(value: int): int { return value; }
function diagnosticConditions(): void {
    let value: string | null = null;
    if (value != null) { arktest.assertEQ(value.length, 0); }
    while (value != null) { arktest.assertEQ(value.length, 0); break; }
    for (; value != null;) { arktest.assertEQ(value.length, 0); break; }
    value != null && value.length > 0;
    const length = value != null ? value.length : 0;
    arktest.assertEQ(length, 0);
    let outer: string | undefined = "outer";
    if (outer != undefined) {
        if (value != null) { arktest.assertEQ(outer.length, 5); }
    }
}
function diagnosticBooleanAlias(): void {
    let value: string | null = null;
    const present = value != null;
    if (present) { arktest.assertEQ(value.length, 0); }
}
function diagnosticNullMarker(): void {
    let value: string | null = null;
    const marker: null = null;
    if (value != marker) { arktest.assertEQ(value.length, 0); }
}
function supplied(): int { return 17; }
function main() {
    const fallback = (): int => 0;
    const action = supplied ?? fallback;
    arktest.assertEQ(action(), 17);
    diagnosticConditions();
    diagnosticBooleanAlias();
    diagnosticNullMarker();
    arktest.assertEQ(numberOnly(unreachableCatch()), 17);
    arktest.assertEQ(scalarReturn(), 0);
    const item = new Item();
    const error = new Error("expected");
    arktest.assertEQ(copiedBeforeThrow(undefined, item, error), 17);
    arktest.assertEQ(recurrentStores(undefined, item, error, 0), 17);
    arktest.assertEQ(recurrentStores(undefined, item, error, 2), 17);
    arktest.assertEQ(genericStore(item, item, error).read(), 17);
    arktest.assertEQ(alternativeStores(undefined, item, item, error, true), 17);
    arktest.assertEQ(alternativeStores(undefined, item, item, error, false), 17);
    arktest.assertEQ(earlierValueSurvives(item, true), 17);
    arktest.assertEQ(earlierValueSurvives(item, false), 17);
    arktest.assertEQ(assertedStore("present"), undefined);
    arktest.assertEQ(crossedFinalizer(undefined, item, error), 17);
    arktest.assertEQ(diagnosticSubtree(undefined, item, error), 17);
}
