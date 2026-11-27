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

function callbackResult(): Promise<int> {
    let resume: (value: int) => void = () => {};
    const promised = new Promise<int>((resolve) => { resume = resolve; });
    resume(7);
    return promised;
}

async function asyncCallbackResult(): Promise<int> {
    let resume: (value: int) => void = () => {};
    const promised = new Promise<int>((resolve) => { resume = resolve; });
    resume(7);
    return await promised;
}

async function nestedCallbackResult(): Promise<int> {
    let resume: (value: int) => void = () => {};
    const promised = new Promise<int>((resolve) => {
        const install = (): void => { resume = resolve; };
        install();
    });
    resume(9);
    return await promised;
}

async function snapshotAfterCapturedWrite(next: int | undefined): Promise<int> {
    let value: int | undefined = 7;
    const replace = (): void => { value = next; };
    replace();
    const current = value;
    if (current != undefined) { return current; }
    return 0;
}

async function ownParameter(value: int | undefined): Promise<int> {
    value = 11;
    return value;
}

async function main(): Promise<void> {
    arktest.assertEQ(await callbackResult(), 7);
    arktest.assertEQ(await asyncCallbackResult(), 7);
    arktest.assertEQ(await nestedCallbackResult(), 9);
    arktest.assertEQ(await snapshotAfterCapturedWrite(undefined), 0);
    arktest.assertEQ(await snapshotAfterCapturedWrite(13), 13);
    arktest.assertEQ(await ownParameter(undefined), 11);
}
