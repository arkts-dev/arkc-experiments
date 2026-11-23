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

async function optionalReturn(present: boolean): Promise<string | undefined> {
    return present ? "value" : undefined;
}

async function numericReturn(value: int): Promise<int> {
    return value;
}

async function genericReturn<T extends Object | null | undefined>(value: NonNullable<T>): Promise<Object> {
    return value;
}

async function forwardedReturn(value: Promise<string>): Promise<string> {
    return value;
}

function contextualAsyncReturn(callback: () => Promise<long>): Promise<long> {
    return callback();
}

async function main(): Promise<void> {
    arktest.assertEQ(await optionalReturn(true), "value");
    arktest.assertEQ(await optionalReturn(false), undefined);
    arktest.assertEQ(await numericReturn(7), 7);
    arktest.assertEQ(await genericReturn<string>("generic"), "generic");
    arktest.assertEQ(await forwardedReturn(Promise.resolve("promise")), "promise");
    const callback = async (): Promise<string> => "arrow";
    arktest.assertEQ(await callback(), "arrow");
    arktest.assertEQ(await contextualAsyncReturn(async () => 7), 7 as long);
}
