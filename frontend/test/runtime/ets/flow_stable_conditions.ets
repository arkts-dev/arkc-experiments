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

class Item { read(): int { return 9; } }

function booleanAlias(value: Item | undefined): int {
    const present = value != undefined;
    const absent = !present;
    if (!absent) { return value.read(); }
    return 0;
}
function copiedValue(value: Item | undefined): int {
    const other = value;
    if (other != undefined) { return value.read() + other.read(); }
    return 0;
}
function copiedValueReverse(value: Item | undefined): int {
    const other = value;
    if (value != undefined) { return value.read() + other.read(); }
    return 0;
}
function either(a: Item | undefined, b: Item | undefined): int {
    if (a != undefined || b != undefined) {
        if (a == undefined) { return b.read(); }
        return a.read();
    }
    return 0;
}
function aliasedEither(a: Item | undefined, b: Item | undefined): int {
    const some = a != undefined || b != undefined;
    if (some) {
        const aAbsent = a == undefined;
        if (aAbsent) { return b.read(); }
        return a.read();
    }
    return 0;
}
function neither(a: Item | null | undefined, b: Item | null | undefined): int {
    if (!(a == null && b == null)) {
        if (a == null) { return b.read(); }
        return a.read();
    }
    return 0;
}
function strictNull(value: Item | null | undefined): int {
    const notNull = value !== null;
    const notUndefined = value !== undefined;
    if (notNull && notUndefined) { return value.read(); }
    return 0;
}
function booleanPayload(value: boolean | undefined): int {
    const present = value != undefined;
    if (present && !value) { return 1; }
    return 0;
}
function preservedAcrossExit(a: Item | undefined, b: Item | undefined, stop: boolean): int {
    const some = a != undefined || b != undefined;
    if (!some) { return 0; }
    outer: while (true) {
        try {
            if (stop) { break outer; }
            break outer;
        } finally {
            if (a == undefined && b == undefined) { throw new Error("unreachable"); }
        }
    }
    if (a == undefined) { return b.read(); }
    return a.read();
}
function closure(value: Item | undefined): () => int {
    const present = value != undefined;
    return (): int => present ? value.read() : 0;
}
function closureAfterDeadArgumentWrite(): int {
    let value: Item | undefined = new Item();
    return ((unused: Item | undefined): int => value.read())(false ? (value = undefined) : undefined);
}
function closureAfterPriorWrite(): () => int {
    let value: Item | undefined = undefined;
    value = new Item();
    return (): int => value.read();
}
function collect<T>(value: T, callback: (item: T) => Array<T>): Array<T> {
    return callback(value);
}
function seed(): string { return "seed"; }
function guardedArray(flag: boolean, value: string | undefined): string {
    const present = value !== undefined;
    if (!present) { return "none"; }
    return collect(seed(), (item) => flag ? [value] : [item])[0];
}

function identity<T>(value: T): T { return value; }
function preserve<T>(value: T): T {
    const present = value != null;
    if (present) { return identity<T>(value); }
    return value;
}
function preserveShort<T extends short>(value: T): T {
    const present = value !== undefined;
    if (present) { return identity<T>(value); }
    return value;
}
function scopeExit(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    {
        const other = value;
        if (other == undefined) { return 0; }
    }
    return value.read();
}
class Base {}
class Child extends Base { read(): int { return 13; } }
function classAlias(value: Base | undefined): int {
    const other = value;
    if (other instanceof Child) { return value.read(); }
    return 0;
}
function stringAlias(value: string | undefined): "yes" | undefined {
    const other = value;
    if (other == "yes") { return value; }
    return undefined;
}
class WritableBase { field: int = 0; }
class WritableChild extends WritableBase {}
function readonlyView(value: WritableBase | undefined): int {
    if (value == undefined) { return 0; }
    const view: Readonly<WritableBase> = value;
    if (view instanceof WritableChild) { value.field = 5; }
    return value.field;
}
function arrowAlias(value: ((argument: int) => int) | undefined): int {
    const other = value;
    if (other != undefined) { return value(5); }
    return 0;
}
function savedGuardAfterBreak(input: Item | undefined): int {
    let value: Item | undefined = input;
    const present = value !== undefined;
    const copy = value;
    while (true) {
        if (present) {
            value = undefined;
            break;
        }
        return 0;
    }
    return copy.read();
}
function savedGuardAfterFinally(input: Item | undefined): int {
    let value: Item | undefined = input;
    const present = value !== undefined;
    const copy = value;
    while (true) {
        try {
            if (!present) { return 0; }
            break;
        } finally {
            value = undefined;
        }
    }
    return copy.read();
}
function main() {
    const item = new Item();
    arktest.assertEQ(booleanAlias(item), 9);
    arktest.assertEQ(booleanAlias(undefined), 0);
    arktest.assertEQ(copiedValue(item), 18);
    arktest.assertEQ(copiedValue(undefined), 0);
    arktest.assertEQ(copiedValueReverse(item), 18);
    arktest.assertEQ(copiedValueReverse(undefined), 0);
    arktest.assertEQ(either(undefined, item), 9);
    arktest.assertEQ(either(item, undefined), 9);
    arktest.assertEQ(either(undefined, undefined), 0);
    arktest.assertEQ(aliasedEither(undefined, item), 9);
    arktest.assertEQ(aliasedEither(item, undefined), 9);
    arktest.assertEQ(aliasedEither(undefined, undefined), 0);
    arktest.assertEQ(neither(null, item), 9);
    arktest.assertEQ(neither(item, undefined), 9);
    arktest.assertEQ(neither(null, undefined), 0);
    arktest.assertEQ(strictNull(item), 9);
    arktest.assertEQ(strictNull(null), 0);
    arktest.assertEQ(strictNull(undefined), 0);
    arktest.assertEQ(booleanPayload(false), 1);
    arktest.assertEQ(booleanPayload(true), 0);
    arktest.assertEQ(booleanPayload(undefined), 0);
    arktest.assertEQ(preservedAcrossExit(undefined, item, true), 9);
    arktest.assertEQ(preservedAcrossExit(item, undefined, false), 9);
    arktest.assertEQ(closure(item)(), 9);
    arktest.assertEQ(closure(undefined)(), 0);
    arktest.assertEQ(closureAfterDeadArgumentWrite(), 9);
    arktest.assertEQ(closureAfterPriorWrite()(), 9);
    arktest.assertEQ(guardedArray(true, "value"), "value");
    arktest.assertEQ(guardedArray(false, "value"), "seed");
    arktest.assertEQ(guardedArray(true, undefined), "none");
    arktest.assertEQ(preserve<Item>(item), item);
    arktest.assertEQ(preserve<Item | undefined>(undefined), undefined);
    arktest.assertEQ(preserve<Item | null>(null), null);
    arktest.assertEQ(preserve<boolean>(false), false);
    arktest.assertEQ(preserveShort<short>(1 as short), 1 as short);
    arktest.assertEQ(scopeExit(item), 9);
    arktest.assertEQ(scopeExit(undefined), 0);
    arktest.assertEQ(classAlias(new Child()), 13);
    arktest.assertEQ(classAlias(new Base()), 0);
    arktest.assertEQ(classAlias(undefined), 0);
    arktest.assertEQ(stringAlias("yes"), "yes");
    arktest.assertEQ(stringAlias("no"), undefined);
    arktest.assertEQ(stringAlias(undefined), undefined);
    arktest.assertEQ(readonlyView(new WritableChild()), 5);
    arktest.assertEQ(readonlyView(new WritableBase()), 0);
    arktest.assertEQ(readonlyView(undefined), 0);
    arktest.assertEQ(arrowAlias((value: int): int => value + 1), 6);
    arktest.assertEQ(arrowAlias(undefined), 0);
    arktest.assertEQ(savedGuardAfterBreak(item), 9);
    arktest.assertEQ(savedGuardAfterBreak(undefined), 0);
    arktest.assertEQ(savedGuardAfterFinally(item), 9);
    arktest.assertEQ(savedGuardAfterFinally(undefined), 0);
}
