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

function fail(): never { throw new Error("stop"); }
function consume(value: Any): string { return "unreached"; }
function inferred() { return consume(fail()); }
function read(value: string | undefined): string {
    if (value === undefined) {
        value!;
    } else {
        return value;
    }
}

class Item { value: int = 0; }

function objectLast(first: boolean): Item {
    if (first) { return new Item(); }
    return { value: 1 };
}

function objectFirst(first: boolean): Item {
    if (first) { return { value: 1 }; }
    return new Item();
}

function main() {
    arktest.assertEQ(objectLast(true).value, 0);
    arktest.assertEQ(objectLast(false).value, 1);
    arktest.assertEQ(objectFirst(true).value, 1);
    arktest.assertEQ(objectFirst(false).value, 0);

    const action: () => void = inferred;
    let caught = false;
    try { action(); } catch (error) { caught = true; }
    arktest.assertTrue(caught);

    arktest.assertEQ(read("present"), "present");
    caught = false;
    try {
        read(undefined);
    } catch (error) {
        if (error instanceof NullPointerError) {
            caught = true;
        } else {
            throw error;
        }
    }
    arktest.assertTrue(caught);
}
