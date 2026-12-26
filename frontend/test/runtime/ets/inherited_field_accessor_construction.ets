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


interface AccessorContract<T> { value: T }
class AccessorOwn implements AccessorContract<int> {
    value: int = 11;
}
class AccessorStorage<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
class ProtectedStorage {
    protected value: int = 20;
    read(): int { return this.value; }
}
class ProtectedImplementation extends ProtectedStorage implements AccessorContract<int> {}
class AccessorFirst extends AccessorStorage<string> implements AccessorContract<string> {
    constructor(value: string) { super(value); }
}
class AccessorSecond extends AccessorStorage<int> implements AccessorContract<int> {
    constructor(value: int) { super(value); }
}
function replaceText(value: AccessorContract<string>, next: string): string {
    let previous = value.value;
    value.value = next;
    return previous;
}
function replaceNumber(value: AccessorContract<int>, next: int): int {
    let previous = value.value;
    value.value = next;
    return previous;
}
function main(): void {
    let first = new AccessorFirst("first");
    let second = new AccessorSecond(7);
    arktest.assertEQ(replaceText(first, "next"), "first");
    arktest.assertEQ(first.value, "next");
    arktest.assertEQ(replaceNumber(second, 9), 7);
    arktest.assertEQ(second.value, 9);
    let local = new AccessorOwn();
    arktest.assertEQ(replaceNumber(local, 13), 11);
    arktest.assertEQ(local.value, 13);
    local.value = 15;
    arktest.assertEQ(replaceNumber(local, 17), 15);
    let inherited = new ProtectedImplementation();
    let view: AccessorContract<int> = inherited;
    arktest.assertEQ(view.value, 20);
    arktest.assertEQ(replaceNumber(inherited, 21), 20);
    arktest.assertEQ(inherited.read(), 21);
    let root = new AccessorStorage<string>("root");
    arktest.assertEQ(root.value, "root");
}
