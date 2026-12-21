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

module typed_closure_forms

interface Counter {
    read(): int;
}

function sharedCapture(): void {
    let count = 0;
    const read = (): int => count;
    const counter: Counter = { read(): int { return count; } };
    count = 7;
    arktest.assertEQ(read(), 7);
    arktest.assertEQ(counter.read(), 7);
}

async function main(): Promise<void> {
    let count = 0;
    const advance = async (): Promise<void> => {
        await Promise.resolve(1);
        count++;
    };
    await advance();
    arktest.assertEQ(count, 1);
    const open = (first: int, ...tail: int[]): int => first + tail[0] + tail[1];
    arktest.assertEQ(open(1, 2, 3), 6);
    const fixed = (...pair: [int, int]): int => pair[0] * pair[1];
    arktest.assertEQ(fixed(3, 5), 15);

    let initial: int | undefined;
    const readInitial = (): int | undefined => initial;
    arktest.assertTrue(readInitial() === undefined);

    const fallThrough = (): int | undefined => {};
    arktest.assertTrue(fallThrough() === undefined);

    let preceding = 7, readPreceding = (): int => preceding;
    arktest.assertEQ(readPreceding(), 7);
    sharedCapture();

    try {
        throw new Error("caught");
    } catch (error) {
        const message = (): string => error.message;
        arktest.assertEQ(message(), "caught");
    }
}
