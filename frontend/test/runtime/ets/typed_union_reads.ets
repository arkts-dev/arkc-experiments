/**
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

module typed_union_reads

class Field {
    value: int = 5
}

let accesses = 0

class Accessor {
    get value(): int {
        ++accesses
        return 9
    }
}

function readValue(value: Field | Accessor): int {
    ++accesses
    // @SuppressWarnings("union-property")
    return value.value
}

function readIndex(values: FixedArray<int> | ValueArray<double>): int | double {
    // @SuppressWarnings("union-property")
    return values[0]
}

function main(): void {
    arktest.assertEQ(readValue(new Field()), 5)
    arktest.assertEQ(accesses, 1)
    arktest.assertEQ(readValue(new Accessor()), 9)
    arktest.assertEQ(accesses, 3)
    const ints: FixedArray<int> = [2]
    const doubles: ValueArray<double> = [3.5]
    arktest.assertTrue(readIndex(ints) === 2)
    arktest.assertTrue(readIndex(doubles) === 3.5)
}
