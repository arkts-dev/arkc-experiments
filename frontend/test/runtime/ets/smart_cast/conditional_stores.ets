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

function read(stored: boolean): string {
    let x: string | undefined = undefined;
    if (stored) { x = "written"; }
    if (stored) { return x; }
    return "absent";
}

function selected(first: boolean, x: string | undefined, y: string | undefined): string {
    const value = first ? x : y;
    if (first && value !== undefined) { return x; }
    return "absent";
}

function afterLoop(search: boolean): string {
    let found = false;
    let x: string | undefined = undefined;
    while (search) {
        x = "found";
        found = true;
        break;
    }
    if (found) { return x; }
    return "absent";
}

function main() {
    arktest.assertEQ(read(true), "written");
    arktest.assertEQ(read(false), "absent");
    arktest.assertEQ(selected(true, "first", undefined), "first");
    arktest.assertEQ(selected(false, undefined, "second"), "absent");
    arktest.assertEQ(afterLoop(true), "found");
    arktest.assertEQ(afterLoop(false), "absent");
}
