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

class Chain {
    self(): this { return true ? this : this.self(); }
    selected(): this { return true ? this : new Chain(); }
}
class ChildChain extends Chain { read(): int { return 7; } }
class Slot<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
function produce(flag: boolean): int | string { return flag ? 3 : "value"; }
function returned<T>(callback: () => T, value: T): T { return callback(); }
function assigned<T>(callback: (slot: Slot<T>) => void, value: T): T {
    const slot = new Slot<T>(value);
    callback(slot);
    return slot.value;
}
function invoked<T>(callback: (consume: (value: T) => void) => void, value: T): T {
    let result = value;
    callback((next: T): void => { result = next; });
    return result;
}
function check(flag: boolean) {
    const mixed = produce(flag);
    arktest.assertEQ(returned(() => true ? mixed : "ignored", mixed), mixed);
    arktest.assertEQ(assigned(slot => {
        slot.value = true ? mixed : "ignored";
    }, mixed), mixed);
    arktest.assertEQ(invoked(consume => {
        consume(true ? mixed : "ignored");
    }, mixed), mixed);
}
function main() {
    const child = new ChildChain();
    arktest.assertEQ(child.self(), child);
    arktest.assertEQ(child.selected(), child);
    arktest.assertEQ(child.self().read(), 7);
    check(true);
    check(false);
}
