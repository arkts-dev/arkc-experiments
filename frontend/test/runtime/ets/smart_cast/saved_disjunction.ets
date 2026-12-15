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

final class First {}
final class Second {}

function text(x: string | undefined): string {
    const allowed = x === "yes" || x === "no";
    if (allowed) { return x; }
    throw new Error();
}

function objects(x: Object): First | Second {
    const allowed = x instanceof First || x instanceof Second;
    if (allowed) { return x; }
    throw new Error();
}

function mixed(x: string | double | undefined): string | undefined {
    const numeric = x !== undefined && !(typeof x === "string");
    if (!numeric) { return x; }
    return undefined;
}

function choose(x: string): int { return 1; }
function choose(x: Any): int { return 2; }

function unknown(x: string | undefined, anyValue: boolean): int {
    const allowed = x === "yes" || x === "no" || anyValue;
    return allowed ? choose(x) : 0;
}

function split(x: string | undefined, yes: boolean): string {
    const allowed = (yes && x === "yes") || (!yes && x === "no");
    if (allowed) { return x; }
    throw new Error();
}

final class Entry {
    readonly key: string | undefined;
    constructor(key: string | undefined) { this.key = key; }
}

function field(entry: Entry): string {
    const key = entry.key;
    const allowed = key === "yes" || key === "no";
    if (allowed) { return key; }
    throw new Error();
}

final class Yes { readonly key: string = "yes"; }
final class No { readonly key: string = "no"; }
final class Other { readonly key: string = "other"; }

function receiver(entry: Yes | No | Other): Yes | No {
    const allowed = entry instanceof Yes || entry instanceof No;
    if (allowed) { return entry; }
    throw new Error();
}

function replaced(x: string | undefined, replace: boolean): int {
    const allowed = x === "yes" || x === "no";
    if (replace) { x = undefined; }
    return allowed ? choose(x) : 0;
}

function fromChoice(value: string | undefined, marker: string): string {
    const allowed = (marker === "a" && marker === "b") || value === "yes" || value === "no";
    if (allowed) { return value; }
    throw new Error();
}

function main() {
    arktest.assertEQ(fromChoice("yes", "a"), "yes");
    arktest.assertEQ(field(new Entry("yes")), "yes");
    arktest.assertTrue(receiver(new No()) instanceof No);
    arktest.assertEQ(replaced("yes", true), 2);
    arktest.assertEQ(text("no"), "no");
    arktest.assertTrue(objects(new Second()) instanceof Second);
    arktest.assertEQ(mixed("value"), "value");
    arktest.assertEQ(mixed(undefined), undefined);
    arktest.assertEQ(mixed(3.0), undefined);
    arktest.assertEQ(unknown("other", true), 2);
    arktest.assertEQ(unknown(undefined, true), 2);
    arktest.assertEQ(split("yes", true), "yes");
    arktest.assertEQ(split("no", false), "no");
}
