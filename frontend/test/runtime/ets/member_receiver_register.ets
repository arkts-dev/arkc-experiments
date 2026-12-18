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

module member_receiver_register;

class Cell<T> {
    private item: T;

    constructor(item: T) { this.item = item; }

    get value(): T { return this.item; }
    read(): T { return this.value; }
}

class Derived extends Cell<string> {
    constructor(item: string) { super(item); }

    override get value(): string { return super.value + "!"; }
}

function main(): void {
    arktest.assertEQ(new Derived("ok").read(), "ok!");
    let cells: FixedArray<int> = [4, 5];
    const saved = cells;
    const replace = (): int => {
        cells = [1];
        return 1;
    };
    arktest.assertEQ(cells[replace()], 5);
    arktest.assertEQ(cells.length, 1);
    arktest.assertEQ(saved.length, 2);
}
