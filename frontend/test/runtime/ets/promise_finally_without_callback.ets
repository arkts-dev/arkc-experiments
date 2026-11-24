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
    arktest.assertEQ(await Promise.resolve("value").finally(), "value");
    arktest.assertEQ(await Promise.resolve(4).finally(() => {}), 4);
    const original = new Error("original");
    let originalRejected = false;
    try {
        await Promise.reject<string>(original).finally();
    } catch (error) {
        arktest.assertEQ(error, original);
        originalRejected = true;
    }
    arktest.assertTrue(originalRejected);
    const callback = new Error("callback");
    let callbackRejected = false;
    try {
        await Promise.resolve("value").finally(() => { throw callback; });
    } catch (error) {
        arktest.assertEQ(error, callback);
        callbackRejected = true;
    }
    arktest.assertTrue(callbackRejected);
}
