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

enum Code { One = 1 }
type Value = Code | char | int | double | bigint | undefined;

function matched(x: Value): int | double | undefined {
    if (x == 1) { return x; }
    return undefined;
}

function main() {
    arktest.assertTrue(matched(1) instanceof int);
    arktest.assertTrue(matched(1.0) instanceof double);
    arktest.assertTrue(matched(c'\u0001') === undefined);
    arktest.assertTrue(matched(Code.One) === undefined);
    arktest.assertTrue(matched(1n) === undefined);
    arktest.assertTrue(matched(undefined) === undefined);
}
