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

final class Entry {
    readonly text: string | undefined;
    constructor(text: string | undefined) { this.text = text; }
}

function read(e: Entry): string {
    const text = e.text;
    if (text !== undefined) { return text; }
    return "absent";
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function differentReceivers(e: Entry, other: Entry): int {
    const known = e.text !== undefined;
    return known ? select(other.text) : 0;
}

function saved(e: Entry): int {
    const other = e;
    const present = other.text !== undefined;
    return present ? select(e.text) : 0;
}

final class Writable {
    text: string | undefined = "initial";
}

function writeThroughAlias(e: Writable): int {
    const view: Readonly<Writable> = e;
    if (view.text === undefined) { return 0; }
    e.text = undefined;
    return select(view.text);
}

final class Getter {
    private calls: int = 0;
    get text(): string | undefined {
        this.calls++;
        return this.calls == 1 ? "first" : undefined;
    }
}

function callGetter(e: Getter): int {
    return e.text !== undefined ? select(e.text) : 0;
}

function readAfterAssertion(e: Entry): int {
    if (e.text === undefined) {
        try {
            return e.text!.length;
        } catch (error) {
            if (error instanceof NullPointerError) { return -1; }
            throw error;
        }
    }
    return e.text!.length;
}

function main() {
    arktest.assertEQ(readAfterAssertion(new Entry(undefined)), -1);
    arktest.assertEQ(readAfterAssertion(new Entry("yes")), 3);
    arktest.assertEQ(differentReceivers(new Entry("v"), new Entry(undefined)), 2);
    arktest.assertEQ(saved(new Entry("v")), 2);
    arktest.assertEQ(saved(new Entry(undefined)), 0);
    arktest.assertEQ(writeThroughAlias(new Writable()), 2);
    arktest.assertEQ(callGetter(new Getter()), 2);
    arktest.assertEQ(read(new Entry("v")), "v");
    arktest.assertEQ(read(new Entry(undefined)), "absent");
}
