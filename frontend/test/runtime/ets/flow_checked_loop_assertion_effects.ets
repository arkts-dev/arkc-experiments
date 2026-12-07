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

class Item {
    value: int = 7;
    read(): int { return this.value; }
}
function readAfterAssertion(limit: int, input: Item | undefined): int {
    let last: Item | undefined = new Item();
    let result: int = 0;
    const subject = input;
    while (limit-- > 0) {
        last = subject!;
        result += input.read();
    }
    return result + last.read();
}
function readAfterCast(limit: int, input: Object): int {
    let last: Item | undefined = new Item();
    let result: int = 0;
    const subject = input;
    while (limit-- > 0) {
        last = subject as Item;
        result += input.read();
    }
    return result + last.read();
}
function main() {
    arktest.assertEQ(readAfterAssertion(1, new Item()), 14);
    arktest.assertEQ(readAfterCast(1, new Item()), 14);
    arktest.expectThrow(() => { readAfterCast(1, new Object()); }, error => error instanceof ClassCastError);
    arktest.expectThrow(() => { readAfterAssertion(1, undefined); }, error => error instanceof NullPointerError);
}
