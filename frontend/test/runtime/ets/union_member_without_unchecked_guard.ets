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

class UnionPlainFirst {
    field: int = 3;
    get count(): int { return 11; }
    mixed: int = 21;
}
class UnionPlainSecond {
    field: int = 4;
    get count(): int { return 12; }
    private stored: int = 22;
    get mixed(): int { return this.stored; }
    set mixed(value: int) { this.stored = value; }
}
function readPlainField(value: UnionPlainFirst | UnionPlainSecond): int {
    return value.field;
}
function readPlainGetter(value: UnionPlainFirst | UnionPlainSecond): int {
    return value.count;
}
function readArrayGetter(value: Array<string> | Array<int>): int {
    return value.length;
}
function readMixed(value: UnionPlainFirst | UnionPlainSecond): int {
    return value.mixed;
}
function readMixedReverse(value: UnionPlainSecond | UnionPlainFirst): int {
    return value.mixed;
}
function writeMixed(value: UnionPlainFirst | UnionPlainSecond, replacement: int): void {
    value.mixed = replacement;
}
function main(): void {
    let first = new UnionPlainFirst();
    let second = new UnionPlainSecond();
    arktest.assertEQ(readMixed(first), 21);
    arktest.assertEQ(readMixed(second), 22);
    arktest.assertEQ(readMixedReverse(first), 21);
    arktest.assertEQ(readMixedReverse(second), 22);
    writeMixed(first, 31);
    writeMixed(second, 32);
    arktest.assertEQ(readMixed(first), 31);
    arktest.assertEQ(readMixed(second), 32);
    arktest.assertEQ(readPlainField(new UnionPlainFirst()), 3);
    arktest.assertEQ(readPlainField(new UnionPlainSecond()), 4);
    arktest.assertEQ(readPlainGetter(new UnionPlainFirst()), 11);
    arktest.assertEQ(readPlainGetter(new UnionPlainSecond()), 12);
    arktest.assertEQ(readArrayGetter(new Array<string>("a", "b")), 2);
    arktest.assertEQ(readArrayGetter(new Array<int>(1, 2, 3)), 3);
}
