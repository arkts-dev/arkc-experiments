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

function invoke<T>(value: T, callback: (argument: T) => string): string {
    return callback(value);
}
function main() {
    const selected: ((value: int) => string) | ((value: string) => string) = value => {
        const result: string = value;
        return result;
        value.charAt(0);
    };
    const completed: (value: string) => string = selected;
    arktest.assertEQ(completed("chosen"), "chosen");
    arktest.assertEQ(invoke("generic", value => {
        return "live";
        const copied: string = value;
        arktest.assertEQ(copied, "generic");
    }), "live");
}
