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

module object_literal_typed_field_accessors

interface Slot<T> {
    value: T;
    // @SuppressWarnings("optional-interface-property")
    label?: string;
    count: BigInt;
    readonly code: int;
}

interface WithMethod extends Slot<int> {
    read(): int;
}

function readValue<T>(slot: Slot<T>): T {
    return slot.value;
}

function main(): void {
    const first: Slot<int> = { value: 7, count: 10n, code: 11 };
    const second: Slot<string> = { value: "before", label: "set", count: 20n, code: 22 };

    arktest.assertEQ(first.label, undefined);
    first.value = 19;
    first.label = "updated";
    first.count = 9007199254740993n;
    arktest.assertEQ(readValue(first), 19);
    arktest.assertEQ(first.label, "updated");
    arktest.assertTrue(first.count > 9007199254740992n);
    arktest.assertEQ(first.code, 11);

    second.label = undefined;
    second.value = "after";
    arktest.assertEQ(readValue(second), "after");
    arktest.assertEQ(second.label, undefined);
    arktest.assertTrue(second.count == 20n);
    arktest.assertEQ(second.code, 22);

    const third: WithMethod = { value: 30, count: 40n, code: 23, read() { return this.value; } };
    third.value = 33;
    arktest.assertEQ(third.read(), 33);
}
