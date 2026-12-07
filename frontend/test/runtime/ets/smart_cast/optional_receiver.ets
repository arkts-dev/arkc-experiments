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

function receiver(x: string | undefined): string {
    if (x?.length !== undefined) { return x; }
    return "absent";
}

class Entry {
    get value(): string | undefined { return undefined; }
}

function pick(x: Entry): int { return 1; }
function pick(x: Any): int { return 2; }

function missing(x: Entry | undefined): int {
    if (x?.value === undefined) { return pick(x); }
    return 0;
}

function differentFromNull(x: Entry | undefined): int {
    if (x?.value !== null) { return pick(x); }
    return 0;
}

function saved(x: string | null): string {
    const present = x?.length !== undefined;
    if (present) { return x; }
    return "absent";
}

function conditional(x: string | undefined, flag: boolean): string {
    if ((flag ? x : undefined) !== undefined) { return x; }
    return "absent";
}

function literalReceiver(x: string | undefined): string {
    if (x?.toString() === "yes") { return x; }
    return "absent";
}

function savedLiteralReceiver(x: string | undefined): string {
    const different = x?.toString() !== "";
    return different ? "other" : x;
}

function selectedLiteral(x: string | undefined, flag: boolean): "yes" | "other" {
    const matched = "yes" == (flag ? x : undefined);
    if (matched) { return x; }
    return "other";
}

function main() {
    arktest.assertEQ(literalReceiver("yes"), "yes");
    arktest.assertEQ(literalReceiver("no"), "absent");
    arktest.assertEQ(literalReceiver(undefined), "absent");
    arktest.assertEQ(savedLiteralReceiver(""), "");
    arktest.assertEQ(savedLiteralReceiver(undefined), "other");
    arktest.assertEQ(selectedLiteral("yes", true), "yes");
    arktest.assertEQ(selectedLiteral(undefined, false), "other");
    arktest.assertEQ(receiver(""), "");
    arktest.assertEQ(receiver("v"), "v");
    arktest.assertEQ(receiver(undefined), "absent");
    arktest.assertEQ(saved(""), "");
    arktest.assertEQ(saved(null), "absent");
    arktest.assertEQ(conditional("v", true), "v");
    arktest.assertEQ(conditional("v", false), "absent");
    arktest.assertEQ(conditional(undefined, true), "absent");
    // A missing receiver and an undefined getter result take the same branch.
    arktest.assertEQ(missing(new Entry()), 2);
    arktest.assertEQ(missing(undefined), 2);
    arktest.assertEQ(differentFromNull(new Entry()), 2);
    arktest.assertEQ(differentFromNull(undefined), 2);
}
