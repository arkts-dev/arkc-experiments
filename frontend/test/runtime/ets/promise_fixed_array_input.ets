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

async function main(): Promise<void> {
    const slots = new FixedArray<int | undefined>(1);
    const values = await Promise.all(slots);
    arktest.assertEQ(values.length, 1);
    arktest.assertEQ(values[0], undefined);
    arktest.assertEQ(await Promise.any(slots), undefined);
    arktest.assertEQ(await Promise.race(slots), undefined);

    const entry = (await Promise.allSettled(slots))[0];
    arktest.assertTrue(entry instanceof PromiseFulfilledResult);
    if (entry instanceof PromiseFulfilledResult) {
        arktest.assertEQ(entry.value, undefined);
    }

    const dense: FixedArray<int> = [7];
    const numbers: Array<int> = await Promise.all(dense);
    arktest.assertEQ(numbers[0], 7);
}
