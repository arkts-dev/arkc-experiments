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

function fail(): never { throw new Error("absent"); }

function requirePresent(value: string | undefined): string {
    value !== undefined || fail();
    return value;
}

function onlyFalse(flag: boolean): boolean {
    return flag && fail();
}

function presentOrThrow(value: string | undefined): boolean {
    return value !== undefined || value!;
}

function main() {
    arktest.assertTrue(presentOrThrow("yes"));
    arktest.expectThrow(() => { presentOrThrow(undefined); }, error => error instanceof NullPointerError);
    arktest.assertEQ(requirePresent("yes"), "yes");
    try {
        requirePresent(undefined);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ(e.message, "absent");
    }
    arktest.assertFalse(onlyFalse(false));
    try {
        onlyFalse(true);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertEQ(e.message, "absent");
    }
}
