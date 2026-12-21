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

class Fields {
    text!: string;
    numeric!: int;
    logical!: boolean;
    payload!: Object;
}

class GenericField<T extends Object> {
    value!: T;
}

function expectUninitialized(read: () => void): void {
    let threw = false;
    try { read(); } catch (error) {
        threw = true;
        arktest.assertTrue(error instanceof NullPointerError);
    }
    arktest.assertTrue(threw);
}

function one(): int { return 1; }

function discard(field: GenericField<int>): void {
    field.value;
}

function read(field: GenericField<int>): int { return field.value; }

function write(field: GenericField<int>, value: int): void {
    field.value = value;
}

function main(): void {
    const numberField = new GenericField<int>();
    expectUninitialized(() => { discard(numberField); });
    expectUninitialized(() => { read(numberField); });
    write(numberField, 0);
    discard(numberField);
    arktest.assertEQ(read(numberField), 0);
    const wrong = new GenericField<string>();
    wrong.value = "bad";
    const unchecked = wrong as Object as GenericField<int>;
    arktest.expectThrow(() => { discard(unchecked); }, (e) => e instanceof ClassCastError);

    const fields = new Fields();
    expectUninitialized(() => { const value = fields.text; });
    expectUninitialized(() => { const value = fields.numeric; });
    expectUninitialized(() => { const value = fields.logical; });

    fields.text = "";
    arktest.assertEQ(fields.text, "");
    fields.numeric = 0;
    arktest.assertEQ(fields.numeric, 0);
    fields.logical = false;
    arktest.assertFalse(fields.logical);

    arktest.assertEQ((fields.payload = 41) + 1, 42);
    arktest.assertEQ((fields.payload = "abc").length, 3);

    arktest.assertFalse(fields.payload = false);
    let local: Object = new Object();
    arktest.assertEQ((local = 41) + 1, 42);
    let widened: long = 0;
    arktest.assertEQ((widened = one()) + (4294967296 as long), 4294967297 as long);

    const generic = new GenericField<string>();
    expectUninitialized(() => { const value = generic.value; });
    generic.value = "";
    arktest.assertEQ(generic.value, "");
    generic.value = "initialized";
    arktest.assertEQ(generic.value, "initialized");
}
