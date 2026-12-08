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

class Receiver {
    pick(value: int): int { return value + 1; }
}
function pick(this: Receiver, message: string): never { throw new Error(message); }
function fail(receiver: Receiver): never { receiver.pick("extension"); }

function value(this: Receiver, ...values: int[]): int { return values[0]; }

function main() {
    const receiver = new Receiver();
    arktest.assertEQ(receiver.pick(1), 2);
    const arrow = (value: int): int => receiver.pick(value);
    arktest.assertEQ(arrow(2), 3);
    const value = (receiver: Receiver, argument: int): int => argument + 1;
    arktest.assertEQ(value(receiver, 10), 11);
    arktest.assertEQ(receiver.value(10), 10);
    let caught = false;
    try { fail(receiver); } catch (error) { caught = true; }
    arktest.assertTrue(caught);
}
