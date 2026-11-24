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

interface OptionalSlot { value?: int; }
class WritableSlot implements OptionalSlot {
    private contents: int | undefined;
    set value(value: int | undefined) { this.contents = value; }
    get value(): int | undefined { return this.contents; }
}
class ThrowingSlot implements OptionalSlot {
    set value(value: int | undefined) { throw new Error("unwritable"); }
    get value(): int | undefined { return undefined; }
}
function write(target: OptionalSlot): int | undefined {
    target.value = 5;
    return target.value;
}
function main() {
    arktest.assertEQ(write(new WritableSlot()), 5);
    let caught = false;
    try { write(new ThrowingSlot()); } catch (error) { caught = true; }
    arktest.assertTrue(caught);
}
