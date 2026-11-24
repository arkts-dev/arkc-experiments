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

function text<T extends string | null>(value: T): int {
    if (value !== null) { let local = value; return local ? 1 : 2; }
    return 0;
}
function numericValue<T extends Int | null>(value: T): int {
    if (value !== null) { let local = value; return local ? 1 : 2; }
    return 0;
}
function booleanValue<T extends Boolean | undefined>(value: T): int {
    if (value !== undefined) { let local = value; return local ? 1 : 2; }
    return 0;
}
function loose<T extends string | null | undefined>(value: T): int {
    if (value != null) { let local = value; return local ? 1 : 2; }
    return 0;
}
function main(): void {
    arktest.assertEQ(text<string | null>(""), 2);
    arktest.assertEQ(text<string | null>("text"), 1);
    arktest.assertEQ(text<string | null>(null), 0);
    arktest.assertEQ(numericValue<Int | null>(0), 2);
    arktest.assertEQ(numericValue<Int | null>(3), 1);
    arktest.assertEQ(numericValue<Int | null>(null), 0);
    arktest.assertEQ(booleanValue<Boolean | undefined>(false), 2);
    arktest.assertEQ(booleanValue<Boolean | undefined>(true), 1);
    arktest.assertEQ(booleanValue<Boolean | undefined>(undefined), 0);
    arktest.assertEQ(loose<string | null | undefined>(""), 2);
    arktest.assertEQ(loose<string | null | undefined>("text"), 1);
    arktest.assertEQ(loose<string | null | undefined>(null), 0);
    arktest.assertEQ(loose<string | null | undefined>(undefined), 0);
}
