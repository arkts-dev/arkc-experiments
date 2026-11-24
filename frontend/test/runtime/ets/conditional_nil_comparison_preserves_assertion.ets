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

function checked<T extends Object | null>(value: T): int {
    let local = value;
    return local! !== null ? 1 : 2;
}
function main(): void {
    let caught = false;
    try { checked<Object | null>(null); }
    catch (error) { arktest.assertTrue(error instanceof NullPointerError); caught = true; }
    arktest.assertTrue(caught);
    arktest.assertEQ(checked<Object | null>(new Object()), 1);
}
