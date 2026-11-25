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

interface View { readonly value: int; }
class Base implements View {
    readLater: () => int = () => this.value;
    readonly value: int;
    static readonly shared: int;
    mutable: int = 0;
    constructor(value: int) { (this as Base).value = value; }
    static { Base.shared = 2; }
}
class Derived extends Base {
    readonly own: int;
    static readonly ownShared: int;
    constructor(value: int) {
        super(value);
        this.own = value + 1;
        this.mutable = 7;
    }
    static { Derived.ownShared = Base.shared + 1; }
}
function read(value: View): int { return value.value; }
interface MutableView { value: int; }
class MutableLeft implements MutableView { value: int = 0; }
class MutableRight implements MutableView { value: int = 1; }
function overwrite(value: MutableLeft | MutableRight): void { value.value = 9; }
function main() {
    const value = new Derived(10);
    arktest.assertEQ(read(value), 10);
    arktest.assertEQ(value.readLater(), 10);
    arktest.assertEQ(value.own, 11);
    arktest.assertEQ(value.mutable, 7);
    arktest.assertEQ(Base.shared, 2);
    arktest.assertEQ(Derived.ownShared, 3);
    const left = new MutableLeft();
    const right = new MutableRight();
    overwrite(left);
    overwrite(right);
    arktest.assertEQ(left.value, 9);
    arktest.assertEQ(right.value, 9);
}
