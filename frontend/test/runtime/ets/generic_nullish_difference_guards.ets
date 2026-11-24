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

// Nullish guards retain the binder on either path and remove only tested atoms.
let tookGuardBranch = false;
function strictNull<T>(value: T): T {
    tookGuardBranch = false;
    if (value === null) { tookGuardBranch = true; return value; }
    return value;
}
function strictUndefined<T>(value: T): T {
    tookGuardBranch = false;
    if (value === undefined) { tookGuardBranch = true; return value; }
    return value;
}
function loose<T>(value: T): T {
    tookGuardBranch = false;
    if (value != null) { tookGuardBranch = true; return value; }
    return value;
}
function textLength<T extends string | null | undefined>(value: T): int {
    if (value !== null && value !== undefined) { return value.length; }
    return -1;
}
function hasValue<T>(value: T): boolean {
    return value instanceof NonNullable<T>;
}
function boundedNonNull<X extends short>(value: X): X {
    // @SuppressWarnings("W0015")
    return value!;
}
function asserted<T>(value: T): T { return value!; }
function main(): void {
    arktest.assertEQ(boundedNonNull(3 as short), 3 as short);
    arktest.assertEQ(asserted("kept"), "kept");
    let caught = false;
    try { asserted<string | null>(null); }
    catch (error) { arktest.assertTrue(error instanceof NullPointerError); caught = true; }
    arktest.assertTrue(caught);
    arktest.assertFalse(hasValue<string | null>(null));
    arktest.assertFalse(hasValue<string | undefined>(undefined));
    arktest.assertTrue(hasValue("kept"));
    arktest.assertTrue(hasValue<Int>(3));
    arktest.assertEQ(strictNull<string | null>(null), null);
    arktest.assertTrue(tookGuardBranch);
    arktest.assertEQ(strictNull<string | undefined>(undefined), undefined);
    arktest.assertFalse(tookGuardBranch);
    arktest.assertEQ(strictUndefined<string | null>(null), null);
    arktest.assertFalse(tookGuardBranch);
    arktest.assertEQ(strictUndefined<string | undefined>(undefined), undefined);
    arktest.assertTrue(tookGuardBranch);
    arktest.assertEQ(loose<string | null>(null), null);
    arktest.assertFalse(tookGuardBranch);
    arktest.assertEQ(loose<string | undefined>(undefined), undefined);
    arktest.assertFalse(tookGuardBranch);
    arktest.assertEQ(loose<Int>(7), 7);
    arktest.assertTrue(tookGuardBranch);
    arktest.assertEQ(textLength<string | null | undefined>("fact"), 4);
    arktest.assertEQ(textLength<string | null | undefined>(null), -1);
    arktest.assertEQ(textLength<string | null | undefined>(undefined), -1);
}
