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

interface Reader { read(): int }
interface Mapper<T> { map(x: T): T }
interface Recorded {
    readonly before: int
    read(): int
    after: int
}
abstract class Handler { abstract apply(x: int): int }

function one(): int { return 1 }
function two(): int { return 2 }
function increment(x: int): int { return x + 1 }

class Counter {
    value: int = 0
    next(): int { return ++this.value }
    bind(): () => int {
        this.next()
        return this.next
    }
}

function wrap(fn: (x: int) => int): Mapper<int> {
    return { map: fn }
}

interface Calls {
    pair(...args: [int, int]): int
    count(...args: int[]): int
    save(x: int): void
}
let latest: int = 0
function difference(...args: [int, int]): int { return args[0] - args[1] }
function lengthOf(...args: int[]): int { return args.length }
function recordValue(x: int): void { latest = x }

function main(): void {
    const calls: Calls = { pair: difference, count: lengthOf, save: recordValue }
    arktest.assertEQ(calls.pair(4, 3), 1)
    arktest.assertEQ(calls.count(10, 20, 30), 3)
    calls.save(12)
    arktest.assertEQ(latest, 12)

    const reader: Reader = { read: one }
    arktest.assertEQ(reader.read(), 1)

    let chosen: () => int = one
    const saved: Reader = { read: chosen }
    chosen = two
    arktest.assertEQ(chosen(), 2)
    arktest.assertEQ(saved.read(), 1)

    const count = new Counter()
    const record: Recorded = { before: count.next(), read: count.bind(), after: count.next() }
    arktest.assertEQ(record.before, 1)
    arktest.assertEQ(record.after, 3)
    arktest.assertEQ(record.read(), 4)
    arktest.assertEQ(record.read(), 5)

    const handler: Handler = { apply: increment }
    arktest.assertEQ(handler.apply(17), 18)
    arktest.assertEQ(wrap(increment).map(20), 21)
    const offset = count.next()
    arktest.assertEQ(wrap((x: int) => x + offset).map(10), 16)
}
