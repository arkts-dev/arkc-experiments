/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function invoke<T>(callback: () => Promise<T> | T): Promise<T> | T {
    return callback();
}

async function main(): Promise<void> {
    const values: number[] = [10.0, 5.0, 20.0, 50.0, 100.0, 200.0, 500.0];
    const length = await invoke<number>(async () => {
        return values.length;
    });
    arktest.assertEQ(length, 7);
}
