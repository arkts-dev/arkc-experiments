/**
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

module typed_local_storage

function choose(value: string | undefined): string | undefined {
    let result: string | undefined;
    if (value !== undefined) { result = value; }
    return result;
}

function select(left: boolean, value: short): int {
    let result: int;
    if (left) { result = value; }
    else { result = 5; }
    return result;
}

function main(): void {
    arktest.assertEQ(choose(undefined), undefined);
    arktest.assertEQ(choose("ready"), "ready");
    arktest.assertEQ(select(true, -128), -128);
    arktest.assertEQ(select(false, -128), 5);
}
