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

module ordinary_identifiers;

type any = int

function identity<unknown>(value: unknown): unknown {
    return value
}

function eval(arguments: int): int {
    let count = arguments
    count++
    return count
}

function arguments(eval: int): int {
    let arguments: int = eval
    arguments++
    arguments = arguments + 1
    return arguments
}

function main() {
    const x: any = identity<int>(40)
    arktest.assertEQ(eval(x), 41)
    arktest.assertEQ(arguments(40), 42)
    let add = (eval: int, arguments: int): int => eval + arguments
    arktest.assertEQ(add(17, 25), 42)
}
