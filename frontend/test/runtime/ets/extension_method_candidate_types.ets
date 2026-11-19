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


class ConstRelationReceiver {
    pick(value: int): int { return value + 1; }
}
function pick(this: ConstRelationReceiver, value: string): string { return value + "!"; }
function probe(receiver: ConstRelationReceiver): void {
    receiver.pick(1);
    receiver.pick("yes");
    const arrow = (value: int): int => receiver.pick(value);
    arrow(2);
}
function main(): void {
    const receiver = new ConstRelationReceiver();
    arktest.assertEQ(receiver.pick(1), 2);
    arktest.assertEQ(receiver.pick("yes"), "yes!");
    const arrow = (value: int): int => receiver.pick(value);
    arktest.assertEQ(arrow(2), 3);
    probe(receiver);
}
