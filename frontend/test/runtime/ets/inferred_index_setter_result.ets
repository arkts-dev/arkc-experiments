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

class Slot {
    value: int = 0;
    $_get(index: int): int { return this.value; }
    $_set(index: int, value: int) { this.value = value; }
}

class ThrowingSlot {
    $_get(index: int): string { throw new Error("index"); }
    $_set(index: int, value: string) { throw new Error("index"); }
}

class GenericSlot<T> {
    $_get(index: int): T { throw new Error("index"); }
    $_set(index: int, value: T) { throw new Error("index"); }
}

class CallbackSlot {
    result: int = 0;
    $_set(index: int, callback: (value: int) => int): void {
        this.result = callback(index);
    }
}

function main(): void {
    const slot = new Slot();
    slot[0] = 7;
    arktest.assertEQ(slot[0], 7);
    const throwing = new ThrowingSlot();
    const generic = new GenericSlot<string>();
    arktest.expectError(() => { throwing[0] = "value"; }, new Error("index"));
    arktest.expectError(() => { generic[0] = "value"; }, new Error("index"));
    const callback = new CallbackSlot();
    const offset: int = 5;
    callback[2] = value => value + offset;
    arktest.assertEQ(callback.result, 7);
}
