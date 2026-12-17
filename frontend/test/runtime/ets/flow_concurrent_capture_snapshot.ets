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
    let result = 0;
    const thread = new Thread(() => {
        const current = value;
        if (current !== undefined) {
            checked.push(1);
            resume.pop();
            result = current.value;
        } else {
            checked.push(0);
        }
    });
    thread.start();
    arktest.assertEQ(checked.pop(), 1);
    value = undefined;
    resume.push(1);
    await thread.join();
    arktest.assertEQ(result, 7);
}
