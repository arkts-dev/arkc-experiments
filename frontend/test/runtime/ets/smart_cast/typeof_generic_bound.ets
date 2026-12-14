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

type MaybeText = string | null | undefined;
type Present<T> = NonNullable<T>;

function concrete(x: Present<MaybeText>): string { return typeof x; }

function generic<T extends MaybeText>(x: Present<T>): string { return typeof x; }

function guarded<T extends MaybeText>(x: T): string | undefined {
    if (x == null) { return undefined; }
    return typeof x;
}

function fromTag<T extends MaybeText>(x: T, tag: string): NonNullable<T> {
    if (typeof x === "string" && tag === "string") { return x; }
    throw new Error();
}

function saved<T extends MaybeText>(x: T, tag: string): NonNullable<T> {
    const matches = "string" === typeof x && tag === "string";
    if (matches) { return x; }
    throw new Error();
}

function sameTag(x: MaybeText, text: string): string {
    const matches = typeof x === typeof text;
    return matches && x !== undefined && x !== null ? x : "absent";
}

function choose(tag: string): int { return 1; }
function choose(tag: Any): int { return 2; }

function inferredTag(x: string, tag: string): int {
    const matches = typeof x === tag;
    return matches ? choose(tag) : 0;
}

function distinctTags(x: string, a: string, b: string): boolean {
    const first = typeof x === a;
    return first && typeof x !== b;
}

function main() {
    arktest.assertEQ(saved<MaybeText>("text", "string"), "text");
    arktest.assertEQ(sameTag("yes", ""), "yes");
    arktest.assertEQ(sameTag(undefined, ""), "absent");
    arktest.assertEQ(inferredTag("text", "string"), 1);
    arktest.assertEQ(inferredTag("text", "number"), 0);
    arktest.assertTrue(distinctTags("", "string", "number"));
    arktest.assertFalse(distinctTags("", "string", "string"));
    arktest.assertEQ(concrete("v"), "string");
    arktest.assertEQ(generic<MaybeText>("v"), "string");
    arktest.assertEQ(guarded<MaybeText>("v"), "string");
    arktest.assertTrue(guarded<MaybeText>(null) === undefined);
    arktest.assertEQ(fromTag<MaybeText>("v", "string"), "v");
}
