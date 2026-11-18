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

class SetterOnlyCell {
    stored: int = 0;
}

set value(this: SetterOnlyCell, next: int) { this.stored = next; }

function main(): void {
    let receiver = new SetterOnlyCell();
    receiver.value = 7;
    arktest.assertEQ(receiver.stored, 7);
    receiver.value = 9;
    arktest.assertEQ(receiver.stored, 9);
    new SetterOnlyCell().value = 11;
}
