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

module identifier_roles;

class Counter {
    index: int = 0;
    data: int[] = [10, 20, 30];

    add(delta: int): int {
        this.index += delta;
        return this.index;
    }
}

let owner = new Counter();
let evaluations: int = 0;

function receiver(): Counter {
    evaluations++;
    return owner;
}

function read(counter: Counter, index: int): () => int {
    let data: int = 1;
    let lookup = (): int => counter.data[index] + counter.index + data;
    index++;
    data++;
    return lookup;
}

function main(): void {
    let lookup = read(owner, 0);
    arktest.assertEQ(lookup(), 22);

    let add: (n: int) => int = receiver().add;
    arktest.assertEQ(evaluations, 1);
    let original = owner;
    owner = new Counter();
    arktest.assertEQ(add(3), 3);
    arktest.assertEQ(add(2), 5);
    arktest.assertEQ(evaluations, 1);
    arktest.assertEQ(lookup(), 27);
    arktest.assertEQ(owner.index, 0);

    let fixed = new FixedArray<int>(2, 0);
    let length: int = 1;
    fixed[length] = 17;
    fixed[length]++;
    arktest.assertEQ(fixed[length], 18);
    arktest.assertEQ(fixed.length, 2);

    let index: int = 1;
    receiver().data[index++] += receiver().add(4);
    arktest.assertEQ(evaluations, 3);
    arktest.assertEQ(index, 2);
    arktest.assertEQ(owner.data[1], 24);
}
