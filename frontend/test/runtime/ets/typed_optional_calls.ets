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

module typed_optional_calls

type Callback = (value: int) => int;

let order = 0;

function record(value: int): int {
    order = order * 10 + value;
    return value;
}

function makeCallback(offset: int): Callback {
    record(offset);
    return (value: int): int => value + offset;
}

function forward<T>(value: T, marker: int): T {
    record(marker);
    return value;
}

function applyDefault(value: int, callback: Callback = makeCallback(4)): int {
    return callback(value);
}

function throughStatic(value: int): int {
    return applyDefault(record(value));
}

class Base {
    read(left: int, right: int, value: int = record(3), callback: Callback = makeCallback(4)): int {
        return left + right + callback(value);
    }
}

class Child extends Base {
    override read(left: int, right: int, value: int = record(5), callback: Callback = makeCallback(6)): int {
        return 100 + left + right + callback(value);
    }

    throughSuper(left: int, right: int): int {
        return super.read(record(left), record(right));
    }
}

function receiver(value: Base, marker: int): Base {
    record(marker);
    return value;
}

function throughVirtual(value: Base, marker: int, left: int, right: int): int {
    return receiver(value, marker).read(record(left), record(right));
}

function throughMixed(value: Base, left: int, right: int, absent: undefined, marker: int): int {
    return value.read(record(left), record(right), forward<undefined>(absent, marker));
}

function throughExplicit(value: Base, left: int, right: int, absent: undefined, scalar: int, callback: int): int {
    return value.read(record(left), record(right), forward<undefined>(absent, scalar),
        forward<undefined>(absent, callback));
}

function explicitLiteral(): int {
    return applyDefault(1, undefined);
}

function main(): void {
    arktest.assertEQ(explicitLiteral(), 5);
    arktest.assertEQ(order, 4);
    order = 0;
    arktest.assertEQ(throughStatic(1), 5);
    arktest.assertEQ(order, 14);

    const child = new Child();
    order = 0;
    arktest.assertEQ(child.throughSuper(1, 2), 10);
    arktest.assertEQ(order, 1234);

    order = 0;
    arktest.assertEQ(throughVirtual(child, 7, 1, 2), 114);
    arktest.assertEQ(order, 71256);

    order = 0;
    arktest.assertEQ(throughMixed(child, 1, 2, undefined, 7), 114);
    arktest.assertEQ(order, 12756);

    order = 0;
    arktest.assertEQ(throughExplicit(child, 1, 2, undefined, 7, 8), 114);
    arktest.assertEQ(order, 127856);
}
