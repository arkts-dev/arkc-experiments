/**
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

module typed_class_factory

let trace = "";
function seed(): int {
    trace += "c";
    return 17;
}

class Item {
    value: int;
    constructor(value: int = seed()) {
        this.value = value;
    }

    static $_instantiate<T extends Item>(create: () => T, take: boolean): T | undefined {
        trace += "f";
        if (!take) {
            return undefined;
        }
        return create();
    }
}

class RestItem {
    marker: int = 19;

    static $_instantiate<T extends RestItem>(...create: FixedArray<() => T>): T {
        return create[0]();
    }
}

function decide(value: boolean): boolean {
    trace += "a";
    return value;
}

function main(): void {
    arktest.assertTrue(Item(decide(false)) === undefined);
    arktest.assertEQ(trace, "af");
    const result = Item(decide(true));
    arktest.assertEQ(trace, "afafc");
    arktest.assertEQ(result!.value, 17);
    const rest: RestItem = RestItem();
    arktest.assertEQ(rest.marker, 19);
}
