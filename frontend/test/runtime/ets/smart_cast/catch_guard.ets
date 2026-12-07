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

function read(x: string | undefined, error: Error): undefined {
    try {
        if (x === undefined) { throw error; }
    } catch (e) {
        arktest.assertTrue(e === error);
        return x;
    }
    return undefined;
}

function separateGuards(x: string | undefined, first: boolean, problem: Error): string {
    try {
        if (first) {
            if (x !== undefined) { throw problem; }
        } else if (undefined !== x) {
            throw problem;
        }
    } catch (caught) {
        arktest.assertTrue(caught === problem);
        return x;
    }
    return "absent";
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function fail(): boolean { throw new Error(); }

function interrupted(x: string | undefined): int {
    try {
        if (fail() && x !== undefined) { throw new Error(); }
    } catch (e) {
        return select(x);
    }
    return 0;
}

function checkedInsideTry(x: string | undefined, error: Error): int {
    try {
        if (typeof x === "string") { throw error; }
    } catch (e) {
        // Computing the type name can itself throw before the comparison completes.
        return select(x);
    }
    return 0;
}

function main() {
    const error = new Error();
    arktest.assertTrue(read(undefined, error) === undefined);
    arktest.assertTrue(read("v", error) === undefined);
    arktest.assertEQ(separateGuards("v", true, error), "v");
    arktest.assertEQ(separateGuards("v", false, error), "v");
    arktest.assertEQ(separateGuards(undefined, true, error), "absent");
    arktest.assertEQ(separateGuards(undefined, false, error), "absent");
    arktest.assertEQ(interrupted(undefined), 2);
    arktest.assertEQ(interrupted("v"), 2);
    arktest.assertEQ(checkedInsideTry("v", error), 2);
    arktest.assertEQ(checkedInsideTry(undefined, error), 0);
}
