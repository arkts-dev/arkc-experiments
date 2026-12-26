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

async function nested(): Promise<int> {
    const outer = await Promise.resolve(2);
    const inner = waitForCompletion(async (): Promise<int> => {
        return await Promise.resolve(3);
    });
    return outer + inner + await Promise.resolve(4);
}

function main(): void {
    arktest.assertEQ(waitForCompletion(nested), 9);
    const error = new Error("rejection");
    arktest.expectThrow(() => {
        waitForCompletion(async (): Promise<void> => {
            await Promise.resolve(0);
            throw error;
        });
    }, (e: Throwable) => e === error);
}
