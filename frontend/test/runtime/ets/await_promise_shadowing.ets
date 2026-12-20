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


module await_promise_shadowing

async function checkAwait(value: int, pending: Promise<int>, either: Promise<int> | int,
    expected: int): Promise<void> {
    const Promise = 17;
    arktest.assertEQ(Promise, 17);

    const plain: int = await value;
    const promised: int = await pending;
    const unwrapped: int = await either;
    arktest.assertEQ(plain, 42);
    arktest.assertEQ(promised, 71);
    arktest.assertEQ(unwrapped, expected);
}

async function main(): Promise<void> {
    const pending = Promise.resolve<int>(71);
    await checkAwait(42, pending, 42, 42);
    await checkAwait(42, pending, pending, 71);
}
