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

class AsyncItem {
    async runAsync(): Promise<boolean> { return true; }
}
class SyncItem {
    run(): boolean { return false; }
}
class Runner {
    items: Array<AsyncItem | SyncItem> = [new AsyncItem(), new SyncItem(), new AsyncItem()];
    visited: int = 0;
    async runAll(): Promise<int> {
        let passed: int = 0;
        for (let item of this.items) {
            let run: () => Promise<boolean>;
            if (item instanceof AsyncItem) {
                run = async (): Promise<boolean> => { return await (item as AsyncItem).runAsync(); };
            } else {
                run = async (): Promise<boolean> => { return await (item as SyncItem).run(); };
            }
            this.visited++;
            if (await run()) { passed++; }
        }
        return passed;
    }
}
async function main(): Promise<void> {
    const runner = new Runner();
    arktest.assertEQ(await runner.runAll(), 2);
    arktest.assertEQ(runner.visited, 3);
}
