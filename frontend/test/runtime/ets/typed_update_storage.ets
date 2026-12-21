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

module typed_update_storage

class Indexed {
    private stored: int = 5;

    $_get(index: int): int {
        trace += "g";
        return this.stored + index;
    }

    $_set(index: int, value: int): void {
        trace += "s";
        this.stored = value - index;
    }
}

final class Field {
    value: int = 3;
}

final class Property {
    private stored: int = 8;

    get value(): int {
        trace += "g";
        return this.stored;
    }

    set value(next: int) {
        trace += "s";
        this.stored = next;
    }
}

let trace = "";

function address(x: Indexed): Indexed {
    trace += "a";
    return x;
}

function key(): int {
    trace += "k";
    return 2;
}

function right(): int {
    trace += "r";
    return 1;
}

function both(x: Field | Property): int {
    // @SuppressWarnings("union-property")
    return x.value += right();
}

function nullable(count: int | undefined): void {
    const increment = (): int => count!++;
    arktest.assertEQ(increment(), 3);
    arktest.assertEQ(count, 4);
    count = undefined;
    arktest.expectThrow(() => { increment(); }, (error) => error instanceof NullPointerError);
    arktest.assertTrue(count === undefined);
}

function main(): void {
    const indexed = new Indexed();
    arktest.assertEQ(address(indexed)[key()]++, 7);
    arktest.assertEQ(trace, "akgs");
    trace = "";
    arktest.assertEQ(address(indexed)[key()] += right(), 9);
    arktest.assertEQ(trace, "akgrs");

    trace = "";
    const field = new Field();
    arktest.assertEQ(both(field), 4);
    arktest.assertEQ(field.value, 4);
    arktest.assertEQ(trace, "r");
    const prop = new Property();
    trace = "";
    arktest.assertEQ(both(prop), 9);
    arktest.assertEQ(trace, "grs");

    let big = 999999999999999999n;
    arktest.assertEQ(big++, 999999999999999999n);
    arktest.assertEQ(big *= 2n, 2000000000000000000n);
    nullable(3);
}
