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

function inspect<T extends string | null>(value: T): int {
    let local = value;
    if (local) { return 1; }
    if (local === null) { return -1; }
    return local.length;
}
function doubleNot<T extends string | null>(value: T): int {
    if (!!value) { return value.length; }
    if (value === null) { return -1; }
    return value.length;
}
function main(): void {
    arktest.assertEQ(inspect<string | null>(""), 0);
    arktest.assertEQ(inspect<string | null>("text"), 1);
    arktest.assertEQ(inspect<string | null>(null), -1);
    arktest.assertEQ(doubleNot<string | null>(""), 0);
    arktest.assertEQ(doubleNot<string | null>("text"), 4);
    arktest.assertEQ(doubleNot<string | null>(null), -1);
}
