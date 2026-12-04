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

function initialize(value: string | undefined): string {
    value !== undefined || (value = "default") === "default";
    return value;
}

function choose(value: string): int { return 1; }
function choose(value: Any): int { return 2; }

function replace(value: string | undefined, write: boolean): int {
    if (value === undefined) { return 0; }
    write && ((value = undefined) === undefined);
    return choose(value);
}

function keep(value: string | undefined, flag: boolean): int {
    if (value === undefined) { return 0; }
    flag && value === "yes";
    return choose(value);
}

function main() {
    arktest.assertEQ(initialize(undefined), "default");
    arktest.assertEQ(initialize("yes"), "yes");
    arktest.assertEQ(replace("yes", true), 2);
    arktest.assertEQ(keep("yes", false), 1);
}
