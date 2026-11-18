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

class SetterBase {
    private stored: Object = new Object();
    get value(): Object { return this.stored; }
    set value(next: Object) { this.stored = next; }
    readBase(): Object { return this.stored; }
}
class SetterDerived extends SetterBase {
    private integer: int = 0;
    override get value(): int { return this.integer; }
    set value(next: int) { this.integer = next; }
}
function writeBase(receiver: SetterBase): void {
    receiver.value = "base";
}
function main(): void {
    let receiver = new SetterDerived();
    receiver.value = 7;
    arktest.assertEQ(receiver.value, 7);
    receiver.value = "text";
    arktest.assertEQ(receiver.value, 7);
    arktest.assertEQ(receiver.readBase() as string, "text");
    writeBase(receiver);
    arktest.assertEQ(receiver.value, 7);
    arktest.assertEQ(receiver.readBase() as string, "base");
    receiver.value += 2;
    arktest.assertEQ(receiver.value, 9);
}
