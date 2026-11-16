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

class CheckedField<T extends Object> {
    value!: T;
}

let reads: int = 0;
function receiver(field: CheckedField<string>): CheckedField<string> {
    reads++;
    return field;
}

function main(): void {
    const field = new CheckedField<string>();
    let threw = false;
    try {
        const value = receiver(field).value;
        arktest.assertTrue(false);
    } catch (error) {
        threw = true;
        arktest.assertTrue(error instanceof NullPointerError);
    }
    arktest.assertTrue(threw);
    arktest.assertEQ(reads, 1);

    field.value = "initialized";
    arktest.assertEQ(receiver(field).value, "initialized");
    arktest.assertEQ(reads, 2);

    const numeric = new CheckedField<int>();
    numeric.value = 41;
    arktest.assertEQ(numeric.value + 1, 42);
    const logical = new CheckedField<boolean>();
    logical.value = true;
    arktest.assertTrue(logical.value);
}
