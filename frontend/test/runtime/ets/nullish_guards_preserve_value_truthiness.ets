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

function text<T extends string | null>(value: T): int {
    if (value !== null) { let local = value; return local ? 1 : 2; }
    return 0;
}
function numericValue<T extends Int | null>(value: T): int {
    if (value !== null) { let local = value; return local ? 1 : 2; }
    return 0;
}
function booleanValue<T extends Boolean | undefined>(value: T): int {
    if (value !== undefined) { let local = value; return local ? 1 : 2; }
    return 0;
}
function loose<T extends string | null | undefined>(value: T): int {
    if (value != null) { let local = value; return local ? 1 : 2; }
    return 0;
}

class TreeNode {}
class Parent extends TreeNode {}
class Component extends Parent {}

function parent(value: Parent | undefined): Component | undefined {
    if (value) {
        return value as Component;
    }
    return value;
}

function absent<T extends Parent | undefined>(value: T): boolean {
    if (value) {
        return false;
    }
    let missing: undefined = value;
    return missing === undefined;
}

function mixed(value: Parent | string | undefined): int {
    if (value) {
        return 1;
    }
    return value === undefined ? 2 : 3;
}

function readonlyRoot(value: Readonly<Object> | undefined): int {
    if (value) {
        return 2;
    }
    return value === undefined ? 0 : 1;
}

function main(): void {
    arktest.assertEQ(text<string | null>(""), 2);
    arktest.assertEQ(text<string | null>("text"), 1);
    arktest.assertEQ(text<string | null>(null), 0);
    arktest.assertEQ(numericValue<Int | null>(0), 2);
    arktest.assertEQ(numericValue<Int | null>(3), 1);
    arktest.assertEQ(numericValue<Int | null>(null), 0);
    arktest.assertEQ(booleanValue<Boolean | undefined>(false), 2);
    arktest.assertEQ(booleanValue<Boolean | undefined>(true), 1);
    arktest.assertEQ(booleanValue<Boolean | undefined>(undefined), 0);
    arktest.assertEQ(loose<string | null | undefined>(""), 2);
    arktest.assertEQ(loose<string | null | undefined>("text"), 1);
    arktest.assertEQ(loose<string | null | undefined>(null), 0);
    arktest.assertEQ(loose<string | null | undefined>(undefined), 0);
    arktest.assertEQ(parent(undefined), undefined);
    arktest.assertTrue(parent(new Component()) instanceof Component);
    arktest.assertTrue(absent<Parent | undefined>(undefined));
    arktest.assertFalse(absent<Parent | undefined>(new Component()));
    arktest.assertEQ(mixed(new Component()), 1);
    arktest.assertEQ(mixed(undefined), 2);
    arktest.assertEQ(mixed(""), 3);
    arktest.assertEQ(readonlyRoot(undefined), 0);
    arktest.assertEQ(readonlyRoot(false), 1);
    arktest.assertEQ(readonlyRoot(0), 1);
    arktest.assertEQ(readonlyRoot(""), 1);
    arktest.assertEQ(readonlyRoot(true), 2);
    arktest.assertEQ(readonlyRoot(new Component()), 2);
}
