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

/*---
files: ['./partial_export_accessor_carrier_storage.ets']
---*/

import {ExportPartialContract, ExportPartialStorage, exportPartialCalls} from "./partial_export_accessor_carrier_storage";

function readContract(value: Partial<ExportPartialContract>): string | undefined {
    return value.value;
}

function main(): void {
    let value: Partial<ExportPartialStorage> = {value: "first"};
    arktest.assertEQ(value.value, "first");
    arktest.assertEQ(value.count, undefined);
    value.count = 7;
    value.value = "second";
    arktest.assertEQ(value.count, 7);
    arktest.assertEQ(readContract(value), "second");
    arktest.assertEQ(exportPartialCalls, 0);
}
