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

interface ReadWrite<T> {
    get item(): T;
    set item(value: T);
}
interface IntReadWrite {
    get item(): int;
    set item(value: int);
}
class GenericParent<T> {
    private stored: T;
    constructor(value: T) { this.stored = value; }
    get item(): T { return this.stored; }
    set item(value: T) { this.stored = value; }
}
class IntChild extends GenericParent<int> implements IntReadWrite {
    constructor() { super(1); }
}
class IntParent {
    private stored: int = 2;
    get item(): int { return this.stored; }
    set item(value: int) { this.stored = value; }
}
class GenericChild extends IntParent implements ReadWrite<int> {}
class FieldParent { item: int = 3; }
class FieldChild extends FieldParent implements ReadWrite<int> {}
function ordinary(value: IntReadWrite): int {
    value.item = 11;
    return value.item;
}
function generic(value: ReadWrite<int>): int {
    value.item = 13;
    return value.item;
}
function main() {
    arktest.assertEQ(ordinary(new IntChild()), 11);
    arktest.assertEQ(generic(new GenericChild()), 13);
    arktest.assertEQ(generic(new FieldChild()), 13);
}
