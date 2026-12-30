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

module default_captures;

type Read = () => int
interface Reader { read(): int }

function wrap(callback: (n: int) => void, n: int = 42): Read {
    return (): int => {
        callback(n)
        return n
    }
}

class Box {
    base: int = 20

    closure(x: int, y: int = x + 1): Read {
        const one = 1
        return (): int => this.base + x + y + one
    }

    reader(x: int, y: int = x + 1): Reader {
        const one = 1
        return { read: (): int => x + y + one }
    }
}

function shared(x: int, y: int = x): Read {
    const next = (): int => x + y
    y++
    return next
}

function nested(x: int, y: int = x): () => Read {
    return (): Read => (): int => x + y
}

function main() {
    let count = 0
    const action = wrap((value: int) => { count += value })
    arktest.assertEQ(action(), 42)
    arktest.assertEQ(count, 42)
    const box = new Box()
    arktest.assertEQ(box.closure(10)(), 42)
    arktest.assertEQ(box.closure(1, 20)(), 42)
    arktest.assertEQ(box.reader(20).read(), 42)
    arktest.assertEQ(shared(20)(), 41)
    arktest.assertEQ(nested(21)()(), 42)
}
