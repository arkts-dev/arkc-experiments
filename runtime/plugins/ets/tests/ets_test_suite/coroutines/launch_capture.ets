/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

class Item {
    value: string = "";
}

async function singleObject(): Promise<void> {
    const item = new Item();
    const result = await launch(() => {
        item.value = "updated";
        return item;
    });
    arktest.assertTrue(result === item);
    arktest.assertEQ(item.value, "updated");
}

async function returnArray(): Promise<void> {
    const first = new Item();
    const second = new Item();
    const result = await launch((): Item[] => [first, second]);
    arktest.assertTrue(result[0] === first);
    arktest.assertTrue(result[1] === second);
}

async function arrayParameter(): Promise<void> {
    const items: Item[] = [new Item(), new Item()];
    const result = await launch(() => {
        items[0].value = "first";
        items[1].value = "second";
        return items;
    });
    arktest.assertTrue(result === items);
    arktest.assertEQ(items[0].value, "first");
    arktest.assertEQ(items[1].value, "second");
}

function capture(n: int, name: string, enabled: boolean, value: double): Promise<void> {
    return launch(() => {
        arktest.assertEQ(n, 1);
        arktest.assertEQ(name, "test");
        arktest.assertTrue(enabled);
        arktest.assertEQ(value, 1.5);
    });
}

async function main(): Promise<int> {
    const tests = new arktest.ArkTestsuite("LaunchCaptureTest");
    tests.addAsyncTest("singleObject", singleObject);
    tests.addAsyncTest("returnArray", returnArray);
    tests.addAsyncTest("arrayParameter", arrayParameter);
    tests.addAsyncTest("primitiveParameter", () => capture(1, "test", true, 1.5));
    tests.addAsyncTest("undefined", async () => {
        const callback = (arg?: int): boolean => arg === undefined;
        arktest.assertTrue(await launch(() => callback(undefined)));
    });
    return await tests.runAsync();
}
