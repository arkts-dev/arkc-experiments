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

module loop_shadowed_arguments

function collect(arguments: int): (() => int)[] {
    const reads: (() => int)[] = []
    for (let int = 0; int < 2; ++int) {
        const offset = arguments
        reads.push(() => int + offset)
    }
    for (const int of [3, 5]) {
        reads.push(() => int + arguments)
    }
    return reads
}

function readError(...string: String[]): () => String {
    try {
        throw new Error(string[0])
    } catch (string) {
        return () => string.message
    }
}

function main(): void {
    const message: string = readError("caught")()
    arktest.assertEQ(message, "caught")
    const reads = collect(10)
    arktest.assertEQ(reads[0](), 10)
    arktest.assertEQ(reads[1](), 11)
    arktest.assertEQ(reads[2](), 13)
    arktest.assertEQ(reads[3](), 15)
}
