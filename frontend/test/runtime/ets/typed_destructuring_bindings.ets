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

let calls = 0

function next(): int {
    calls++
    return calls
}

function pair(): [int, string] {
    return [next(), "ok"]
}

function read(): int {
    return later
}

type Step = (n: int) => int
let [later, text]: [int, string] = pair()
let [first, , third]: int[] = [next(), next(), next()]
let [step, suffix]: [Step, string] = [(n) => n + later, text]
let []: [int, string] = pair()
let [flag, amount] = [true, next()]

function main(): void {
    arktest.assertEQ(calls, 6)
    arktest.assertEQ(read(), 1)
    arktest.assertEQ(first, 2)
    arktest.assertEQ(third, 4)
    arktest.assertEQ(step(2), 3)
    arktest.assertEQ(suffix, "ok")
    arktest.assertTrue(flag)
    arktest.assertEQ(amount, 6)
    let [local, label]: [int, string] = pair()
    let [apply]: Step[] = [(n) => n + local]
    arktest.assertEQ(local, 7)
    arktest.assertEQ(apply(1), 8)
    arktest.assertEQ(calls, 7)
    arktest.assertEQ(label, text)

    // The closures share the first binding and capture the second by value.
    let [current, , delta]: int[] = [1, 0, 3]
    let change = (): void => { current += delta }
    let snapshot = () => () => current + delta
    let readBoth = snapshot()
    current = 4
    change()
    arktest.assertEQ(readBoth(), 10)

    let [a, b] = [3, 5], difference = () => b - a
    arktest.assertEQ(difference(), 2)
}
