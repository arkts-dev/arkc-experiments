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

interface Entry<T extends Object> { read(value: T): int { return 1; } }
abstract class Parent implements Entry<int> {
    abstract read(value: int): int;
}
class Reader extends Parent {
    read(value: int): int { return value + 10; }
}
function throughInterface(value: Entry<int>): int { return value.read(21); }
function throughParent(value: Parent): int { return value.read(22); }
function main() {
    arktest.assertEQ(throughInterface(new Reader()), 31);
    arktest.assertEQ(throughParent(new Reader()), 32);
}
