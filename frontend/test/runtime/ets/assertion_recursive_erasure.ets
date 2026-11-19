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

class AssertionBound<out T extends Comparable<T>> {}
class AssertionReadonlyPayload { value: int = 7; }
type AssertionRecursiveValue = FixedArray<AssertionRecursiveValue> | ValueArray<int>;
type AssertionRecursiveReadonly = FixedArray<AssertionRecursiveReadonly> | Readonly<AssertionReadonlyPayload>;
function castBound(value: Object): AssertionBound<Int> { return value as AssertionBound<Int>; }
function castRecursiveValue(value: Object): AssertionRecursiveValue { return value as AssertionRecursiveValue; }
function castRecursiveReadonly(value: Object): AssertionRecursiveReadonly { return value as AssertionRecursiveReadonly; }
function main(): void {
    let bound = new AssertionBound<Int>();
    arktest.assertEQ(castBound(bound), bound);
    arktest.expectThrow(() => { castBound(new AssertionReadonlyPayload()); },
                       (error: Error) => error instanceof ClassCastError);
    let values: FixedArray<AssertionRecursiveValue> = [];
    arktest.assertEQ(castRecursiveValue(values), values);
    let payload = new AssertionReadonlyPayload();
    arktest.assertEQ(castRecursiveReadonly(payload), payload);
}
