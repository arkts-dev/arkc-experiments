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

class Item {}

let events: string = "";

class Holder {
    get item(): Item { throw new Error("unexpected read"); }
    set item(value: Item | undefined) {
        arktest.assertEQ(value, undefined);
        events += "set;";
    }
}

class Indexed {
    $_get(index: short): Item { throw new Error("unexpected read"); }
    $_set(index: short, value: Item | undefined): void {
        const expected: short = 1;
        arktest.assertEQ(index, expected);
        arktest.assertEQ(value, undefined);
        events += "index;";
    }
}

class Extension {}
set item(this: Extension, value: Item | undefined) {
    arktest.assertEQ(value, undefined);
    events += "extension;";
}

function receive(holder: Holder): Holder {
    events += "receiver;";
    return holder;
}

function values(): [undefined, undefined, undefined] {
    events += "values;";
    return [undefined, undefined, undefined];
}

function main(): void {
    const holder = new Holder();
    const indexed = new Indexed();
    const extension = new Extension();
    [receive(holder).item, indexed[1], extension.item] = values();
    arktest.assertEQ(events, "values;receiver;set;index;extension;");
}
