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

class Parent {}
class Child extends Parent {}
class Leaf extends Child {}
class Other extends Parent {}
class Ordinary {}
function select(value: Child): int { return 3; }
function select(value: Parent): int { return 2; }
function select(value: Object): int { return 1; }
function source(): Leaf { return new Leaf(); }
function objectSource(): Ordinary { return new Ordinary(); }
function checkArray(values: int[]): void {
    const conjunction: boolean = values && true;
    const disjunction: int[] = values || false;
    arktest.assertTrue(conjunction);
    arktest.assertTrue(disjunction === values);
}

function main() {
    checkArray([]);
    checkArray([0]);
    arktest.assertEQ(select(source() ?? new Other()), 3);
    arktest.assertEQ(select(source() ?? new Parent()), 3);
    arktest.assertEQ(select(source() ?? new Child()), 3);
    const conjunction: boolean = objectSource() && true;
    const disjunction: Ordinary = objectSource() || false;
    arktest.assertTrue(conjunction);
    arktest.assertTrue(disjunction instanceof Ordinary);
}
