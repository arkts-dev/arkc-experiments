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


class Item { value: int = 7; }

async function main(): Promise<void> {
    let value: Item | undefined = new Item();
    const checked = new containers.LinkedBlockingQueue<int>(1);
    const resume = new containers.LinkedBlockingQueue<int>(1);
    const worker = new EAWorker();
    worker.start();
    const work = worker.run<int>((): int => {
        const current = value;
        if (current !== undefined) {
            checked.push(1);
            resume.pop();
            return current.value;
        }
        checked.push(0);
        return 0;
    });
    checked.pop();
    value = undefined;
    resume.push(1);
    const result = await work;
    await worker.join();
    arktest.assertEQ(result, 7);
}
