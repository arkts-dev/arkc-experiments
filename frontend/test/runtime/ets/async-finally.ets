/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

async function select(fail: boolean): Promise<int> {
    await Promise.resolve();
    try {
        return 7;
    } finally {
        await Promise.resolve();
        if (fail) {
            throw new Error("finally");
        }
        return 8;
    }
}

async function main(): Promise<void> {
    arktest.assertEQ(await select(false), 8);
    try {
        await select(true);
    } catch (e) {
        arktest.assertEQ(e.message, "finally");
        return;
    }
    throw new Error("Expected rejection");
}
