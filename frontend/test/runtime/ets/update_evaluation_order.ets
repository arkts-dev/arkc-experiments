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

class Cell {
    value: int = 0;
}

class Access {
    first = new Cell();
    second = new Cell();
    reads: int = 0;
    order: int = 0;
    data: int[] = [10, 20];

    get current(): Cell {
        return this.reads++ == 0 ? this.first : this.second;
    }

    get array(): int[] {
        this.order = this.order * 10 + 1;
        return this.data;
    }

    get index(): int {
        this.order = this.order * 10 + 2;
        return 0;
    }

    addend(): int {
        this.order = this.order * 10 + 3;
        return 5;
    }
}

function change(x: int): int {
    let y = x;
    y = ++x;
    y += x++;
    return y-- + y + x;
}

function main(): void {
    arktest.assertEQ(change(4), 25);
    const access = new Access();
    access.first.value = 4;
    access.second.value = 90;
    arktest.assertEQ(access.current.value += 3, 7);
    arktest.assertEQ(access.reads, 1);
    arktest.assertEQ(access.first.value, 7);
    arktest.assertEQ(access.second.value, 90);

    access.array[access.index] += access.addend();
    arktest.assertEQ(access.order, 123);
    arktest.assertEQ(access.data[0], 15);
    access.order = 0;
    arktest.assertEQ(access.array[access.index]++, 15);
    arktest.assertEQ(access.order, 12);
    access.order = 0;
    arktest.assertEQ(++access.array[access.index], 17);
    arktest.assertEQ(access.order, 12);
    arktest.assertEQ(access.data[0], 17);

    let data = access.data;
    const replacement = [41];
    data[(data = replacement).length - 1] += 1;
    arktest.assertEQ(access.data[0], 18);
    arktest.assertEQ(replacement[0], 41);
}
