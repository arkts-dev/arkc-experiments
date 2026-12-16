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

async function finish(early: boolean): Promise<void> {
    await Promise.resolve(0);
    if (early) {
        return;
    }
}

async function main(): Promise<void> {
    let count = 0;
    await finish(true).then(() => { count++; });
    await finish(false).then(() => { count++; });
    arktest.assertEQ(count, 2);
}
