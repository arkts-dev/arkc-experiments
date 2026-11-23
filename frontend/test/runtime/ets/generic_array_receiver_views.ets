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

class ReceiverElement { value: int = 1; }
function readReference<T extends FixedArray<ReceiverElement>>(values: T): ReceiverElement { return values[0]; }
function writeReference<T extends FixedArray<ReceiverElement>>(values: T, value: ReceiverElement): void {
    values[0] = value;
}
function referenceLength<T extends FixedArray<ReceiverElement>>(values: T): int { return values.length; }
function readValue<T extends ValueArray<int>>(values: T): int { return values[0]; }
function writeValue<T extends ValueArray<int>>(values: T, value: int): void { values[0] = value; }
function valueLength<T extends ValueArray<int>>(values: T): int { return values.length; }
const first = new ReceiverElement();
const second = new ReceiverElement();
second.value = 9;
const references: FixedArray<ReceiverElement> = [first];
arktest.assertEQ(readReference(references), first);
writeReference(references, second);
arktest.assertEQ(readReference(references).value, 9);
arktest.assertEQ(referenceLength(references), 1);
const values: ValueArray<int> = [4, 5];
arktest.assertEQ(readValue(values), 4);
writeValue(values, 12);
arktest.assertEQ(readValue(values), 12);
arktest.assertEQ(valueLength(values), 2);
