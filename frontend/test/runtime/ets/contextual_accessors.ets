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

module contextual_accessors;

class Source {
    async get(): Promise<int> { return 7 }
    async set(i: int): Promise<int> { return i }
}

async function run(): Promise<int> {
    let source = new Source()
    const forward = async (value: int): Promise<int> => { return await source.set(value) }
    return await forward(await source.get())
}

async function main(): Promise<void> {
    arktest.assertEQ(await run(), 7)
}
