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

interface NumericBound<T extends Number> {
    value: T;
    apply(value: T): T;
    read(): T { return this.value; }
}
class NumericBoundImpl<T extends Number> implements NumericBound<T> {
    value: T;
    constructor(value: T) { this.value = value; }
    apply(value: T): T { this.value = value; return value; }
}
function useNumericBound(value: NumericBound<Number>): Number {
    arktest.assertEQ(value.apply(3.0), 3.0);
    return value.read();
}
arktest.assertEQ(useNumericBound(new NumericBoundImpl<Number>(1.0)), 3.0);

interface PrimitiveBound<T extends int> {
    get(): T;
    apply(value: T, increment: int): T;
}
class PrimitiveBoundImpl implements PrimitiveBound<int> {
    get(): int { return 7; }
    apply(value: int, increment: int): int { return value + increment; }
}
function usePrimitiveBound(value: PrimitiveBound<int>): int {
    arktest.assertEQ(value.get(), 7);
    return value.apply(4, 3);
}
let primitiveBound = new PrimitiveBoundImpl();
arktest.assertEQ(usePrimitiveBound(primitiveBound), 7);
arktest.assertEQ(primitiveBound.apply(5, 2), 7);
