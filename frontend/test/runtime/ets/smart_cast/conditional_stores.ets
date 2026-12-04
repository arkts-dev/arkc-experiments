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

function bothWrite(first: boolean): string {
    let x: string | undefined;
    if (first) { x = "first"; } else { x = undefined; }
    return first ? x : "absent";
}

function replacedFlag(write: boolean, read: boolean): int {
    let x: string | undefined = undefined;
    let flag = write;
    if (flag) { x = "written"; }
    flag = read;
    return flag ? select(x) : 0;
}

function selected(first: boolean, x: string | undefined, y: string | undefined): string {
    const value = first ? x : y;
    if (first && value !== undefined) { return x; }
    return "absent";
}

function capture(first: boolean, x: string | undefined, y: string | undefined): () => string {
    const value = first ? x : y;
    return (): string => first && value !== undefined ? x : "absent";
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function differentFlags(write: boolean, read: boolean): int {
    let x: string | undefined = undefined;
    if (write) { x = "written"; }
    return read ? select(x) : 0;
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
    arktest.assertEQ(bothWrite(true), "first");
    arktest.assertEQ(bothWrite(false), "absent");
    arktest.assertEQ(replacedFlag(false, true), 2);
    arktest.assertEQ(read(true), "written");
    arktest.assertEQ(read(false), "absent");
    arktest.assertEQ(selected(true, "first", undefined), "first");
    arktest.assertEQ(selected(false, undefined, "second"), "absent");
    arktest.assertEQ(capture(true, "first", undefined)(), "first");
    arktest.assertEQ(capture(true, undefined, "second")(), "absent");
    arktest.assertEQ(capture(false, undefined, "second")(), "absent");
    arktest.assertEQ(differentFlags(false, true), 2);
    arktest.assertEQ(afterLoop(true), "found");
    arktest.assertEQ(afterLoop(false), "absent");
}
