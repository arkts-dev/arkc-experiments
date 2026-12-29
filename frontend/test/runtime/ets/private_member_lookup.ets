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

module private_member_lookup

class Library {
    private id: int = 7
    private label(): int { return this.id }
    private get score(): int { return 3 }
    private amount: int = 0
    private get count(): int { return this.amount }
    private set count(x: int) { this.amount = x }

    private read(x: string): int { return this.label() }
    read(x: int): int { return this.id + x }
    static parse(x: int): int { return x + 1 }
    private static parse(x: string): int { return 0 }

    inside(): int { return this.read("private") + this.score }
    update(): int {
        this.count = 42
        return this.count
    }
}

function id(this: Library): int { return 11 }
function label(this: Library): int { return 12 }
get amount(this: Library): int { return 31 }
get count(this: Library): int { return 32 }
set count(this: Library, x: int) {}

interface Scored {
    score(): int { return 13 }
}

class Client extends Library implements Scored {
    id(): int { return 21 }
    label: int = 22
}

function main(): void {
    let lib = new Library()
    let read = lib.read
    let parse = Library.parse
    arktest.assertEQ(read(35), 42)
    arktest.assertEQ(parse(41), 42)
    arktest.assertEQ(lib.id(), 11)
    arktest.assertEQ(lib.label(), 12)
    arktest.assertEQ(lib.update(), 42)
    arktest.assertEQ(lib.count, 32)
    arktest.assertEQ(lib.amount, 31)
    let client = new Client()
    arktest.assertEQ(client.id(), 21)
    arktest.assertEQ(client.label, 22)
    arktest.assertEQ(client.score(), 13)
    arktest.assertEQ(client.inside(), 10)
}
