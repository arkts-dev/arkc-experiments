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

function read(x: string | undefined): string {
    const clear = (): void => { x = undefined; };
    const value = x;
    if (value !== undefined) { return value; }
    return "absent";
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function clearAfterGuard(x: string | undefined): int {
    const clear = (): void => { x = undefined; };
    const present = x !== undefined;
    if (present) {
        clear();
        return select(x);
    }
    return 0;
}

function priorValue(x: string | undefined): int {
    const clear = (): void => { x = undefined; };
    const present = x !== undefined;
    clear();
    return present ? select(x) : 0;
}

function main() {
    arktest.assertEQ(clearAfterGuard("v"), 2);
    arktest.assertEQ(priorValue("v"), 2);
    arktest.assertEQ(priorValue(undefined), 0);
    arktest.assertEQ(read("v"), "v");
    arktest.assertEQ(read(undefined), "absent");
}
