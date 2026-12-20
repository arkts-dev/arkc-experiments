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

module implicit_super_rest_containers

class Resizable {
    values: int[];
    constructor(...values: int[]) { this.values = values; }
}
class Fixed {
    values: FixedArray<int | undefined>;
    constructor(...values: FixedArray<int | undefined>) { this.values = values; }
}
class Value {
    values: ValueArray<int>;
    constructor(...values: ValueArray<int>) { this.values = values; }
}
class TupleParent {
    length: int;
    constructor(...values: [int]) { this.length = values.length; }
    constructor(...values: []) { this.length = values.length; }
}

class ResizableDerived extends Resizable {}
class FixedDerived extends Fixed {}
class ValueDerived extends Value {}
class TupleDerived extends TupleParent {}

function main(): void {
    const first = new ResizableDerived();
    const second = new ResizableDerived();
    arktest.assertEQ(first.values.length, 0);
    first.values.push(7);
    arktest.assertEQ(second.values.length, 0);
    arktest.assertEQ(new FixedDerived().values.length, 0);
    arktest.assertEQ(new ValueDerived().values.length, 0);
    arktest.assertEQ(new TupleDerived().length, 0);
}
