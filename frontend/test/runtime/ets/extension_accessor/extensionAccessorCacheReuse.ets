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

class AccessorCacheReceiver {
    numberValue: int = 0;
    textValue: string = "";
}

get value(this: AccessorCacheReceiver): int { return this.numberValue; }
set value(this: AccessorCacheReceiver, next: int) { this.numberValue = next; }
get label(this: AccessorCacheReceiver): string { return this.textValue; }
set label(this: AccessorCacheReceiver, next: string) { this.textValue = next; }

function main(): void {
    let receiver = new AccessorCacheReceiver();
    receiver.value = 1;
    receiver.label = "first";
    arktest.assertEQ(receiver.value, 1);
    arktest.assertEQ(receiver.label, "first");
    receiver.value = 2;
    receiver.label = "second";
    arktest.assertEQ(receiver.value, 2);
    arktest.assertEQ(receiver.label, "second");
}
