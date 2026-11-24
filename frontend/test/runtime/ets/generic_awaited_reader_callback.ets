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

async function deliverReader<T>(read: () => Promise<T | undefined>,
                                  consume: (item: Awaited<T> | undefined) => void): Promise<void> {
    consume(await read());
}
async function main(): Promise<void> {
    let seen = new Array<Int | undefined>();
    await deliverReader<Int>(() => Promise.resolve<Int | undefined>(6),
                             (value: Int | undefined): void => { seen.push(value); });
    // The Promise constructor resolves its Promise input before await delivers it.
    let nested = new Promise<Promise<Int> | undefined>((resolve) => {
        resolve(Promise.resolve<Int>(7));
    });
    await deliverReader<Promise<Int>>(() => nested,
                                      (value: Int | undefined): void => { seen.push(value); });
    await deliverReader<Int>(() => Promise.resolve<Int | undefined>(undefined),
                             (value: Int | undefined): void => { seen.push(value); });
    arktest.assertEQ(seen.length, 3);
    arktest.assertEQ(seen[0], 6);
    arktest.assertEQ(seen[1], 7);
    arktest.assertEQ(seen[2], undefined);
}
