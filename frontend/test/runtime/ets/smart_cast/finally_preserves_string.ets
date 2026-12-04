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

function read(x: string | undefined, replace: boolean): string {
    if (x === undefined) { return "absent"; }
    try {
        if (replace) { x = "new"; }
    } finally {
        return x;
    }
}

function throughCatch(x: string | undefined, fail: boolean, problem: Error): string {
    if (x === undefined) { return "absent"; }
    try {
        if (fail) { throw problem; }
        x = "try";
    } catch (e) {
        x = "caught";
        return "overridden";
    } finally {
        return x;
    }
}

function nested(x: string | undefined): string {
    if (x === undefined) { return "absent"; }
    while (true) {
        try {
            try { break; } finally { x = "inner"; }
        } finally {
            return x;
        }
    }
}

function main() {
    arktest.assertEQ(read("old", false), "old");
    arktest.assertEQ(read("old", true), "new");
    arktest.assertEQ(read(undefined, true), "absent");
    const problem = new Error();
    arktest.assertEQ(throughCatch("old", false, problem), "try");
    arktest.assertEQ(throughCatch("old", true, problem), "caught");
    arktest.assertEQ(nested("old"), "inner");
}
